namespace nyar.language.valkyrie.mir;

using nyar.language.valkyrie;
using nyar.language.valkyrie.mir;
using nyar.analysis.integer.{IntegerMagnitude};

using std.collection.{ArrayList};
using std.types.{Option, Some, None};
using std.data.text.valkyrie;
using nyar.language.valkyrie.hir;
using nyar.language.valkyrie.type_table;

class MirLowerer {
    _hir: HirModule
    _types: TypeRemap
    _blocks: ArrayList<MirBlock>
    _instructions: ArrayList<MirInstruction>
    _current_block: MirBlockId
    _current_label: utf8
    _next_block: u32
    _next_value: u32
    _next_local: usize
    _function: Option<DeclarationId>
    _terminated: bool
    _failed: bool
    _error_code: utf8
    _error_arguments: [DiagnosticArgument]
    _loop_headers: [MirBlockId]
    _loop_exits: [MirBlockId]
}

imply MirLowerer {
    micro new(hir: HirModule, destination: TypeTable) -> Self {
        return MirLowerer {
            _hir: hir,
            _types: TypeRemap::new(hir.types, destination),
            _blocks: ArrayList::new(0),
            _instructions: ArrayList::new(0),
            _current_block: MirBlockId { index: 0 },
            _current_label: "entry",
            _next_block: 1,
            _next_value: 0,
            _next_local: 0,
            _function: None,
            _terminated: false,
            _failed: false,
            _error_code: "",
            _error_arguments: [],
            _loop_headers: [],
            _loop_exits: []
        }
    }

    micro lower_type(mut self, id: TypeId) -> TypeId {
        match self._types.transfer(id) {
            case Some(mapped): return mapped
            case None:
                self.fail_code("valkyrie.mir.invalid_source_type", [])
                return type_table_error(self._types.destination, "")
        }
    }

    micro unit_type(mut self) -> TypeId {
        return type_table_intern(self._types.destination, TypeRecord {
            kind: Unit,
            child_ids: [],
            tuple_labels: [],
            mutable: false,
            parameter_index: 0,
            binder_kind: TypeDeclaration,
            binder_id: 0,
            unknown_token: 0,
            declaration: TypeDeclId { value: 0 },
            display: "unit"
        })
    }

    micro unknown_type(mut self, display: utf8) -> TypeId {
        return type_table_intern(self._types.destination, TypeRecord {
            kind: Unknown,
            child_ids: [],
            tuple_labels: [],
            mutable: false,
            parameter_index: 0,
            binder_kind: TypeDeclaration,
            binder_id: 0,
            unknown_token: 0,
            declaration: TypeDeclId { value: 0 },
            display: display
        })
    }

    micro failed(self) -> bool {
        return self._failed
    }

    micro error_code(self) -> utf8 {
        return self._error_code
    }

    micro error_arguments(self) -> [DiagnosticArgument] {
        return self._error_arguments
    }

    micro fail_code(mut self, code: utf8, arguments: [DiagnosticArgument]) -> unit {
        if self._failed {
            return
        }
        self._failed = true
        self._error_code = code
        self._error_arguments = arguments
    }

    micro alloc_value(mut self) -> u32 {
        let id: u32 = self._next_value
        self._next_value = self._next_value + 1
        return id
    }

    micro alloc_block(mut self) -> MirBlockId {
        let id: u32 = self._next_block
        self._next_block = self._next_block + 1
        return MirBlockId { index: id }
    }

    micro open_block(mut self, block_id: MirBlockId, label: utf8) -> unit {
        self._current_block = block_id
        self._current_label = label
        self._instructions = ArrayList::new(0)
        self._terminated = false
    }

    micro close_block(mut self, terminator: MirTerminator, span: ValkyrieSpan) -> unit {
        if self._terminated {
            return
        }
        self._blocks.push(MirBlock {
            id: self._current_block,
            label: self._current_label,
            instructions: self._instructions.to_array(),
            terminator: terminator,
            span: span
        })
        self._instructions = ArrayList::new(0)
        self._terminated = true
    }

    micro emit(mut self, kind: MirInstructionKind, ty: TypeId, span: ValkyrieSpan) -> u32 {
        let result: u32 = self.alloc_value()
        self._instructions.push(MirInstruction {
            result: result,
            ty: ty,
            kind: kind,
            span: span
        })
        return result
    }

    micro expr_span(self, expr_id: i32) -> ValkyrieSpan {
        if expr_id < 0 || expr_id as usize >= self._hir.expressions.length() {
            return ValkyrieSpan { start: 0, stop: 0 }
        }
        return self._hir.expressions⁅expr_id as usize⁆.span
    }

    micro hir_expr_type(mut self, expr_id: i32) -> TypeId {
        if expr_id < 0 || expr_id as usize >= self._hir.expressions.length() {
            return self.unit_type()
        }
        let hir_type: TypeId = self._hir.expressions⁅expr_id as usize⁆.ty
        return self.lower_type(hir_type)
    }

    micro lower_module(mut self) -> MirModule {
        let mut module: MirModule = mir_empty_module(self._hir.package_name, self._hir.name)
        module.namespace_name = self._hir.namespace_name
        let mut imports_builder: ArrayList<utf8> = ArrayList::new(self._hir.imports.length())
        let mut import_index: usize = 0
        while import_index < self._hir.imports.length() {
            imports_builder.push(self._hir.imports⁅import_index⁆.path)
            import_index = import_index + 1
        }
        module.imports = imports_builder.to_array()
        let mut types_builder: ArrayList<MirTypeDecl> = ArrayList::new(
            self._hir.structures.length() + self._hir.unites.length()
                + self._hir.enum_declarations.length() + self._hir.flags.length())
        let mut struct_index: usize = 0
        while struct_index < self._hir.structures.length() {
            let item: HirStruct = self._hir.structures⁅struct_index⁆
            let mut fields: [MirField] = []
            let mut field_index: usize = 0
            while field_index < item.fields.length() {
                let f: HirField = item.fields⁅field_index⁆
                let field_type: TypeId = self.lower_type(f.ty)
                fields = mir_push_item(fields, MirField { name: f.name, ty: field_type, is_mutable: f.is_mutable })
                field_index = field_index + 1
            }
            types_builder.push(MirTypeDecl {
                declaration: item.declaration,
                name: item.name,
                namespace_name: item.namespace_name,
                kind: if item.is_class { Class } else { Structure },
                fields: fields,
                variants: [],
                variant_decls: [],
                member_values: []
            })
            struct_index = struct_index + 1
        }
        let mut unite_index: usize = 0
        while unite_index < self._hir.unites.length() {
            let item: HirUnite = self._hir.unites⁅unite_index⁆
            let mut variant_names: [utf8] = []
            let mut variant_decls: [MirVariantDecl] = []
            let mut variant_index: usize = 0
            while variant_index < item.variants.length() {
                let variant: HirVariant = item.variants⁅variant_index⁆
                variant_names = mir_push_item(variant_names, variant.name)
                let mut field_names: [utf8] = []
                let mut field_types: [TypeId] = []
                let mut field_index: usize = 0
                while field_index < variant.fields.length() {
                    let variant_field: HirField = variant.fields⁅field_index⁆
                    field_names = mir_push_item(field_names, variant_field.name)
                    let variant_field_type: TypeId = self.lower_type(variant_field.ty)
                    field_types = mir_push_item(field_types, variant_field_type)
                    field_index = field_index + 1
                }
                variant_decls = mir_push_item(variant_decls, MirVariantDecl {
                    name: variant.name,
                    fields: field_names,
                    field_types: field_types
                })
                variant_index = variant_index + 1
            }
            types_builder.push(MirTypeDecl {
                declaration: item.declaration,
                name: item.name,
                namespace_name: item.namespace_name,
                kind: Unite,
                fields: [],
                variants: variant_names,
                variant_decls: variant_decls,
                member_values: []
            })
            unite_index = unite_index + 1
        }
        let mut enum_index: usize = 0
        while enum_index < self._hir.enum_declarations.length() {
            let item: HirEnum = self._hir.enum_declarations⁅enum_index⁆
            types_builder.push(MirTypeDecl {
                declaration: item.declaration,
                name: item.name,
                namespace_name: item.namespace_name,
                kind: Enum,
                fields: [],
                variants: item.variants,
                variant_decls: [],
                member_values: []
            })
            enum_index = enum_index + 1
        }
        let mut flag_index: usize = 0
        while flag_index < self._hir.flags.length() {
            let item: HirFlags = self._hir.flags⁅flag_index⁆
            let mut member_names: [utf8] = []
            let mut member_values: [IntegerMagnitude] = []
            let mut member_index: usize = 0
            while member_index < item.members.length() {
                let member: HirFlagMember = item.members⁅member_index⁆
                member_names = mir_push_item(member_names, member.name)
                member_values = mir_push_item(member_values, member.value)
                member_index = member_index + 1
            }
            types_builder.push(MirTypeDecl {
                declaration: item.declaration,
                name: item.name,
                namespace_name: item.namespace_name,
                kind: Flags,
                fields: [],
                variants: member_names,
                variant_decls: [],
                member_values: member_values
            })
            flag_index = flag_index + 1
        }
        module.types = types_builder.to_array()
        let mut present_builder: ArrayList<bool> = ArrayList::new(types_builder.length())
        let mut present_index: usize = 0
        while present_index < types_builder.length() {
            present_builder.push(true)
            present_index = present_index + 1
        }
        module.type_present = present_builder.to_array()
        let mut functions_builder: ArrayList<MirFunction> = ArrayList::new(self._hir.functions.length())
        let mut function_index: usize = 0
        while function_index < self._hir.functions.length() {
            let f: HirFunction = self._hir.functions⁅function_index⁆
            functions_builder.push(self.lower_function(f))
            function_index = function_index + 1
        }
        module.functions = functions_builder.to_array()
        module.type_table = self._types.destination
        return module
    }

    micro temporary(mut self) -> LocalId {
        let local: LocalId = LocalId { owner: self._function.unwrap(), index: self._next_local }
        self._next_local = self._next_local + 1
        return local
    }

    micro lower_captures(mut self, captures: [HirCapture]) -> [MirCapture] {
        let mut result: ArrayList<MirCapture> = ArrayList::new(captures.length())
        let mut index: usize = 0
        while index < captures.length() {
            let item: HirCapture = captures⁅index⁆
            result.push(MirCapture {
                source: item.source, local: item.local, field: item.field,
                ty: self.lower_type(item.ty), shared: item.shared
            })
            index = index + 1
        }
        return result.to_array()
    }

    micro lower_function(mut self, function: HirFunction) -> MirFunction {
        let mir_return_type: TypeId = self.lower_type(function.return_type)
        self._function = Some(function.declaration)
        self._next_local = function.local_count
        let captures: [MirCapture] = self.lower_captures(function.captures)
        let mut params: [MirParam] = []
        let mut param_index: usize = 0
        while param_index < function.params.length() {
            let p: HirParam = function.params⁅param_index⁆
            params = mir_push_item(params, MirParam {
                local: p.local,
                ty: self.lower_type(p.ty),
                is_mutable: p.is_mutable,
                is_self: p.is_self
            })
            param_index = param_index + 1
        }
        if function.body_block.is_none() {
            return MirFunction {
                implementation: function.implementation,
                declaration: function.declaration,
                symbol: function.symbol,
                name: function.name,
                package_name: function.package_name,
                namespace_name: function.namespace_name,
                params: params,
                local_count: self._next_local,
                captures: captures,
                return_type: mir_return_type,
                entry_block: None,
                blocks: [],
                value_count: 0,
                is_exported: false,
                export_case: function.export_case
            }
        }
        self._blocks = ArrayList::new(0)
        self._instructions = ArrayList::new(0)
        self._next_block = 1
        self._next_value = 0
        self._terminated = false
        self._loop_headers = []
        self._loop_exits = []
        let entry_label: utf8 = "entry"
        self._current_block = MirBlockId { index: 0 }
        self._current_label = entry_label
        self._current_block = MirBlockId { index: 0 }
        self._instructions = ArrayList::new(0)
        self._terminated = false

        let span: ValkyrieSpan = function.span
        self.lower_block_statements(function.body_block.unwrap())
        if !self._failed && !self._terminated {
            let body: HirBlock = self._hir.blocks⁅function.body_block.unwrap() as usize⁆
            if body.has_tail && body.tail >= 0 {
                let value: u32 = self.lower_expr(body.tail)
                if !self._failed && !self._terminated {
                    self.close_block(Return { value: value }, span)
                }
            }
            else if type_table_is_unit(self._types.destination, mir_return_type) {
                self.close_block(ReturnVoid, span)
            }
            else {
                self.fail_code("valkyrie.mir.missing_return", [
                    DiagnosticArgument { name: "function", value: function.symbol }
                ])
                self.close_block(Unreachable, span)
            }
        }
        if self._failed && !self._terminated {
            self.close_block(Unreachable, span)
        }

        return MirFunction {
            implementation: function.implementation,
            declaration: function.declaration,
            symbol: function.symbol,
            name: function.name,
            package_name: function.package_name,
            namespace_name: function.namespace_name,
            params: params,
            local_count: self._next_local,
            captures: captures,
            return_type: mir_return_type,
            entry_block: Some(MirBlockId { index: 0 }),
            blocks: self._blocks.to_array(),
            value_count: self._next_value,
            is_exported: function.is_exported,
            export_case: function.export_case
        }
    }

    micro lower_block_statements(mut self, block_id: i32) -> unit {
        if block_id < 0 || block_id as usize >= self._hir.blocks.length() {
            self.fail_code("valkyrie.mir.unknown_block", [])
            return
        }
        let block: HirBlock = self._hir.blocks⁅block_id as usize⁆
        let mut index: usize = 0
        while index < block.statements.length() && !self._failed && !self._terminated {
            self.lower_statement(block.statements⁅index⁆)
            index = index + 1
        }
    }

    micro lower_block_value(mut self, block_id: i32, declared_type: TypeId) -> u32 {
        self.lower_block_statements(block_id)
        if self._failed || self._terminated {
            return 0
        }
        let block: HirBlock = self._hir.blocks⁅block_id as usize⁆
        if block.has_tail && block.tail >= 0 {
            return self.lower_expr(block.tail)
        }
        return self.emit(ConstNull, declared_type, block.span)
    }

    micro lower_statement(mut self, stmt_id: i32) -> unit {
        if stmt_id < 0 || stmt_id as usize >= self._hir.statements.length() {
            self.fail_code("valkyrie.mir.unknown_statement", [])
            return
        }
        let stmt: HirStatement = self._hir.statements⁅stmt_id as usize⁆
        match stmt.kind {
            case Let { is_mutable, local, ty, has_init, init }:
                let lowered_ty: TypeId = self.lower_type(ty)
                let mut value: u32 = 0
                if has_init && init >= 0 {
                    value = self.lower_expr(init)
                }
                else {
                    value = self.emit(ConstNull, lowered_ty, stmt.span)
                }
                if !self._failed {
                    let stored: u32 = self.emit(StoreLocal { local: local, value: value, ty: lowered_ty }, lowered_ty, stmt.span)
                }
            case Assign { target, value }:
                let target_expr: HirExpr = self._hir.expressions⁅target as usize⁆
                let target_ty: TypeId = self.hir_expr_type(target)
                let assign_rhs: i32 = value
                match target_expr.kind {
                    case CaptureField { field }:
                        let rhs: u32 = self.lower_expr(value)
                        if self._failed { return }
                        let stored: u32 = self.emit(StoreCapture { field: field, value: rhs }, target_ty, stmt.span)
                    case Local { local }:
                        let rhs: u32 = self.lower_expr(value)
                        if self._failed {
                            return
                        }
                        let stored: u32 = self.emit(StoreLocal { local: local, value: rhs, ty: target_ty }, target_ty, stmt.span)
                    case Field { object, field }:
                        let object_value: u32 = self.lower_expr(object)
                        if self._failed {
                            return
                        }
                        let rhs: u32 = self.lower_expr(value)
                        if self._failed {
                            return
                        }
                        let stored: u32 = self.emit(FieldSet {
                            object: object_value,
                            field: field,
                            value: rhs
                        }, target_ty, stmt.span)
                    case Deref { value, mutable }:
                        let pointer_value: u32 = self.lower_expr(value)
                        if self._failed {
                            return
                        }
                        let rhs: u32 = self.lower_expr(assign_rhs)
                        if self._failed {
                            return
                        }
                        let stored: u32 = self.emit(PointerStore {
                            pointer: pointer_value,
                            value: rhs
                        }, target_ty, stmt.span)
                    else:
                        self.fail_code("valkyrie.mir.invalid_assign_target", [])
                }
            case Expr { expr }:
                let ignored: u32 = self.lower_expr(expr)
            case Return { has_value, value }:
                if has_value && value >= 0 {
                    let result: u32 = self.lower_expr(value)
                    if !self._failed && !self._terminated {
                        self.close_block(Return { value: result }, stmt.span)
                    }
                }
                else {
                    self.close_block(ReturnVoid, stmt.span)
                }
            case If { condition, then_block, has_else, else_block }:
                self.lower_if_statement(condition, then_block, has_else, else_block, stmt.span)
            case While { condition, body }:
                self.lower_while_statement(condition, body, stmt.span)
            case LoopIn { local, iterable, body, iterator_type, item_type, option_type, condition_type, into_iterator_declaration, next_declaration, some_variant, some_field }:
                self.lower_loop_in_statement(local, iterable, body, iterator_type, item_type, option_type, condition_type, into_iterator_declaration, next_declaration, some_variant, some_field, stmt.span)
            case Raise { value }:
                let payload: u32 = self.lower_expr(value)
                if !self._failed {
                    self.close_block(Raise { value: payload }, stmt.span)
                }
            case Break:
                if self._loop_exits.length() == 0 {
                    self.fail_code("valkyrie.mir.break_outside_loop", [])
                    return
                }
                let exit_id: MirBlockId = self._loop_exits⁅self._loop_exits.length() - 1⁆
                self.close_block(Jump { target: exit_id }, stmt.span)
            case Continue:
                if self._loop_headers.length() == 0 {
                    self.fail_code("valkyrie.mir.continue_outside_loop", [])
                    return
                }
                let header_id: MirBlockId = self._loop_headers⁅self._loop_headers.length() - 1⁆
                self.close_block(Jump { target: header_id }, stmt.span)
            case Nop:
                ()
        }
    }

    # 语句位置的块仍须求值尾部表达式以保留副作用（例如块尾调用返回 unit）。
    micro lower_statement_block_tail(mut self, block_id: i32) -> unit {
        if self._failed || self._terminated {
            return
        }
        if block_id < 0 || block_id as usize >= self._hir.blocks.length() {
            return
        }
        let block: HirBlock = self._hir.blocks⁅block_id as usize⁆
        if block.has_tail && block.tail >= 0 {
            let ignored: u32 = self.lower_expr(block.tail)
        }
    }

    micro lower_if_statement(mut self, condition: i32, then_block: i32, has_else: bool, else_block: i32, span: ValkyrieSpan) -> unit {
        let condition_value: u32 = self.lower_expr(condition)
        if self._failed {
            return
        }
        let then_id: MirBlockId = self.alloc_block()
        let else_id: MirBlockId = self.alloc_block()
        let join_id: MirBlockId = self.alloc_block()
        self.close_block(CondBranch { condition: condition_value, then_target: then_id, else_target: else_id }, span)

        self.open_block(then_id, "then")
        self.lower_block_statements(then_block)
        self.lower_statement_block_tail(then_block)
        let then_terminated: bool = self._terminated || self._failed
        if !self._failed && !self._terminated {
            self.close_block(Jump { target: join_id }, span)
        }

        self.open_block(else_id, "else")
        if has_else && else_block >= 0 {
            self.lower_block_statements(else_block)
            self.lower_statement_block_tail(else_block)
        }
        let else_terminated: bool = self._terminated || self._failed
        if !self._failed && !self._terminated {
            self.close_block(Jump { target: join_id }, span)
        }

        self.open_block(join_id, "join")
        if then_terminated && else_terminated {
            self.close_block(Unreachable, span)
        }
    }

    micro lower_loop_in_statement(
        mut self,
        local: LocalId,
        iterable: i32,
        body: i32,
        iterator_type: TypeId,
        item_type: TypeId,
        option_type: TypeId,
        condition_type: TypeId,
        into_iterator_declaration: DeclarationId,
        next_declaration: DeclarationId,
        some_variant: TypeVariantId,
        some_field: VariantFieldId,
        span: ValkyrieSpan
    ) -> unit {
        let iterable_value: u32 = self.lower_expr(iterable)
        if self._failed {
            return
        }
        let lowered_iterator_type: TypeId = self.lower_type(iterator_type)
        let lowered_item_type: TypeId = self.lower_type(item_type)
        let lowered_option_type: TypeId = self.lower_type(option_type)
        let iterator_value: u32 = self.emit(InvokeDirect {
            declaration: into_iterator_declaration,
            arguments: [iterable_value]
        }, lowered_iterator_type, span)
        let iterator_local: LocalId = self.temporary()
        let iterator_stored: u32 = self.emit(StoreLocal { local: iterator_local, value: iterator_value, ty: lowered_iterator_type }, lowered_iterator_type, span)
        let header_id: MirBlockId = self.alloc_block()
        let body_id: MirBlockId = self.alloc_block()
        let exit_id: MirBlockId = self.alloc_block()
        self.close_block(Jump { target: header_id }, span)
        self.open_block(header_id, "loop_header")
        let iterator_loaded: u32 = self.emit(LoadLocal { local: iterator_local, ty: lowered_iterator_type }, lowered_iterator_type, span)
        let step: u32 = self.emit(InvokeDirect {
            declaration: next_declaration,
            arguments: [iterator_loaded]
        }, lowered_option_type, span)
        let step_local: LocalId = self.temporary()
        let step_stored: u32 = self.emit(StoreLocal { local: step_local, value: step, ty: lowered_option_type }, lowered_option_type, span)
        let test_type: TypeId = self.lower_type(condition_type)
        let test_some: u32 = self.emit(VariantTest { value: step, variant: some_variant }, test_type, span)
        self.close_block(CondBranch { condition: test_some, then_target: body_id, else_target: exit_id }, span)
        self._loop_headers = mir_push_item(self._loop_headers, header_id)
        self._loop_exits = mir_push_item(self._loop_exits, exit_id)
        self.open_block(body_id, "loop_body")
        let step_loaded: u32 = self.emit(LoadLocal { local: step_local, ty: lowered_option_type }, lowered_option_type, span)
        let item: u32 = self.emit(VariantField { value: step_loaded, field: some_field }, lowered_item_type, span)
        let stored: u32 = self.emit(StoreLocal { local: local, value: item, ty: lowered_item_type }, lowered_item_type, span)
        self.lower_block_statements(body)
        self.lower_statement_block_tail(body)
        if !self._failed && !self._terminated {
            self.close_block(Jump { target: header_id }, span)
        }
        self._loop_headers = mir_drop_last_block(self._loop_headers)
        self._loop_exits = mir_drop_last_block(self._loop_exits)
        self.open_block(exit_id, "loop_exit")
    }

    micro hir_block_has_break(self, block_id: i32) -> bool {
        if block_id < 0 || block_id as usize >= self._hir.blocks.length() {
            return false
        }
        let block: HirBlock = self._hir.blocks⁅block_id as usize⁆
        let mut index: usize = 0
        while index < block.statements.length() {
            if self.hir_statement_has_break(block.statements⁅index⁆) {
                return true
            }
            index = index + 1
        }
        if block.has_tail && block.tail >= 0 {
            return self.hir_expr_has_break(block.tail)
        }
        return false
    }

    micro hir_statement_has_break(self, stmt_id: i32) -> bool {
        if stmt_id < 0 || stmt_id as usize >= self._hir.statements.length() {
            return false
        }
        let stmt: HirStatement = self._hir.statements⁅stmt_id as usize⁆
        match stmt.kind {
            case Break:
                return true
            case If { condition, then_block, has_else, else_block }:
                if self.hir_block_has_break(then_block) {
                    return true
                }
                if has_else && else_block >= 0 {
                    return self.hir_block_has_break(else_block)
                }
                return false
            case While { condition, body }:
                return self.hir_block_has_break(body)
            case LoopIn { local, iterable, body }:
                return self.hir_block_has_break(body)
            case Expr { expr }:
                return self.hir_expr_has_break(expr)
            case Return { has_value, value }:
                if has_value && value >= 0 {
                    return self.hir_expr_has_break(value)
                }
                return false
            else:
                return false
        }
    }

    micro hir_expr_has_break(self, expr_id: i32) -> bool {
        if expr_id < 0 || expr_id as usize >= self._hir.expressions.length() {
            return false
        }
        let expr: HirExpr = self._hir.expressions⁅expr_id as usize⁆
        match expr.kind {
            case Block { block }:
                return self.hir_block_has_break(block)
            case If { condition, then_block, has_else, else_block }:
                if self.hir_block_has_break(then_block) {
                    return true
                }
                if has_else && else_block >= 0 {
                    return self.hir_block_has_break(else_block)
                }
                return false
            case Match { scrutinee, arms }:
                let arm_count: i32 = self._hir.match_arms.length() as i32
                let mut arm_index: usize = 0
                while arm_index < arms.length() {
                    let arm_id: i32 = arms⁅arm_index⁆
                    if arm_id >= 0 && arm_id < arm_count {
                        let arm: HirMatchArm = self._hir.match_arms⁅arm_id as usize⁆
                        if self.hir_expr_has_break(arm.body) {
                            return true
                        }
                    }
                    arm_index = arm_index + 1
                }
                return false
            else:
                return false
        }
    }

    micro lower_while_statement(mut self, condition: i32, body: i32, span: ValkyrieSpan) -> unit {
        let header_id: MirBlockId = self.alloc_block()
        let body_id: MirBlockId = self.alloc_block()
        let exit_id: MirBlockId = self.alloc_block()
        self.close_block(Jump { target: header_id }, span)

        self.open_block(header_id, "while_cond")
        let condition_value: u32 = self.lower_expr(condition)
        if self._failed {
            return
        }
        self.close_block(CondBranch { condition: condition_value, then_target: body_id, else_target: exit_id }, span)

        self._loop_headers = mir_push_item(self._loop_headers, header_id)
        self._loop_exits = mir_push_item(self._loop_exits, exit_id)
        self.open_block(body_id, "while_body")
        self.lower_block_statements(body)
        self.lower_statement_block_tail(body)
        if !self._failed && !self._terminated {
            self.close_block(Jump { target: header_id }, span)
        }
        self._loop_headers = mir_drop_last_block(self._loop_headers)
        self._loop_exits = mir_drop_last_block(self._loop_exits)

        self.open_block(exit_id, "while_exit")
        let mut condition_is_true: bool = false
        if condition >= 0 && condition < self._hir.expressions.length() as i32 {
            let cond_expr: HirExpr = self._hir.expressions⁅condition as usize⁆
            match cond_expr.kind {
                case BoolLiteral { value }:
                    if value {
                        condition_is_true = true
                    }
                else:
                    ()
            }
        }
        if condition_is_true && !self.hir_block_has_break(body) {
            self.close_block(Unreachable, span)
        }
    }
}
