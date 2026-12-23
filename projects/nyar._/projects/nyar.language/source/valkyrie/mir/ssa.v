namespace nyar.language.valkyrie.mir;

using nyar.language.valkyrie.mir;

using std.data.text.valkyrie;
using std.collection::{ArrayList};
using std.types::{Result, Fine, Fail};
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
    # 结构体对象内引用字段的字节偏移：供托管堆精确追踪对象边。
    reference_offsets: [u32]
    # 枚举/联合载体自身的引用偏移：offset 8 指向变体载荷对象。
    carrier_reference_offsets: [u32]
}

structure MirVariantDecl {
    name: utf8
    fields: [utf8]
    # 变体字段类型与引用字段字节偏移。
    field_types: [utf8]
    reference_offsets: [u32]
}

# 类型文本是否代表托管堆对象引用：标量与函数值不追踪，其余按引用处理。
micro mir_type_is_reference(ty: utf8) -> bool {
    let text: utf8 = ty.trim()
    if text.length() == 0 {
        return false
    }
    if text == "unit" || text == "void" || text == "bool" || text == "char" {
        return false
    }
    if text == "f32" || text == "f64" || text == "int" || text == "uint" || text == "float" {
        return false
    }
    if text == "i8" || text == "i16" || text == "i32" || text == "i64" || text == "isize" {
        return false
    }
    if text == "u8" || text == "u16" || text == "u32" || text == "u64" || text == "usize" {
        return false
    }
    if text.starts_with("micro(") || text.starts_with("fn(") {
        return false
    }
    return true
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
    Call { declaration: i32, arguments: [u32], provider: ProviderOperation }
    [constructor]
    FieldGet { object: u32, field: utf8 }
    [constructor]
    FieldSet { object: u32, field: utf8, value: u32 }
    [constructor]
    PointerLoad { pointer: u32 }
    [constructor]
    PointerStore { pointer: u32, value: u32 }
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
    # 本函数的声明身份下标，与 MIR `Call.declaration` 同一 `_symbols` 空间；
    # native 发射层据此把已绑定调用解析回目标函数，取代按 `symbol` 文本匹配。
    declaration: i32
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
                return mir_verify_failure("valkyrie.mir.result_out_of_range", [
                    DiagnosticArgument { name: "result", value: "{instruction.result}" }
                ])
            }
            match instruction.kind {
                case Unary { op, operand }:
                    if !mir_has_value_ref(operand, function.value_count) {
                        return mir_verify_function_failure("valkyrie.mir.unary_operand_out_of_range", function.symbol)
                    }
                case Binary { op, left, right }:
                    if !mir_has_value_ref(left, function.value_count) || !mir_has_value_ref(right, function.value_count) {
                        return mir_verify_function_failure("valkyrie.mir.binary_operand_out_of_range", function.symbol)
                    }
                case Call { declaration, arguments, provider }:
                    match provider {
                        case NoProvider:
                            if declaration < 0 {
                                return mir_verify_function_failure("valkyrie.mir.call_missing_target", function.symbol)
                            }
                        else:
                            ()
                    }
                    let mut arg_index: usize = 0
                    while arg_index < arguments.length() {
                        if !mir_has_value_ref(arguments⁅arg_index⁆, function.value_count) {
                            return mir_verify_function_failure("valkyrie.mir.call_argument_out_of_range", function.symbol)
                        }
                        arg_index = arg_index + 1
                    }
                case FieldGet { object, field }:
                    if !mir_has_value_ref(object, function.value_count) {
                        return mir_verify_function_failure("valkyrie.mir.field_get_out_of_range", function.symbol)
                    }
                case FieldSet { object, field, value }:
                    if !mir_has_value_ref(object, function.value_count) || !mir_has_value_ref(value, function.value_count) {
                        return mir_verify_function_failure("valkyrie.mir.field_set_out_of_range", function.symbol)
                    }
                case PointerLoad { pointer }:
                    if !mir_has_value_ref(pointer, function.value_count) {
                        return mir_verify_function_failure("valkyrie.mir.pointer_ref_out_of_range", function.symbol)
                    }
                case PointerStore { pointer, value }:
                    if !mir_has_value_ref(pointer, function.value_count) || !mir_has_value_ref(value, function.value_count) {
                        return mir_verify_function_failure("valkyrie.mir.pointer_ref_out_of_range", function.symbol)
                    }
                case ArrayGet { object, index, cardinal }:
                    if !mir_has_value_ref(object, function.value_count) || !mir_has_value_ref(index, function.value_count) {
                        return mir_verify_function_failure("valkyrie.mir.index_get_out_of_range", function.symbol)
                    }
                case ArraySet { object, index, value, cardinal }:
                    if !mir_has_value_ref(object, function.value_count) || !mir_has_value_ref(index, function.value_count) || !mir_has_value_ref(value, function.value_count) {
                        return mir_verify_function_failure("valkyrie.mir.index_set_out_of_range", function.symbol)
                    }
                case StructNew { type_name, field_names, field_values }:
                    let mut field_index: usize = 0
                    while field_index < field_values.length() {
                        if !mir_has_value_ref(field_values⁅field_index⁆, function.value_count) {
                            return mir_verify_function_failure("valkyrie.mir.struct_new_out_of_range", function.symbol)
                        }
                        field_index = field_index + 1
                    }
                case ArrayLiteral { elements }:
                    let mut array_index: usize = 0
                    while array_index < elements.length() {
                        if !mir_has_value_ref(elements⁅array_index⁆, function.value_count) {
                            return mir_verify_function_failure("valkyrie.mir.array_literal_out_of_range", function.symbol)
                        }
                        array_index = array_index + 1
                    }
                case TupleLiteral { elements }:
                    let mut tuple_index: usize = 0
                    while tuple_index < elements.length() {
                        if !mir_has_value_ref(elements⁅tuple_index⁆, function.value_count) {
                            return mir_verify_function_failure("valkyrie.mir.tuple_literal_out_of_range", function.symbol)
                        }
                        tuple_index = tuple_index + 1
                    }
                case VariantConstruct { type_name, variant, field_names, field_values }:
                    let mut variant_field_index: usize = 0
                    while variant_field_index < field_values.length() {
                        if !mir_has_value_ref(field_values⁅variant_field_index⁆, function.value_count) {
                            return mir_verify_function_failure("valkyrie.mir.variant_construct_out_of_range", function.symbol)
                        }
                        variant_field_index = variant_field_index + 1
                    }
                case VariantTest { value, type_name, variant }:
                    if !mir_has_value_ref(value, function.value_count) {
                        return mir_verify_function_failure("valkyrie.mir.variant_test_out_of_range", function.symbol)
                    }
                case VariantField { value, type_name, variant, field }:
                    if !mir_has_value_ref(value, function.value_count) {
                        return mir_verify_function_failure("valkyrie.mir.variant_field_out_of_range", function.symbol)
                    }
                case Cast { value, ty }:
                    if !mir_has_value_ref(value, function.value_count) {
                        return mir_verify_function_failure("valkyrie.mir.cast_out_of_range", function.symbol)
                    }
                case StoreLocal { name, value, ty }:
                    if !mir_has_value_ref(value, function.value_count) {
                        return mir_verify_function_failure("valkyrie.mir.store_local_out_of_range", function.symbol)
                    }
                else:
                    ()
            }
            instruction_index = instruction_index + 1
        }
        match block.terminator {
            case Return { value }:
                if !mir_has_value_ref(value, function.value_count) {
                    return mir_verify_function_failure("valkyrie.mir.return_out_of_range", function.symbol)
                }
            case Jump { target }:
                ()
            case CondBranch { condition, then_target, else_target }:
                if !mir_has_value_ref(condition, function.value_count) {
                    return mir_verify_function_failure("valkyrie.mir.condition_out_of_range", function.symbol)
                }
            else:
                ()
        }
        block_index = block_index + 1
    }
    if !entry_found {
        return mir_verify_function_failure("valkyrie.mir.missing_entry_block", function.symbol)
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
                    return mir_verify_function_failure("valkyrie.mir.jump_target_missing", function.symbol)
                }
            case CondBranch { condition, then_target, else_target }:
                if !mir_function_has_block(function, then_target) || !mir_function_has_block(function, else_target) {
                    return mir_verify_function_failure("valkyrie.mir.cond_branch_target_missing", function.symbol)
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

