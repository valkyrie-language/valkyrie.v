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

enums MirTypeDeclKind {
    Structure
    Unite
    Enum
    Flags
}

structure MirTypeDecl {
    name: utf8
    namespace_name: utf8
    kind: MirTypeDeclKind
    fields: [MirField]
    variants: [utf8]
    variant_decls: [MirVariantDecl]
    member_values: [utf8]
}

structure MirVariantDecl {
    name: utf8
    fields: [utf8]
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
    ConstChar { value: utf8 }
    [constructor]
    ConstBool { value: bool }
    ConstUnit
    ConstNull
    [constructor]
    Unary { op: ValkyrieUnaryOperator, operand: u32 }
    [constructor]
    Binary { op: ValkyrieBinaryOperator, left: u32, right: u32 }
    [constructor]
    Call { symbol: utf8, arguments: [u32], return_type: utf8 }
    [constructor]
    FieldGet { object: u32, field: utf8 }
    [constructor]
    FieldSet { object: u32, field: utf8, value: u32 }
    [constructor]
    ArrayGet { object: u32, index: u32, cardinal: bool }
    [constructor]
    ArraySet { object: u32, index: u32, value: u32, cardinal: bool }
    [constructor]
    StructNew { type_name: utf8, field_names: [utf8], field_values: [u32] }
    [constructor]
    ArrayLiteral { elements: [u32] }
    [constructor]
    TupleLiteral { elements: [u32] }
    [constructor]
    Closure { function_name: utf8 }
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
    return "v{id}"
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

# `[c("dll", "symbol")]` 声明的外部原生函数：无函数体，调用由目标后端解析为导入槽。
structure MirExternalImport {
    dll: utf8
    function: utf8
}

micro mir_function_external_import(function: MirFunction) -> Result<MirExternalImport, bool> {
    let mut index: usize = 0
    while index < function.attributes.length() {
        let attribute: ValkyrieAttribute = function.attributes⁅index⁆
        if attribute.name == "c" {
            if attribute.arguments.length() < 2 {
                return Fail(false)
            }
            return Fine(MirExternalImport {
                dll: attribute.arguments⁅0⁆,
                function: attribute.arguments⁅1⁆
            })
        }
        index = index + 1
    }
    return Fail(false)
}

micro mir_function_is_external(function: MirFunction) -> bool {
    match mir_function_external_import(function) {
        case Fine(import):
            return true
        case Fail(found):
            return found
    }
}

structure MirVerifyFailure {
    code: utf8
    arguments: [DiagnosticArgument]
}

micro mir_verify_failure(code: utf8, arguments: [DiagnosticArgument]) -> MirVerifyFailure {
    return MirVerifyFailure { code: code, arguments: arguments }
}

micro mir_verify_ok() -> MirVerifyFailure {
    return MirVerifyFailure { code: "", arguments: [] }
}

micro mir_verify_function_failure(code: utf8, symbol: utf8) -> MirVerifyFailure {
    return MirVerifyFailure {
        code: code,
        arguments: [DiagnosticArgument { name: "function", value: symbol }]
    }
}

# 验证单函数 MIR 的结构闭合：入口存在、分支目标存在、值引用在范围内。
# code 为空表示通过；否则为首个失败的结构化诊断。
micro mir_verify_function(function: MirFunction) -> MirVerifyFailure {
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
                return mir_verify_failure("VAL_MIR_RESULT_OUT_OF_RANGE", [
                    DiagnosticArgument { name: "result", value: "{instruction.result}" }
                ])
            }
            match instruction.kind {
                case Unary { op, operand }:
                    if !mir_has_value_ref(operand, function.value_count) {
                        return mir_verify_function_failure("VAL_MIR_UNARY_OPERAND_OUT_OF_RANGE", function.symbol)
                    }
                case Binary { op, left, right }:
                    if !mir_has_value_ref(left, function.value_count) || !mir_has_value_ref(right, function.value_count) {
                        return mir_verify_function_failure("VAL_MIR_BINARY_OPERAND_OUT_OF_RANGE", function.symbol)
                    }
                case Call { symbol, arguments, return_type }:
                    if symbol.length() == 0 {
                        return mir_verify_function_failure("VAL_MIR_CALL_MISSING_SYMBOL", function.symbol)
                    }
                    let mut arg_index: usize = 0
                    while arg_index < arguments.length() {
                        if !mir_has_value_ref(arguments⁅arg_index⁆, function.value_count) {
                            return mir_verify_function_failure("VAL_MIR_CALL_ARGUMENT_OUT_OF_RANGE", function.symbol)
                        }
                        arg_index = arg_index + 1
                    }
                case FieldGet { object, field }:
                    if !mir_has_value_ref(object, function.value_count) {
                        return mir_verify_function_failure("VAL_MIR_FIELD_GET_OUT_OF_RANGE", function.symbol)
                    }
                case FieldSet { object, field, value }:
                    if !mir_has_value_ref(object, function.value_count) || !mir_has_value_ref(value, function.value_count) {
                        return mir_verify_function_failure("VAL_MIR_FIELD_SET_OUT_OF_RANGE", function.symbol)
                    }
                case ArrayGet { object, index, cardinal }:
                    if !mir_has_value_ref(object, function.value_count) || !mir_has_value_ref(index, function.value_count) {
                        return mir_verify_function_failure("VAL_MIR_INDEX_GET_OUT_OF_RANGE", function.symbol)
                    }
                case ArraySet { object, index, value, cardinal }:
                    if !mir_has_value_ref(object, function.value_count) || !mir_has_value_ref(index, function.value_count) || !mir_has_value_ref(value, function.value_count) {
                        return mir_verify_function_failure("VAL_MIR_INDEX_SET_OUT_OF_RANGE", function.symbol)
                    }
                case StructNew { type_name, field_names, field_values }:
                    let mut field_index: usize = 0
                    while field_index < field_values.length() {
                        if !mir_has_value_ref(field_values⁅field_index⁆, function.value_count) {
                            return mir_verify_function_failure("VAL_MIR_STRUCT_NEW_OUT_OF_RANGE", function.symbol)
                        }
                        field_index = field_index + 1
                    }
                case ArrayLiteral { elements }:
                    let mut array_index: usize = 0
                    while array_index < elements.length() {
                        if !mir_has_value_ref(elements⁅array_index⁆, function.value_count) {
                            return mir_verify_function_failure("VAL_MIR_ARRAY_LITERAL_OUT_OF_RANGE", function.symbol)
                        }
                        array_index = array_index + 1
                    }
                case TupleLiteral { elements }:
                    let mut tuple_index: usize = 0
                    while tuple_index < elements.length() {
                        if !mir_has_value_ref(elements⁅tuple_index⁆, function.value_count) {
                            return mir_verify_function_failure("VAL_MIR_TUPLE_LITERAL_OUT_OF_RANGE", function.symbol)
                        }
                        tuple_index = tuple_index + 1
                    }
                case VariantConstruct { type_name, variant, field_names, field_values }:
                    let mut variant_field_index: usize = 0
                    while variant_field_index < field_values.length() {
                        if !mir_has_value_ref(field_values⁅variant_field_index⁆, function.value_count) {
                            return mir_verify_function_failure("VAL_MIR_VARIANT_CONSTRUCT_OUT_OF_RANGE", function.symbol)
                        }
                        variant_field_index = variant_field_index + 1
                    }
                case VariantTest { value, type_name, variant }:
                    if !mir_has_value_ref(value, function.value_count) {
                        return mir_verify_function_failure("VAL_MIR_VARIANT_TEST_OUT_OF_RANGE", function.symbol)
                    }
                case VariantField { value, type_name, variant, field }:
                    if !mir_has_value_ref(value, function.value_count) {
                        return mir_verify_function_failure("VAL_MIR_VARIANT_FIELD_OUT_OF_RANGE", function.symbol)
                    }
                case Cast { value, ty }:
                    if !mir_has_value_ref(value, function.value_count) {
                        return mir_verify_function_failure("VAL_MIR_CAST_OUT_OF_RANGE", function.symbol)
                    }
                case StoreLocal { name, value, ty }:
                    if !mir_has_value_ref(value, function.value_count) {
                        return mir_verify_function_failure("VAL_MIR_STORE_LOCAL_OUT_OF_RANGE", function.symbol)
                    }
                else:
                    ()
            }
            instruction_index = instruction_index + 1
        }
        match block.terminator {
            case Return { value }:
                if !mir_has_value_ref(value, function.value_count) {
                    return mir_verify_function_failure("VAL_MIR_RETURN_OUT_OF_RANGE", function.symbol)
                }
            case Jump { target }:
                ()
            case CondBranch { condition, then_target, else_target }:
                if !mir_has_value_ref(condition, function.value_count) {
                    return mir_verify_function_failure("VAL_MIR_CONDITION_OUT_OF_RANGE", function.symbol)
                }
            else:
                ()
        }
        block_index = block_index + 1
    }
    if !entry_found {
        return mir_verify_function_failure("VAL_MIR_MISSING_ENTRY_BLOCK", function.symbol)
    }
    return mir_verify_ok()
}

# 验证分支目标确实落在当前函数块集合中。
micro mir_verify_targets(function: MirFunction) -> MirVerifyFailure {
    let mut block_index: usize = 0
    while block_index < function.blocks.length() {
        let block: MirBlock = function.blocks⁅block_index⁆
        match block.terminator {
            case Jump { target }:
                if !mir_function_has_block(function, target) {
                    return mir_verify_function_failure("VAL_MIR_JUMP_TARGET_MISSING", function.symbol)
                }
            case CondBranch { condition, then_target, else_target }:
                if !mir_function_has_block(function, then_target) || !mir_function_has_block(function, else_target) {
                    return mir_verify_function_failure("VAL_MIR_COND_BRANCH_TARGET_MISSING", function.symbol)
                }
            else:
                ()
        }
        block_index = block_index + 1
    }
    return mir_verify_ok()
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
            _blocks: [],
            _instructions: [],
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
                kind: Structure,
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
                let mut field_index: usize = 0
                while field_index < variant.fields.length() {
                    field_names = mir_push_item(field_names, variant.fields⁅field_index⁆.name)
                    field_index = field_index + 1
                }
                variant_decls = mir_push_item(variant_decls, MirVariantDecl {
                    name: variant.name,
                    fields: field_names
                })
                variant_index = variant_index + 1
            }
            module.types = mir_push_item(module.types, MirTypeDecl {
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
            module.types = mir_push_item(module.types, MirTypeDecl {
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
            let mut member_values: [utf8] = []
            let mut member_index: usize = 0
            while member_index < item.members.length() {
                let member: HirFlagMember = item.members⁅member_index⁆
                member_names = mir_push_item(member_names, member.name)
                member_values = mir_push_item(member_values, member.value)
                member_index = member_index + 1
            }
            module.types = mir_push_item(module.types, MirTypeDecl {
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
            else if valkyrie_type_is_unit(function.return_type) || function.return_type == "" {
                self.close_block(ReturnVoid, span)
            }
            else {
                self.fail_code("VAL_MIR_MISSING_RETURN", [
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
            self.fail_code("VAL_MIR_UNKNOWN_BLOCK", [])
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
            self.fail_code("VAL_MIR_UNKNOWN_STATEMENT", [])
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
                            self.fail_code("VAL_MIR_COMPOUND_FIELD_ASSIGN", [
                                DiagnosticArgument { name: "operator", value: valkyrie_assign_operator_text(op) }
                            ])
                            return
                        }
                        let stored: u32 = self.emit(FieldSet {
                            object: object_value,
                            field: field,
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
                            self.fail_code("VAL_MIR_COMPOUND_INDEX_ASSIGN", [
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
                        self.fail_code("VAL_MIR_INVALID_ASSIGN_TARGET", [])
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
                    self.fail_code("VAL_MIR_BREAK_OUTSIDE_LOOP", [])
                    return
                }
                let exit_id: u32 = self._loop_exits⁅self._loop_exits.length() - 1⁆
                self.close_block(Jump { target: exit_id }, stmt.span)
            case Continue:
                if self._loop_headers.length() == 0 {
                    self.fail_code("VAL_MIR_CONTINUE_OUTSIDE_LOOP", [])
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
