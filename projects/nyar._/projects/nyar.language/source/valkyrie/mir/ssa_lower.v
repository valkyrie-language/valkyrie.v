namespace nyar.language.valkyrie.mir;

using nyar.language.valkyrie;
using nyar.language.valkyrie.mir;

using std.collection.{ArrayList};
using std.data.text.valkyrie;
using nyar.language.valkyrie.hir;

class MirLowerer {
    _hir: HirModule
    _blocks: ArrayList<MirBlock>
    _instructions: ArrayList<MirInstruction>
    _current_block: u32
    _current_label: utf8
    _next_block: u32
    _next_value: u32
    _terminated: bool
    _failed: bool
    _error_code: utf8
    _error_arguments: [DiagnosticArgument]
    _loop_headers: [u32]
    _loop_exits: [u32]
    _current_owner_type: utf8
}

imply MirLowerer {
    micro new(hir: HirModule) -> Self {
        return MirLowerer {
            _hir: hir,
            _blocks: ArrayList::new(0),
            _instructions: ArrayList::new(0),
            _current_block: 0,
            _current_label: "entry",
            _next_block: 1,
            _next_value: 0,
            _terminated: false,
            _failed: false,
            _error_code: "",
            _error_arguments: [],
            _loop_headers: [],
            _loop_exits: [],
            _current_owner_type: ""
        }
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

    micro alloc_block(mut self) -> u32 {
        let id: u32 = self._next_block
        self._next_block = self._next_block + 1
        return id
    }

    micro open_block(mut self, block_id: u32, label: utf8) -> unit {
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

    micro emit(mut self, kind: MirInstructionKind, ty: utf8, span: ValkyrieSpan) -> u32 {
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

    micro hir_expr_type(self, expr_id: i32) -> utf8 {
        if expr_id < 0 || expr_id as usize >= self._hir.expressions.length() {
            return "unit"
        }
        return self._hir.expressions⁅expr_id as usize⁆.ty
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
            let mut field_references: [u32] = []
            let mut field_index: usize = 0
            while field_index < item.fields.length() {
                let f: HirField = item.fields⁅field_index⁆
                fields = mir_push_item(fields, MirField { name: f.name, ty: f.ty, is_mutable: f.is_mutable })
                if mir_type_is_reference(f.ty) {
                    field_references = mir_push_item(field_references, (field_index * 8) as u32)
                }
                field_index = field_index + 1
            }
            types_builder.push(MirTypeDecl {
                name: item.name,
                namespace_name: item.namespace_name,
                kind: Structure,
                fields: fields,
                variants: [],
                variant_decls: [],
                member_values: [],
                reference_offsets: field_references,
                carrier_reference_offsets: []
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
                let mut field_types: [utf8] = []
                let mut variant_references: [u32] = []
                let mut field_index: usize = 0
                while field_index < variant.fields.length() {
                    let variant_field: HirField = variant.fields⁅field_index⁆
                    field_names = mir_push_item(field_names, variant_field.name)
                    field_types = mir_push_item(field_types, variant_field.ty)
                    if mir_type_is_reference(variant_field.ty) {
                        variant_references = mir_push_item(variant_references, (field_index * 8) as u32)
                    }
                    field_index = field_index + 1
                }
                variant_decls = mir_push_item(variant_decls, MirVariantDecl {
                    name: variant.name,
                    fields: field_names,
                    field_types: field_types,
                    reference_offsets: variant_references
                })
                variant_index = variant_index + 1
            }
            types_builder.push(MirTypeDecl {
                name: item.name,
                namespace_name: item.namespace_name,
                kind: Unite,
                fields: [],
                variants: variant_names,
                variant_decls: variant_decls,
                member_values: [],
                reference_offsets: [],
                carrier_reference_offsets: [8 as u32]
            })
            unite_index = unite_index + 1
        }
        let mut enum_index: usize = 0
        while enum_index < self._hir.enum_declarations.length() {
            let item: HirEnum = self._hir.enum_declarations⁅enum_index⁆
            types_builder.push(MirTypeDecl {
                name: item.name,
                namespace_name: item.namespace_name,
                kind: Enum,
                fields: [],
                variants: item.variants,
                variant_decls: [],
                member_values: [],
                reference_offsets: [],
                carrier_reference_offsets: [8 as u32]
            })
            enum_index = enum_index + 1
        }
        let mut flag_index: usize = 0
        while flag_index < self._hir.flags.length() {
            let item: HirFlags = self._hir.flags⁅flag_index⁆
            let mut member_names: [utf8] = []
            let mut member_values: [utf8] = []
            let mut member_index: usize = 0
            while member_index < item.members.length() {
                let member: HirFlagMember = item.members⁅member_index⁆
                member_names = mir_push_item(member_names, member.name)
                member_values = mir_push_item(member_values, member.value)
                member_index = member_index + 1
            }
            types_builder.push(MirTypeDecl {
                name: item.name,
                namespace_name: item.namespace_name,
                kind: Flags,
                fields: [],
                variants: member_names,
                variant_decls: [],
                member_values: member_values,
                reference_offsets: [],
                carrier_reference_offsets: []
            })
            flag_index = flag_index + 1
        }
        module.types = types_builder.to_array()
        let mut functions_builder: ArrayList<MirFunction> = ArrayList::new(self._hir.functions.length())
        let mut function_index: usize = 0
        while function_index < self._hir.functions.length() {
            let f: HirFunction = self._hir.functions⁅function_index⁆
            let lowered: MirFunction = self.lower_function(f)
            functions_builder.push(lowered)
            function_index = function_index + 1
        }
        module.functions = functions_builder.to_array()
        return module
    }

    micro lower_function(mut self, function: HirFunction) -> MirFunction {
        self._current_owner_type = function.owner_type
        let mut external_declaration: bool = function.body_block < 0
        if !external_declaration && (function.body_block as usize) < self._hir.blocks.length() {
            let mut is_host_contract: bool = false
            let mut attr_index: usize = 0
            while attr_index < function.attributes.length() {
                if function.attributes⁅attr_index⁆.name == "host_contract" {
                    is_host_contract = true
                }
                attr_index = attr_index + 1
            }
            let host_body: HirBlock = self._hir.blocks⁅function.body_block as usize⁆
            if is_host_contract && host_body.statements.length() == 0 && !host_body.has_tail {
                external_declaration = true
            }
        }
        if external_declaration {
            return MirFunction {
                declaration: function.declaration,
                symbol: function.symbol,
                name: function.name,
                package_name: function.package_name,
                namespace_name: function.namespace_name,
                params: [],
                return_type: function.return_type,
                entry_block: 0,
                blocks: [],
                value_count: 0,
                is_exported: false,
                attributes: function.attributes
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
        self._current_block = 0
        self._current_label = entry_label
        self._current_block = 0
        self._instructions = ArrayList::new(0)
        self._terminated = false

        let span: ValkyrieSpan = function.span
        self.lower_block_statements(function.body_block)
        if !self._failed && !self._terminated {
            let body: HirBlock = self._hir.blocks⁅function.body_block as usize⁆
            if body.has_tail && body.tail >= 0 {
                let value: u32 = self.lower_expr(body.tail)
                if !self._failed {
                    self.close_block(Return { value: value }, span)
                }
            }
            else if valkyrie_type_is_unit(function.return_type) || function.return_type == "" {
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

        let mut params: [MirParam] = []
        let mut param_index: usize = 0
        while param_index < function.params.length() {
            let p: HirParam = function.params⁅param_index⁆
            params = mir_push_item(params, MirParam {
                name: p.name,
                ty: p.ty,
                is_mutable: p.is_mutable,
                is_self: p.is_self
            })
            param_index = param_index + 1
        }
        return MirFunction {
            declaration: function.declaration,
            symbol: function.symbol,
            name: function.name,
            package_name: function.package_name,
            namespace_name: function.namespace_name,
            params: params,
            return_type: function.return_type,
            entry_block: 0,
            blocks: self._blocks.to_array(),
            value_count: self._next_value,
            is_exported: function.is_exported,
            attributes: function.attributes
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

    micro lower_block_value(mut self, block_id: i32, declared_type: utf8) -> u32 {
        self.lower_block_statements(block_id)
        if self._failed {
            return 0
        }
        if self._terminated {
            return self.alloc_value()
        }
        if block_id < 0 || block_id as usize >= self._hir.blocks.length() {
            return self.alloc_value()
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
            case Let { is_mutable, name, ty, has_init, init }:
                let mut value: u32 = 0
                if has_init && init >= 0 {
                    value = self.lower_expr(init)
                }
                else {
                    value = self.emit(ConstNull, ty, stmt.span)
                }
                if !self._failed {
                    let stored: u32 = self.emit(StoreLocal { name: name, value: value, ty: ty }, ty, stmt.span)
                }
            case Assign { target, op, value }:
                let target_expr: HirExpr = self._hir.expressions⁅target as usize⁆
                let assign_rhs: i32 = value
                match target_expr.kind {
                    case Name { path }:
                        let rhs: u32 = self.lower_expr(value)
                        if self._failed {
                            return
                        }
                        if valkyrie_assign_operator_is_plain(op) {
                            let stored: u32 = self.emit(StoreLocal { name: path, value: rhs, ty: target_expr.ty }, target_expr.ty, stmt.span)
                        }
                        else {
                            let loaded: u32 = self.emit(LoadLocal { name: path, ty: target_expr.ty }, target_expr.ty, target_expr.span)
                            let operator: ValkyrieBinaryOperator = mir_compound_operator(op)
                            let combined: u32 = self.emit(Binary { op: operator, left: loaded, right: rhs }, target_expr.ty, stmt.span)
                            let stored: u32 = self.emit(StoreLocal { name: path, value: combined, ty: target_expr.ty }, target_expr.ty, stmt.span)
                        }
                    case Field { object, field }:
                        let object_value: u32 = self.lower_expr(object)
                        if self._failed {
                            return
                        }
                        let rhs: u32 = self.lower_expr(value)
                        if self._failed {
                            return
                        }
                        if !valkyrie_assign_operator_is_plain(op) {
                            self.fail_code("valkyrie.mir.compound_field_assign", [
                                DiagnosticArgument { name: "operator", value: valkyrie_assign_operator_text(op) }
                            ])
                            return
                        }
                        let stored: u32 = self.emit(FieldSet {
                            object: object_value,
                            field: field,
                            value: rhs
                        }, target_expr.ty, stmt.span)
                    case Deref { value, mutable }:
                        let pointer_value: u32 = self.lower_expr(value)
                        if self._failed {
                            return
                        }
                        let rhs: u32 = self.lower_expr(assign_rhs)
                        if self._failed {
                            return
                        }
                        if !valkyrie_assign_operator_is_plain(op) {
                            self.fail_code("valkyrie.mir.compound_pointer_assign", [
                                DiagnosticArgument { name: "operator", value: valkyrie_assign_operator_text(op) }
                            ])
                            return
                        }
                        let stored: u32 = self.emit(PointerStore {
                            pointer: pointer_value,
                            value: rhs
                        }, target_expr.ty, stmt.span)
                    case Index { object, index, cardinal }:
                        let object_value: u32 = self.lower_expr(object)
                        if self._failed {
                            return
                        }
                        let index_value: u32 = self.lower_expr(index)
                        if self._failed {
                            return
                        }
                        let rhs: u32 = self.lower_expr(value)
                        if self._failed {
                            return
                        }
                        if !valkyrie_assign_operator_is_plain(op) {
                            self.fail_code("valkyrie.mir.compound_index_assign", [
                                DiagnosticArgument { name: "operator", value: valkyrie_assign_operator_text(op) }
                            ])
                            return
                        }
                        let stored: u32 = self.emit(ArraySet {
                            object: object_value,
                            index: index_value,
                            value: rhs,
                            cardinal: cardinal
                        }, target_expr.ty, stmt.span)
                    else:
                        self.fail_code("valkyrie.mir.invalid_assign_target", [])
                }
            case Expr { expr }:
                let ignored: u32 = self.lower_expr(expr)
            case Return { has_value, value }:
                if has_value && value >= 0 {
                    let result: u32 = self.lower_expr(value)
                    if !self._failed {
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
            case LoopIn { name, iterable, body }:
                self.lower_loop_in_statement(name, iterable, body, stmt.span)
            case Break:
                if self._loop_exits.length() == 0 {
                    self.fail_code("valkyrie.mir.break_outside_loop", [])
                    return
                }
                let exit_id: u32 = self._loop_exits⁅self._loop_exits.length() - 1⁆
                self.close_block(Jump { target: exit_id }, stmt.span)
            case Continue:
                if self._loop_headers.length() == 0 {
                    self.fail_code("valkyrie.mir.continue_outside_loop", [])
                    return
                }
                let header_id: u32 = self._loop_headers⁅self._loop_headers.length() - 1⁆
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
        let then_id: u32 = self.alloc_block()
        let else_id: u32 = self.alloc_block()
        let join_id: u32 = self.alloc_block()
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

    micro lower_loop_in_statement(mut self, name: utf8, iterable: i32, body: i32, span: ValkyrieSpan) -> unit {
        let iterable_value: u32 = self.lower_expr(iterable)
        if self._failed {
            return
        }
        let stored: u32 = self.emit(StoreLocal { name: name, value: iterable_value, ty: "any" }, "any", span)
        let header_id: u32 = self.alloc_block()
        let body_id: u32 = self.alloc_block()
        let exit_id: u32 = self.alloc_block()
        self.close_block(Jump { target: header_id }, span)
        self.open_block(header_id, "loop_header")
        self.close_block(Jump { target: body_id }, span)
        self._loop_headers = mir_push_item(self._loop_headers, header_id)
        self._loop_exits = mir_push_item(self._loop_exits, exit_id)
        self.open_block(body_id, "loop_body")
        self.lower_block_statements(body)
        self.lower_statement_block_tail(body)
        if !self._failed && !self._terminated {
            self.close_block(Jump { target: exit_id }, span)
        }
        self._loop_headers = mir_drop_last_u32(self._loop_headers)
        self._loop_exits = mir_drop_last_u32(self._loop_exits)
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
            case LoopIn { name, iterable, body }:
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
        let header_id: u32 = self.alloc_block()
        let body_id: u32 = self.alloc_block()
        let exit_id: u32 = self.alloc_block()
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
        self._loop_headers = mir_drop_last_u32(self._loop_headers)
        self._loop_exits = mir_drop_last_u32(self._loop_exits)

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
