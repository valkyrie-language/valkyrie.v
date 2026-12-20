namespace nyar.language.valkyrie.mir;

using std.data.text.valkyrie;
using nyar.language.valkyrie.hir;

# Valkyrie 私有 MIR：验证后的 CFG、值、调用与返回事实。
# 值名格式固定为 `v<id>`；由 `mir_value_name` 唯一生成，不再硬编码小 id 表。

structure MirField {
    name: utf8
    ty: utf8
    is_mutable: bool
}

structure MirTypeDecl {
    name: utf8
    namespace_name: utf8
    kind: utf8
    fields: [MirField]
    variants: [utf8]
}

structure MirParam {
    name: utf8
    ty: utf8
    is_mutable: bool
    is_self: bool
}

unite MirTerminator {
    ReturnVoid
    [constructor]
    Return { value: u32 }
    [constructor]
    Jump { target: u32 }
    [constructor]
    CondBranch { condition: u32, then_target: u32, else_target: u32 }
    Unreachable
}

unite MirInstructionKind {
    [constructor]
    ConstInt { value: utf8 }
    [constructor]
    ConstFloat { value: utf8 }
    [constructor]
    ConstString { value: utf8 }
    [constructor]
    ConstBool { value: bool }
    ConstNull
    [constructor]
    Unary { op: utf8, operand: u32 }
    [constructor]
    Binary { op: utf8, left: u32, right: u32 }
    [constructor]
    Call { symbol: utf8, arguments: [u32], return_type: utf8 }
    [constructor]
    FieldGet { object: u32, field: utf8 }
    [constructor]
    FieldSet { object: u32, field: utf8, value: u32 }
    [constructor]
    ArrayGet { object: u32, index: u32, cardinal: bool }
    [constructor]
    StructNew { type_name: utf8, field_names: [utf8], field_values: [u32] }
    [constructor]
    ArrayLiteral { elements: [u32] }
    [constructor]
    EnumVariant { type_name: utf8, variant: utf8 }
    [constructor]
    VariantConstruct { type_name: utf8, variant: utf8, field_names: [utf8], field_values: [u32] }
    [constructor]
    VariantTest { value: u32, type_name: utf8, variant: utf8 }
    [constructor]
    VariantField { value: u32, type_name: utf8, variant: utf8, field: utf8 }
    [constructor]
    Cast { value: u32, ty: utf8 }
    [constructor]
    LoadLocal { name: utf8, ty: utf8 }
    [constructor]
    StoreLocal { name: utf8, value: u32, ty: utf8 }
    Nop
}

structure MirInstruction {
    result: u32
    ty: utf8
    kind: MirInstructionKind
    span: ValkyrieSpan
}

structure MirBlock {
    id: u32
    label: utf8
    instructions: [MirInstruction]
    terminator: MirTerminator
    span: ValkyrieSpan
}

structure MirFunction {
    symbol: utf8
    name: utf8
    package_name: utf8
    namespace_name: utf8
    params: [MirParam]
    return_type: utf8
    entry_block: u32
    blocks: [MirBlock]
    value_count: u32
    is_exported: bool
    attributes: [ValkyrieAttribute]
}

structure MirModule {
    package_name: utf8
    name: utf8
    namespace_name: utf8
    imports: [utf8]
    functions: [MirFunction]
    types: [MirTypeDecl]
}

micro mir_push_item<T>(items: [T], value: T) -> [T] {
    let mut list: ArrayList<T> = ArrayList::new(items.length() + 1)
    let mut index: usize = 0
    while index < items.length() {
        list.push(items⁅index⁆)
        index = index + 1
    }
    list.push(value)
    return list.to_array()
}

micro mir_value_name(id: u32) -> utf8 {
    return "v" ++ "{id}"
}

micro mir_empty_module(package_name: utf8, name: utf8) -> MirModule {
    return MirModule {
        package_name: package_name,
        name: name,
        namespace_name: "",
        imports: [],
        functions: [],
        types: []
    }
}

micro mir_has_value_ref(value: u32, value_count: u32) -> bool {
    return value < value_count
}

# 验证单函数 MIR 的结构闭合：入口存在、分支目标存在、值引用在范围内。
# 返回空串表示通过；否则为首个失败描述。
micro mir_verify_function(function: MirFunction) -> utf8 {
    let mut entry_found: bool = false
    let mut block_index: usize = 0
    while block_index < function.blocks.length() {
        let block: MirBlock = function.blocks⁅block_index⁆
        if block.id == function.entry_block {
            entry_found = true
        }
        let mut instruction_index: usize = 0
        while instruction_index < block.instructions.length() {
            let instruction: MirInstruction = block.instructions⁅instruction_index⁆
            if instruction.result >= function.value_count {
                return "MIR 指令结果值越界：" ++ "{instruction.result}"
            }
            match instruction.kind {
                case Unary { op, operand }:
                    if !mir_has_value_ref(operand, function.value_count) {
                        return "MIR 一元运算引用越界：" ++ function.symbol
                    }
                case Binary { op, left, right }:
                    if !mir_has_value_ref(left, function.value_count) || !mir_has_value_ref(right, function.value_count) {
                        return "MIR 二元运算引用越界：" ++ function.symbol
                    }
                case Call { symbol, arguments, return_type }:
                    if symbol.length() == 0 {
                        return "MIR 调用缺少目标符号：" ++ function.symbol
                    }
                    let mut arg_index: usize = 0
                    while arg_index < arguments.length() {
                        if !mir_has_value_ref(arguments⁅arg_index⁆, function.value_count) {
                            return "MIR 调用参数引用越界：" ++ function.symbol
                        }
                        arg_index = arg_index + 1
                    }
                case FieldGet { object, field }:
                    if !mir_has_value_ref(object, function.value_count) {
                        return "MIR 字段访问引用越界：" ++ function.symbol
                    }
                case FieldSet { object, field, value }:
                    if !mir_has_value_ref(object, function.value_count) || !mir_has_value_ref(value, function.value_count) {
                        return "MIR 字段写入引用越界：" ++ function.symbol
                    }
                case ArrayGet { object, index, cardinal }:
                    if !mir_has_value_ref(object, function.value_count) || !mir_has_value_ref(index, function.value_count) {
                        return "MIR 索引访问引用越界：" ++ function.symbol
                    }
                case StructNew { type_name, field_names, field_values }:
                    let mut field_index: usize = 0
                    while field_index < field_values.length() {
                        if !mir_has_value_ref(field_values⁅field_index⁆, function.value_count) {
                            return "MIR 结构构造引用越界：" ++ function.symbol
                        }
                        field_index = field_index + 1
                    }
                case ArrayLiteral { elements }:
                    let mut array_index: usize = 0
                    while array_index < elements.length() {
                        if !mir_has_value_ref(elements⁅array_index⁆, function.value_count) {
                            return "MIR 数组字面量引用越界：" ++ function.symbol
                        }
                        array_index = array_index + 1
                    }
                case VariantConstruct { type_name, variant, field_names, field_values }:
                    let mut variant_field_index: usize = 0
                    while variant_field_index < field_values.length() {
                        if !mir_has_value_ref(field_values⁅variant_field_index⁆, function.value_count) {
                            return "MIR 变体构造引用越界：" ++ function.symbol
                        }
                        variant_field_index = variant_field_index + 1
                    }
                case VariantTest { value, type_name, variant }:
                    if !mir_has_value_ref(value, function.value_count) {
                        return "MIR 变体判定引用越界：" ++ function.symbol
                    }
                case VariantField { value, type_name, variant, field }:
                    if !mir_has_value_ref(value, function.value_count) {
                        return "MIR 变体字段引用越界：" ++ function.symbol
                    }
                case Cast { value, ty }:
                    if !mir_has_value_ref(value, function.value_count) {
                        return "MIR 转换引用越界：" ++ function.symbol
                    }
                case StoreLocal { name, value, ty }:
                    if !mir_has_value_ref(value, function.value_count) {
                        return "MIR 局部写入引用越界：" ++ function.symbol
                    }
                else:
                    ()
            }
            instruction_index = instruction_index + 1
        }
        match block.terminator {
            case Return { value }:
                if !mir_has_value_ref(value, function.value_count) {
                    return "MIR 返回值引用越界：" ++ function.symbol
                }
            case Jump { target }:
                ()
            case CondBranch { condition, then_target, else_target }:
                if !mir_has_value_ref(condition, function.value_count) {
                    return "MIR 条件引用越界：" ++ function.symbol
                }
            else:
                ()
        }
        block_index = block_index + 1
    }
    if !entry_found {
        return "MIR 缺少入口块：" ++ function.symbol
    }
    return ""
}

# 验证分支目标确实落在当前函数块集合中。
micro mir_verify_targets(function: MirFunction) -> utf8 {
    let mut block_index: usize = 0
    while block_index < function.blocks.length() {
        let block: MirBlock = function.blocks⁅block_index⁆
        match block.terminator {
            case Jump { target }:
                if !mir_function_has_block(function, target) {
                    return "MIR 跳转目标块不存在：" ++ function.symbol
                }
            case CondBranch { condition, then_target, else_target }:
                if !mir_function_has_block(function, then_target) || !mir_function_has_block(function, else_target) {
                    return "MIR 条件分支目标块不存在：" ++ function.symbol
                }
            else:
                ()
        }
        block_index = block_index + 1
    }
    return ""
}

micro mir_function_has_block(function: MirFunction, block_id: u32) -> bool {
    let mut index: usize = 0
    while index < function.blocks.length() {
        if function.blocks⁅index⁆.id == block_id {
            return true
        }
        index = index + 1
    }
    return false
}

class MirLowerer {
    _hir: HirModule
    _blocks: [MirBlock]
    _instructions: [MirInstruction]
    _current_block: u32
    _current_label: utf8
    _next_block: u32
    _next_value: u32
    _terminated: bool
    _failed: bool
    _error_message: utf8
    _loop_headers: [u32]
    _loop_exits: [u32]
}

imply MirLowerer {
    micro new(hir: HirModule) -> Self {
        return MirLowerer {
            _hir: hir,
            _blocks: [],
            _instructions: [],
            _current_block: 0,
            _current_label: "entry",
            _next_block: 1,
            _next_value: 0,
            _terminated: false,
            _failed: false,
            _error_message: "",
            _loop_headers: [],
            _loop_exits: []
        }
    }

    micro failed(self) -> bool {
        return self._failed
    }

    micro error_message(self) -> utf8 {
        return self._error_message
    }

    micro fail(mut self, message: utf8) -> unit {
        if self._failed {
            return
        }
        self._failed = true
        self._error_message = message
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
        self._instructions = []
        self._terminated = false
    }

    micro close_block(mut self, terminator: MirTerminator, span: ValkyrieSpan) -> unit {
        if self._terminated {
            return
        }
        self._blocks = mir_push_item(self._blocks, MirBlock {
            id: self._current_block,
            label: self._current_label,
            instructions: self._instructions,
            terminator: terminator,
            span: span
        })
        self._instructions = []
        self._terminated = true
    }

    micro emit(mut self, kind: MirInstructionKind, ty: utf8, span: ValkyrieSpan) -> u32 {
        let result: u32 = self.alloc_value()
        self._instructions = mir_push_item(self._instructions, MirInstruction {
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
        let mut import_index: usize = 0
        while import_index < self._hir.imports.length() {
            module.imports = mir_push_item(module.imports, self._hir.imports⁅import_index⁆.path)
            import_index = import_index + 1
        }
        let mut struct_index: usize = 0
        while struct_index < self._hir.structures.length() {
            let item: HirStruct = self._hir.structures⁅struct_index⁆
            let mut fields: [MirField] = []
            let mut field_index: usize = 0
            while field_index < item.fields.length() {
                let f: HirField = item.fields⁅field_index⁆
                fields = mir_push_item(fields, MirField { name: f.name, ty: f.ty, is_mutable: f.is_mutable })
                field_index = field_index + 1
            }
            module.types = mir_push_item(module.types, MirTypeDecl {
                name: item.name,
                namespace_name: item.namespace_name,
                kind: "structure",
                fields: fields,
                variants: []
            })
            struct_index = struct_index + 1
        }
        let mut unite_index: usize = 0
        while unite_index < self._hir.unites.length() {
            let item: HirUnite = self._hir.unites⁅unite_index⁆
            let mut variant_names: [utf8] = []
            let mut variant_index: usize = 0
            while variant_index < item.variants.length() {
                variant_names = mir_push_item(variant_names, item.variants⁅variant_index⁆.name)
                variant_index = variant_index + 1
            }
            module.types = mir_push_item(module.types, MirTypeDecl {
                name: item.name,
                namespace_name: item.namespace_name,
                kind: "unite",
                fields: [],
                variants: variant_names
            })
            unite_index = unite_index + 1
        }
        let mut enum_index: usize = 0
        while enum_index < self._hir.enum_declarations.length() {
            let item: HirEnum = self._hir.enum_declarations⁅enum_index⁆
            module.types = mir_push_item(module.types, MirTypeDecl {
                name: item.name,
                namespace_name: item.namespace_name,
                kind: "enum",
                fields: [],
                variants: item.variants
            })
            enum_index = enum_index + 1
        }
        let mut function_index: usize = 0
        while function_index < self._hir.functions.length() {
            let f: HirFunction = self._hir.functions⁅function_index⁆
            let lowered: MirFunction = self.lower_function(f)
            module.functions = mir_push_item(module.functions, lowered)
            function_index = function_index + 1
        }
        return module
    }

    micro lower_function(mut self, function: HirFunction) -> MirFunction {
        self._blocks = []
        self._instructions = []
        self._next_block = 1
        self._next_value = 0
        self._terminated = false
        self._loop_headers = []
        self._loop_exits = []
        let entry_label: utf8 = "entry"
        self._current_block = 0
        self._current_label = entry_label
        self._current_block = 0
        self._instructions = []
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
            else if function.return_type == "unit" || function.return_type == "void" || function.return_type == "" {
                self.close_block(ReturnVoid, span)
            }
            else {
                self.fail("非 unit 函数缺少返回值：" ++ function.symbol)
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
            symbol: function.symbol,
            name: function.name,
            package_name: function.package_name,
            namespace_name: function.namespace_name,
            params: params,
            return_type: function.return_type,
            entry_block: 0,
            blocks: self._blocks,
            value_count: self._next_value,
            is_exported: function.is_exported,
            attributes: function.attributes
        }
    }

    micro lower_block_statements(mut self, block_id: i32) -> unit {
        if block_id < 0 || block_id as usize >= self._hir.blocks.length() {
            self.fail("MIR 遇到未知代码块")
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
            self.fail("MIR 遇到未知语句")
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
                match target_expr.kind {
                    case Name { path }:
                        let rhs: u32 = self.lower_expr(value)
                        if self._failed {
                            return
                        }
                        if op == "=" {
                            let stored: u32 = self.emit(StoreLocal { name: path, value: rhs, ty: target_expr.ty }, target_expr.ty, stmt.span)
                        }
                        else {
                            let loaded: u32 = self.emit(LoadLocal { name: path, ty: target_expr.ty }, target_expr.ty, target_expr.span)
                            let operator: utf8 = mir_compound_operator(op)
                            if operator.length() == 0 {
                                self.fail("不支持的复合赋值运算：" ++ op)
                                return
                            }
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
                        if op != "=" {
                            self.fail("字段赋值不支持复合运算：" ++ op)
                            return
                        }
                        let stored: u32 = self.emit(FieldSet {
                            object: object_value,
                            field: field,
                            value: rhs
                        }, target_expr.ty, stmt.span)
                    else:
                        self.fail("赋值目标必须是局部变量或字段")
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
            case Break:
                if self._loop_exits.length() == 0 {
                    self.fail("break 出现在循环之外")
                    return
                }
                let exit_id: u32 = self._loop_exits⁅self._loop_exits.length() - 1⁆
                self.close_block(Jump { target: exit_id }, stmt.span)
            case Continue:
                if self._loop_headers.length() == 0 {
                    self.fail("continue 出现在循环之外")
                    return
                }
                let header_id: u32 = self._loop_headers⁅self._loop_headers.length() - 1⁆
                self.close_block(Jump { target: header_id }, stmt.span)
            case Nop:
                ()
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
        if !self._failed && !self._terminated {
            self.close_block(Jump { target: join_id }, span)
        }
        let then_terminated: bool = self._terminated || self._failed

        self.open_block(else_id, "else")
        if has_else && else_block >= 0 {
            self.lower_block_statements(else_block)
        }
        if !self._failed && !self._terminated {
            self.close_block(Jump { target: join_id }, span)
        }
        let else_terminated: bool = self._terminated || self._failed

        self.open_block(join_id, "join")
        if then_terminated && else_terminated {
            self.close_block(Unreachable, span)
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
        if !self._failed && !self._terminated {
            self.close_block(Jump { target: header_id }, span)
        }
        self._loop_headers = mir_drop_last_u32(self._loop_headers)
        self._loop_exits = mir_drop_last_u32(self._loop_exits)

        self.open_block(exit_id, "while_exit")
    }

    micro lower_expr(mut self, expr_id: i32) -> u32 {
        if expr_id < 0 || expr_id as usize >= self._hir.expressions.length() {
            self.fail("MIR 遇到未知表达式")
            return 0
        }
        let expr: HirExpr = self._hir.expressions⁅expr_id as usize⁆
        let span: ValkyrieSpan = expr.span
        let expr_type: utf8 = expr.ty
        match expr.kind {
            case IntegerLiteral { value }:
                return self.emit(ConstInt { value: value }, expr_type, span)
            case FloatLiteral { value }:
                return self.emit(ConstFloat { value: value }, expr_type, span)
            case StringLiteral { value }:
                return self.emit(ConstString { value: value }, expr_type, span)
            case BoolLiteral { value }:
                return self.emit(ConstBool { value: value }, expr_type, span)
            case NullLiteral:
                return self.emit(ConstNull, expr_type, span)
            case Name { path }:
                return self.emit(LoadLocal { name: path, ty: expr_type }, expr_type, span)
            case Unary { op, operand }:
                let value: u32 = self.lower_expr(operand)
                if self._failed {
                    return 0
                }
                return self.emit(Unary { op: op, operand: value }, expr_type, span)
            case Binary { op, left, right }:
                let left_value: u32 = self.lower_expr(left)
                if self._failed {
                    return 0
                }
                let right_value: u32 = self.lower_expr(right)
                if self._failed {
                    return 0
                }
                return self.emit(Binary { op: op, left: left_value, right: right_value }, expr_type, span)
            case Call { symbol, callee_text, arguments }:
                let mut argument_values: [u32] = []
                let mut index: usize = 0
                while index < arguments.length() && !self._failed {
                    let arg_value: u32 = self.lower_expr(arguments⁅index⁆)
                    argument_values = mir_push_item(argument_values, arg_value)
                    index = index + 1
                }
                if self._failed {
                    return 0
                }
                return self.emit(Call { symbol: symbol, arguments: argument_values, return_type: expr_type }, expr_type, span)
            case Field { object, field }:
                let object_value: u32 = self.lower_expr(object)
                if self._failed {
                    return 0
                }
                return self.emit(FieldGet { object: object_value, field: field }, expr_type, span)
            case Index { object, index, cardinal }:
                let object_value: u32 = self.lower_expr(object)
                if self._failed {
                    return 0
                }
                let index_value: u32 = self.lower_expr(index)
                if self._failed {
                    return 0
                }
                return self.emit(ArrayGet { object: object_value, index: index_value, cardinal: cardinal }, expr_type, span)
            case Cast { value, ty }:
                let inner: u32 = self.lower_expr(value)
                if self._failed {
                    return 0
                }
                return self.emit(Cast { value: inner, ty: ty }, expr_type, span)
            case StructLiteral { type_name, field_names, field_values }:
                let mut values: [u32] = []
                let mut index: usize = 0
                while index < field_values.length() && !self._failed {
                    let item_value: u32 = self.lower_expr(field_values⁅index⁆)
                    values = mir_push_item(values, item_value)
                    index = index + 1
                }
                if self._failed {
                    return 0
                }
                return self.emit(StructNew {
                    type_name: type_name,
                    field_names: field_names,
                    field_values: values
                }, expr_type, span)
            case Block { block }:
                return self.lower_block_value(block, expr_type)
            case If { condition, then_block, has_else, else_block }:
                return self.lower_if_expression(expr_id, condition, then_block, has_else, else_block, expr_type, span)
            case ArrayLiteral { elements }:
                let mut values: [u32] = []
                let mut element_index: usize = 0
                while element_index < elements.length() && !self._failed {
                    let element_value: u32 = self.lower_expr(elements⁅element_index⁆)
                    values = mir_push_item(values, element_value)
                    element_index = element_index + 1
                }
                if self._failed {
                    return 0
                }
                return self.emit(ArrayLiteral { elements: values }, expr_type, span)
            case EnumVariant { type_name, variant }:
                return self.emit(EnumVariant { type_name: type_name, variant: variant }, expr_type, span)
            case VariantConstruct { type_name, variant, field_names, field_values }:
                let mut values: [u32] = []
                let mut value_index: usize = 0
                while value_index < field_values.length() && !self._failed {
                    let item_value: u32 = self.lower_expr(field_values⁅value_index⁆)
                    values = mir_push_item(values, item_value)
                    value_index = value_index + 1
                }
                if self._failed {
                    return 0
                }
                return self.emit(VariantConstruct {
                    type_name: type_name,
                    variant: variant,
                    field_names: field_names,
                    field_values: values
                }, expr_type, span)
            case Match { scrutinee, arms }:
                return self.lower_match_expression(expr_id, scrutinee, arms, expr_type, span)
            case Missing:
                self.fail("MIR 遇到缺失表达式")
                return 0
        }
    }

    micro lower_if_expression(mut self, expr_id: i32, condition: i32, then_block: i32, has_else: bool, else_block: i32, expr_type: utf8, span: ValkyrieSpan) -> u32 {
        let condition_value: u32 = self.lower_expr(condition)
        if self._failed {
            return 0
        }
        let temp_name: utf8 = "$if_result_" ++ "{expr_id}"
        let then_id: u32 = self.alloc_block()
        let else_id: u32 = self.alloc_block()
        let join_id: u32 = self.alloc_block()
        self.close_block(CondBranch { condition: condition_value, then_target: then_id, else_target: else_id }, span)

        self.open_block(then_id, "if_then")
        let then_value: u32 = self.lower_block_value(then_block, expr_type)
        if !self._failed && !self._terminated {
            let stored: u32 = self.emit(StoreLocal { name: temp_name, value: then_value, ty: expr_type }, expr_type, span)
            self.close_block(Jump { target: join_id }, span)
        }

        self.open_block(else_id, "if_else")
        let mut else_value: u32 = 0
        if has_else && else_block >= 0 {
            else_value = self.lower_block_value(else_block, expr_type)
        }
        else {
            else_value = self.emit(ConstNull, expr_type, span)
        }
        if !self._failed && !self._terminated {
            let stored: u32 = self.emit(StoreLocal { name: temp_name, value: else_value, ty: expr_type }, expr_type, span)
            self.close_block(Jump { target: join_id }, span)
        }

        self.open_block(join_id, "if_join")
        return self.emit(LoadLocal { name: temp_name, ty: expr_type }, expr_type, span)
    }

    # match 表达式：顺序测试每个分支，命中后把分支结果写入临时局部并跳到汇合块。
    micro lower_match_expression(mut self, expr_id: i32, scrutinee: i32, arms: [i32], expr_type: utf8, span: ValkyrieSpan) -> u32 {
        let scrutinee_value: u32 = self.lower_expr(scrutinee)
        if self._failed {
            return 0
        }
        let temp_name: utf8 = "$match_result_" ++ "{expr_id}"
        let join_id: u32 = self.alloc_block()
        let mut index: usize = 0
        while index < arms.length() && !self._failed {
            let arm_id: i32 = arms⁅index⁆
            if arm_id < 0 || arm_id as usize >= self._hir.match_arms.length() {
                self.fail("MIR 遇到未知 match 分支")
                return 0
            }
            let arm: HirMatchArm = self._hir.match_arms⁅arm_id as usize⁆
            let body_id: u32 = self.alloc_block()
            let next_id: u32 = self.alloc_block()
            let mut pattern_index: i32 = arm.pattern
            if pattern_index < 0 || pattern_index as usize >= self._hir.match_patterns.length() {
                pattern_index = -1
            }
            if pattern_index < 0 {
                self.close_block(Jump { target: body_id }, span)
            }
            else {
                let pattern: HirMatchPattern = self._hir.match_patterns⁅pattern_index as usize⁆
                if pattern.kind == "literal" {
                    let literal_value: u32 = self.lower_literal_pattern(pattern.text, self.hir_expr_type(scrutinee), span)
                    if self._failed {
                        return 0
                    }
                    let test: u32 = self.emit(Binary { op: "==", left: scrutinee_value, right: literal_value }, "bool", span)
                    self.close_block(CondBranch { condition: test, then_target: body_id, else_target: next_id }, span)
                }
                else {
                    let test: u32 = self.emit(VariantTest {
                        value: scrutinee_value,
                        type_name: pattern.type_name,
                        variant: pattern.text
                    }, "bool", span)
                    self.close_block(CondBranch { condition: test, then_target: body_id, else_target: next_id }, span)
                }
            }

            self.open_block(body_id, "match_arm")
            if pattern_index >= 0 {
                let pattern: HirMatchPattern = self._hir.match_patterns⁅pattern_index as usize⁆
                if pattern.kind != "literal" {
                    self.bind_match_pattern_fields(scrutinee_value, pattern, span)
                }
            }
            if self._failed {
                return 0
            }
            if arm.guard >= 0 {
                let guard_value: u32 = self.lower_expr(arm.guard)
                if self._failed {
                    return 0
                }
                let eval_id: u32 = self.alloc_block()
                self.close_block(CondBranch { condition: guard_value, then_target: eval_id, else_target: next_id }, span)
                self.open_block(eval_id, "match_guard")
            }
            let body_value: u32 = self.lower_expr(arm.body)
            if self._failed {
                return 0
            }
            if !self._terminated {
                let stored: u32 = self.emit(StoreLocal { name: temp_name, value: body_value, ty: expr_type }, expr_type, span)
                self.close_block(Jump { target: join_id }, span)
            }
            self.open_block(next_id, "match_next")
            index = index + 1
        }
        if self._failed {
            return 0
        }
        if !self._terminated {
            self.close_block(Unreachable, span)
        }
        self.open_block(join_id, "match_join")
        return self.emit(LoadLocal { name: temp_name, ty: expr_type }, expr_type, span)
    }

    micro bind_match_pattern_fields(mut self, scrutinee_value: u32, pattern: HirMatchPattern, span: ValkyrieSpan) -> unit {
        let mut index: usize = 0
        while index < pattern.bindings.length() && !self._failed {
            let field_name: utf8 = if index < pattern.binding_fields.length() {
                pattern.binding_fields⁅index⁆
            }
            else {
                pattern.bindings⁅index⁆
            }
            let field_ty: utf8 = if index < pattern.binding_types.length() {
                pattern.binding_types⁅index⁆
            }
            else {
                "unit"
            }
            let field_value: u32 = self.emit(VariantField {
                value: scrutinee_value,
                type_name: pattern.type_name,
                variant: pattern.text,
                field: field_name
            }, field_ty, span)
            let stored: u32 = self.emit(StoreLocal {
                name: pattern.bindings⁅index⁆,
                value: field_value,
                ty: field_ty
            }, field_ty, span)
            index = index + 1
        }
    }

    micro lower_literal_pattern(mut self, text: utf8, ty: utf8, span: ValkyrieSpan) -> u32 {
        if text.length() == 0 {
            return self.emit(ConstNull, ty, span)
        }
        let first: utf8 = text.slice(0, 1)
        if first == "\"" || first == "'" {
            return self.emit(ConstString { value: text }, ty, span)
        }
        let dot_index: i32 = valkyrie_last_separator_index(text)
        if dot_index >= 0 || text.ends_with("f32") || text.ends_with("f64") {
            return self.emit(ConstFloat { value: text }, ty, span)
        }
        return self.emit(ConstInt { value: text }, ty, span)
    }
}

micro mir_compound_operator(op: utf8) -> utf8 {
    if op == "+=" {
        return "+"
    }
    if op == "-=" {
        return "-"
    }
    if op == "*=" {
        return "*"
    }
    if op == "/=" {
        return "/"
    }
    if op == "%=" {
        return "%"
    }
    return ""
}

micro mir_drop_last_u32(items: [u32]) -> [u32] {
    if items.length() == 0 {
        return []
    }
    let mut result: ArrayList<u32> = ArrayList::new(items.length())
    let mut index: usize = 0
    while index + 1 < items.length() {
        result.push(items⁅index⁆)
        index = index + 1
    }
    return result.to_array()
}

# HIR 模块 → 私有 MIR 模块。返回结果同时给出首个 lowering 错误文本。
structure MirLowerOutcome {
    module: MirModule
    ok: bool
    error: utf8
    error_span: ValkyrieSpan
}

micro mir_lower_hir_module(hir: HirModule) -> MirLowerOutcome {
    let mut lowerer: MirLowerer = MirLowerer::new(hir)
    let module: MirModule = lowerer.lower_module()
    if lowerer.failed() {
        let span: ValkyrieSpan = if hir.functions.length() > 0 { hir.functions⁅0⁆.span } else { ValkyrieSpan { start: 0, stop: 0 } }
        return MirLowerOutcome {
            module: module,
            ok: false,
            error: lowerer.error_message(),
            error_span: span
        }
    }
    # 对每个函数执行结构验证与目标块验证
    let mut function_index: usize = 0
    while function_index < module.functions.length() {
        let f: MirFunction = module.functions⁅function_index⁆
        let value_error: utf8 = mir_verify_function(f)
        if value_error.length() > 0 {
            return MirLowerOutcome {
                module: module,
                ok: false,
                error: value_error,
                error_span: ValkyrieSpan { start: 0, stop: 0 }
            }
        }
        let target_error: utf8 = mir_verify_targets(f)
        if target_error.length() > 0 {
            return MirLowerOutcome {
                module: module,
                ok: false,
                error: target_error,
                error_span: ValkyrieSpan { start: 0, stop: 0 }
            }
        }
        function_index = function_index + 1
    }
    return MirLowerOutcome {
        module: module,
        ok: true,
        error: "",
        error_span: ValkyrieSpan { start: 0, stop: 0 }
    }
}
