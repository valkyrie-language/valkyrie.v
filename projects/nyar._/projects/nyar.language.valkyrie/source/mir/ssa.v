namespace nyar.language.valkyrie.mir;
using nyar.analysis.integer.{ExactInteger, IntegerMagnitude, integer_magnitude_valid};
using nyar.analysis.integer.{integer_value_fits};
using nyar.analysis.floating.{BinaryConstant, binary_constant_valid};
using nyar.analysis.model.{AnalysisModelId};
using nyar.language.valkyrie.mir;

using std.data.text.valkyrie;
using std.collection::{ArrayList, HashMap};
using std.types::{Result, Fine, Fail, Option, Some, None};
using nyar.language.valkyrie.hir;
using nyar.language.valkyrie.type_table;

# Valkyrie 私有 MIR：验证后的 CFG、值、调用与返回事实。

structure MirField {
    name: utf8
    ty: TypeId
    is_mutable: bool
}

enums MirTypeDeclKind {
    Structure
    Class
    Unite
    Enum
    Flags
}

structure MirTypeDecl {
    declaration: TypeDeclId
    name: utf8
    namespace_name: utf8
    kind: MirTypeDeclKind
    fields: [MirField]
    variants: [utf8]
    variant_decls: [MirVariantDecl]
    member_values: [IntegerMagnitude]
}

structure MirVariantDecl {
    name: utf8
    fields: [utf8]
    field_types: [TypeId]
}

structure MirCapture {
    source: LocalId
    local: LocalId
    field: CaptureFieldId
    ty: TypeId
    shared: bool
}

structure MirParam {
    local: LocalId
    ty: TypeId
    is_mutable: bool
    is_self: bool
}

structure MirBlockId {
    index: u32
}

unite MirTerminator {
    [constructor]
    Raise { value: u32 }
    ReturnVoid
    [constructor]
    Return { value: u32 }
    [constructor]
    Jump { target: MirBlockId }
    [constructor]
    CondBranch { condition: u32, then_target: MirBlockId, else_target: MirBlockId }
    [constructor]
    LiteralBranch { value: u32, literal: HirPatternValue, then_target: MirBlockId, else_target: MirBlockId }
    Unreachable
}

unite MirInstructionKind {
    [constructor]
    ConstInt { value: ExactInteger }
    [constructor]
    ConstFloat { value: BinaryConstant }
    [constructor]
    ConstString { value: utf8 }
    [constructor]
    ConstChar { value: char }
    [constructor]
    ConstBool { value: bool }
    ConstUnit
    ConstNull
    ConstNullDataPointer
    [constructor]
    InvokeDirect { declaration: DeclarationId, arguments: [u32] }
    [constructor]
    MessageReference { key: utf8, arguments: [u32] }
    [constructor]
    InvokeValue { callee: u32, arguments: [u32] }
    [constructor]
    FieldGet { object: u32, field: TypeFieldId }
    [constructor]
    TupleField { object: u32, index: u32 }
    [constructor]
    FieldSet { object: u32, field: TypeFieldId, value: u32 }
    # A pure value update. Only a subsequent store changes a location.
    [constructor]
    FieldReplace { object: u32, field: TypeFieldId, value: u32 }
    [constructor]
    PointerLoad { pointer: u32 }
    [constructor]
    PointerStore { pointer: u32, value: u32 }
    [constructor]
    StructNew { declaration: TypeDeclId, field_ids: [TypeFieldId], field_values: [u32] }
    [constructor]
    ArrayLiteral { elements: [u32] }
    [constructor]
    TupleLiteral { elements: [u32] }
    [constructor]
    Closure { declaration: DeclarationId, captures: [MirCapture] }
    [constructor]
    LoadCapture { field: CaptureFieldId }
    [constructor]
    StoreCapture { field: CaptureFieldId, value: u32 }
    [constructor]
    EnumVariant { variant: TypeVariantId }
    [constructor]
    LoadFlag { member: FlagMemberId }
    [constructor]
    VariantConstruct { variant: TypeVariantId, field_ids: [VariantFieldId], field_values: [u32] }
    [constructor]
    VariantTest { value: u32, variant: TypeVariantId }
    [constructor]
    VariantField { value: u32, field: VariantFieldId }
    [constructor]
    Cast { value: u32, ty: TypeId }
    [constructor]
    LoadLocal { local: LocalId, ty: TypeId }
    [constructor]
    StoreLocal { local: LocalId, value: u32, ty: TypeId }
    Nop
}

structure MirInstruction {
    result: u32
    ty: TypeId
    kind: MirInstructionKind
    span: ValkyrieSpan
}

structure MirBlock {
    id: MirBlockId
    label: utf8
    instructions: [MirInstruction]
    terminator: MirTerminator
    span: ValkyrieSpan
}

structure MirFunction {
    implementation: CallableSource
    # 本函数的声明身份下标，与 MIR `Call.declaration` 同一 `_symbols` 空间；
    # native 发射层据此把已绑定调用解析回目标函数，取代按 `symbol` 文本匹配。
    declaration: DeclarationId
    symbol: utf8
    name: utf8
    package_name: utf8
    namespace_name: utf8
    params: [MirParam]
    captures: [MirCapture]
    local_count: usize
    writable_locals: [LocalId]
    return_type: TypeId
    entry_block: Option<MirBlockId>
    blocks: [MirBlock]
    value_count: u32
    is_exported: bool
    export_case: utf8
}

structure MirModule {
    package_name: utf8
    name: utf8
    namespace_name: utf8
    imports: [utf8]
    functions: [MirFunction]
    types: [MirTypeDecl]
    # 与 types 槽位对齐的显式存在性。
    type_present: [bool]
    type_table: TypeTable
}

structure MirGlobalTypeSlots {
    types: [MirTypeDecl]
    type_present: [bool]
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

micro mir_empty_module(package_name: utf8, name: utf8) -> MirModule {
    return MirModule {
        package_name: package_name,
        name: name,
        namespace_name: "",
        imports: [],
        functions: [],
        types: [],
        type_present: [],
        type_table: type_table_new()
    }
}

micro mir_has_value_ref(value: u32, value_count: u32) -> bool {
    return value < value_count
}

private micro mir_refs_in_range(values: [u32], value_count: u32) -> bool {
    let mut index: usize = 0
    while index < values.length() {
        if !mir_has_value_ref(values⁅index⁆, value_count) {
            return false
        }
        index = index + 1
    }
    return true
}

structure MirVerifyFailure {
    code: utf8
    arguments: [DiagnosticArgument]
    span: ValkyrieSpan
}

micro mir_verify_failure(code: utf8, arguments: [DiagnosticArgument]) -> MirVerifyFailure {
    return MirVerifyFailure { code: code, arguments: arguments, span: ValkyrieSpan { start: 0, stop: 0 } }
}

micro mir_verify_ok() -> MirVerifyFailure {
    return mir_verify_failure("", [])
}

micro mir_verify_function_failure(code: utf8, symbol: utf8) -> MirVerifyFailure {
    return mir_verify_failure(code, [DiagnosticArgument { name: "function", value: symbol }])
}

micro mir_instruction_failure(code: utf8, symbol: utf8, instruction: MirInstruction) -> MirVerifyFailure {
    let mut failure: MirVerifyFailure = mir_verify_function_failure(code, symbol)
    failure.span = instruction.span
    return failure
}

micro mir_decl_kind_is_structure(kind: MirTypeDeclKind) -> bool {
    match kind {
        case Structure:
            return true
        case Class:
            return true
        case _:
            return false
    }
}

micro mir_type_slot_present(present: [bool], index: u32) -> bool {
    if index >= present.length() as u32 {
        return false
    }
    return present⁅index as usize⁆
}

micro mir_type_field_valid(types: [MirTypeDecl], present: [bool], field: TypeFieldId) -> bool {
    if field.declaration.value >= types.length() as u32 {
        return false
    }
    if !mir_type_slot_present(present, field.declaration.value) {
        return false
    }
    let declaration: MirTypeDecl = types⁅field.declaration.value as usize⁆
    if declaration.declaration.value != field.declaration.value || !mir_decl_kind_is_structure(declaration.kind) {
        return false
    }
    return field.index < declaration.fields.length() as u32
}

micro mir_variant_field_valid(types: [MirTypeDecl], present: [bool], field: VariantFieldId) -> bool {
    if field.declaration.value >= types.length() as u32 {
        return false
    }
    if !mir_type_slot_present(present, field.declaration.value) {
        return false
    }
    let declaration: MirTypeDecl = types⁅field.declaration.value as usize⁆
    if declaration.declaration.value != field.declaration.value || field.variant >= declaration.variant_decls.length() as u32 {
        return false
    }
    let variant: MirVariantDecl = declaration.variant_decls⁅field.variant as usize⁆
    return field.field < variant.fields.length() as u32 && variant.field_types.length() == variant.fields.length()
}

micro mir_type_variant_valid(types: [MirTypeDecl], present: [bool], declaration: TypeDeclId, variant: u32) -> bool {
    if declaration.value >= types.length() as u32 {
        return false
    }
    if !mir_type_slot_present(present, declaration.value) {
        return false
    }
    let ty: MirTypeDecl = types⁅declaration.value as usize⁆
    if ty.declaration.value != declaration.value {
        return false
    }
    match ty.kind {
        case Unite:
            return variant < ty.variant_decls.length() as u32
        case Enum:
            return variant < ty.variants.length() as u32
        case _:
            return false
    }
}

structure MirTypeFailure {
    code: utf8
    module_index: usize
    declaration: TypeDeclId
    member: Option<usize>
}

# 由语言声明表限定槽位，不按输入中的最大编号分配。
# 成员量值只在声明入表时验证一次，包括未读取的成员。
micro mir_collect_global_type_slots(modules: [MirModule], count: usize) -> Result<MirGlobalTypeSlots, MirTypeFailure> {
    let placeholder: MirTypeDecl = MirTypeDecl {
        declaration: TypeDeclId { value: 0 },
        name: "",
        namespace_name: "",
        kind: Structure,
        fields: [],
        variants: [],
        variant_decls: [],
        member_values: []
    }
    let mut slots: ArrayList<MirTypeDecl> = ArrayList::new(count)
    let mut present: ArrayList<bool> = ArrayList::new(count)
    while slots.length() < count {
        slots.push(placeholder)
        present.push(false)
    }
    let mut module_index: usize = 0
    while module_index < modules.length() {
        let module: MirModule = modules⁅module_index⁆
        let mut type_index: usize = 0
        while type_index < module.types.length() {
            let item: MirTypeDecl = module.types⁅type_index⁆
            let slot: usize = item.declaration.value as usize
            if slot >= count {
                return Fail(MirTypeFailure { code: "valkyrie.mir.invalid_type_declaration", module_index: module_index, declaration: item.declaration, member: None })
            }
            if present⁅slot⁆ {
                return Fail(MirTypeFailure { code: "valkyrie.mir.duplicate_type_declaration", module_index: module_index, declaration: item.declaration, member: None })
            }
            let expected: usize = match item.kind {
                case Flags: item.variants.length()
                else: 0
            }
            if item.member_values.length() != expected {
                return Fail(MirTypeFailure { code: "valkyrie.mir.flag_layout_invalid", module_index: module_index, declaration: item.declaration, member: None })
            }
            let mut member: usize = 0
            while member < expected {
                if !integer_magnitude_valid(item.member_values⁅member⁆) {
                    return Fail(MirTypeFailure { code: "valkyrie.mir.flag_value_invalid", module_index: module_index, declaration: item.declaration, member: Some(member) })
                }
                member = member + 1
            }
            slots⁅slot⁆ = item
            present⁅slot⁆ = true
            type_index = type_index + 1
        }
        module_index = module_index + 1
    }
    return Fine(MirGlobalTypeSlots {
        types: slots.to_array(),
        type_present: present.to_array()
    })
}

micro mir_nominal_owner(table: TypeTable, result: TypeId, declaration: TypeDeclId) -> bool {
    return type_table_is_closed(table, result) && type_table_kind_is_nominal(table, result)
        && table.records⁅result.value as usize⁆.declaration.value == declaration.value
}

private micro mir_value_types(function: MirFunction) -> Result<[Option<TypeId>], MirVerifyFailure> {
    let mut slots: ArrayList<Option<TypeId>> = ArrayList::new(function.value_count as usize)
    while slots.length() < function.value_count as usize { slots.push(None) }
    let mut value_types: [Option<TypeId>] = slots.to_array()
    let mut probe_block: usize = 0
    while probe_block < function.blocks.length() {
        let block: MirBlock = function.blocks⁅probe_block⁆
        let mut probe_inst: usize = 0
        while probe_inst < block.instructions.length() {
            let instruction: MirInstruction = block.instructions⁅probe_inst⁆
            if instruction.result >= function.value_count {
                return Fail(mir_verify_failure("valkyrie.mir.result_out_of_range", [
                    DiagnosticArgument { name: "result", value: "{instruction.result}" }
                ]))
            }
            if value_types⁅instruction.result as usize⁆.is_some() {
                return Fail(mir_verify_function_failure("valkyrie.mir.duplicate_value_definition", function.symbol))
            }
            value_types⁅instruction.result as usize⁆ = Some(instruction.ty)
            probe_inst = probe_inst + 1
        }
        probe_block = probe_block + 1
    }
    return Fine(value_types)
}

micro mir_verify_linked(function: MirFunction, table: TypeTable, callables: MirCallableIndex, slots: MirGlobalTypeSlots) -> MirVerifyFailure {
    let value_types: [Option<TypeId>] = match mir_value_types(function) {
        case Fine(bound): bound
        case Fail(error): return error
    }
    let failure: MirVerifyFailure = mir_verify_body(function, table, callables, value_types)
    if failure.code.length() > 0 { return failure }
    let targets: MirVerifyFailure = mir_verify_targets(function)
    if targets.code.length() > 0 { return targets }
    return mir_verify_members(function, table, slots.types, slots.type_present, value_types)
}

# 校验字段/变体引用绑定到对应声明、变体和字段位置，避免仅越界检查吞掉错误身份。
micro mir_verify_references(function: MirFunction, table: TypeTable, types: [MirTypeDecl], type_present: [bool]) -> MirVerifyFailure {
    let value_types: [Option<TypeId>] = match mir_value_types(function) {
        case Fine(bound): bound
        case Fail(error): return error
    }
    return mir_verify_members(function, table, types, type_present, value_types)
}

private micro mir_verify_members(function: MirFunction, table: TypeTable, types: [MirTypeDecl], type_present: [bool], value_types: [Option<TypeId>]) -> MirVerifyFailure {
    let mut block_index: usize = 0
    while block_index < function.blocks.length() {
        let block: MirBlock = function.blocks⁅block_index⁆
        let mut instruction_index: usize = 0
        while instruction_index < block.instructions.length() {
            let instruction: MirInstruction = block.instructions⁅instruction_index⁆
            match instruction.kind {
                case FieldGet { object, field }:
                    if !mir_type_field_valid(types, type_present, field) {
                        return mir_verify_function_failure("valkyrie.mir.field_owner_invalid", function.symbol)
                    }
                    if !mir_has_value_ref(object, function.value_count) || value_types⁅object as usize⁆.is_none() {
                        return mir_instruction_failure("valkyrie.mir.field_receiver_invalid", function.symbol, instruction)
                    }
                    let receiver: TypeId = value_types⁅object as usize⁆.unwrap()
                    if !mir_nominal_owner(table, receiver, field.declaration) {
                        return mir_instruction_failure("valkyrie.mir.field_owner_invalid", function.symbol, instruction)
                    }
                    let owner: MirTypeDecl = types⁅field.declaration.value as usize⁆
                    let declared: TypeId = owner.fields⁅field.index as usize⁆.ty
                    if !type_table_field_matches(table, receiver, declared, instruction.ty) {
                        return mir_instruction_failure("valkyrie.mir.field_type_mismatch", function.symbol, instruction)
                    }
                case FieldReplace { object, field, value }:
                    if !mir_type_field_valid(types, type_present, field) || !mir_value_has_type(value_types, object, instruction.ty)
                        || !mir_nominal_owner(table, instruction.ty, field.declaration) || type_table_is_class(table, instruction.ty) {
                        return mir_instruction_failure("valkyrie.mir.field_owner_invalid", function.symbol, instruction)
                    }
                    let declared: TypeId = types⁅field.declaration.value as usize⁆.fields⁅field.index as usize⁆.ty
                    if value as usize >= value_types.length() || value_types⁅value as usize⁆.is_none()
                        || !type_table_field_matches(table, instruction.ty, declared, value_types⁅value as usize⁆.unwrap()) {
                        return mir_instruction_failure("valkyrie.mir.field_type_mismatch", function.symbol, instruction)
                    }
                case FieldSet { object, field, value }:
                    if !mir_type_field_valid(types, type_present, field) {
                        return mir_verify_function_failure("valkyrie.mir.field_owner_invalid", function.symbol)
                    }
                    if !mir_has_value_ref(object, function.value_count) || value_types⁅object as usize⁆.is_none() {
                        return mir_instruction_failure("valkyrie.mir.field_receiver_invalid", function.symbol, instruction)
                    }
                    let receiver: TypeId = value_types⁅object as usize⁆.unwrap()
                    if !mir_nominal_owner(table, receiver, field.declaration) {
                        return mir_instruction_failure("valkyrie.mir.field_owner_invalid", function.symbol, instruction)
                    }
                    let owner: MirTypeDecl = types⁅field.declaration.value as usize⁆
                    if !type_table_is_class(table, receiver) || !mir_writable_receiver(function, block, instruction_index, object) {
                        return mir_instruction_failure("valkyrie.mir.field_write_permission", function.symbol, instruction)
                    }
                    let declared: TypeId = owner.fields⁅field.index as usize⁆.ty
                    if !type_table_field_matches(table, receiver, declared, instruction.ty) {
                        return mir_instruction_failure("valkyrie.mir.field_type_mismatch", function.symbol, instruction)
                    }
                    if !mir_has_value_ref(value, function.value_count) || value_types⁅value as usize⁆.is_none()
                        || value_types⁅value as usize⁆.unwrap().value != instruction.ty.value {
                        return mir_instruction_failure("valkyrie.mir.field_type_mismatch", function.symbol, instruction)
                    }
                case StructNew { declaration, field_ids, field_values }:
                    if declaration.value >= types.length() as u32 || !mir_nominal_owner(table, instruction.ty, declaration)
                        || field_ids.length() != field_values.length() {
                        return mir_verify_function_failure("valkyrie.mir.struct_owner_invalid", function.symbol)
                    }
                    if !mir_type_slot_present(type_present, declaration.value) {
                        return mir_verify_function_failure("valkyrie.mir.struct_owner_invalid", function.symbol)
                    }
                    if types⁅declaration.value as usize⁆.declaration.value != declaration.value || !mir_decl_kind_is_structure(types⁅declaration.value as usize⁆.kind) {
                        return mir_verify_function_failure("valkyrie.mir.struct_owner_invalid", function.symbol)
                    }
                    let expected: usize = types⁅declaration.value as usize⁆.fields.length()
                    if field_ids.length() != expected {
                        return mir_instruction_failure("valkyrie.mir.struct_fields_invalid", function.symbol, instruction)
                    }
                    let mut seen: ArrayList<bool> = ArrayList::new(expected)
                    while seen.length() < expected { seen.push(false) }
                    let mut field_index: usize = 0
                    while field_index < field_ids.length() {
                        let field: TypeFieldId = field_ids⁅field_index⁆
                        if field.declaration.value != declaration.value || !mir_type_field_valid(types, type_present, field) {
                            return mir_verify_function_failure("valkyrie.mir.struct_field_owner_invalid", function.symbol)
                        }
                        if seen⁅field.index as usize⁆ {
                            return mir_instruction_failure("valkyrie.mir.struct_fields_invalid", function.symbol, instruction)
                        }
                        seen⁅field.index as usize⁆ = true
                        let source: u32 = field_values⁅field_index⁆
                        let declared: TypeId = types⁅declaration.value as usize⁆.fields⁅field.index as usize⁆.ty
                        if !mir_has_value_ref(source, function.value_count) || value_types⁅source as usize⁆.is_none()
                            || !type_table_field_matches(table, instruction.ty, declared, value_types⁅source as usize⁆.unwrap()) {
                            return mir_instruction_failure("valkyrie.mir.field_type_mismatch", function.symbol, instruction)
                        }
                        field_index = field_index + 1
                    }
                case LoadFlag { member }:
                    let slot: u32 = member.declaration.value
                    if slot as usize >= types.length() || !mir_type_slot_present(type_present, slot)
                        || instruction.ty.value as usize >= table.records.length() || !type_table_kind_is_nominal(table, instruction.ty)
                        || table.records⁅instruction.ty.value as usize⁆.child_ids.length() != 0
                        || table.records⁅instruction.ty.value as usize⁆.declaration.value != slot {
                        return mir_instruction_failure("valkyrie.mir.flag_owner_invalid", function.symbol, instruction)
                    }
                    let owner: MirTypeDecl = types⁅slot as usize⁆
                    match owner.kind {
                        case Flags:
                            if owner.declaration.value != slot || member.index as usize >= owner.member_values.length() {
                                return mir_instruction_failure("valkyrie.mir.flag_member_invalid", function.symbol, instruction)
                            }
                        else: return mir_instruction_failure("valkyrie.mir.flag_owner_invalid", function.symbol, instruction)
                    }
                case EnumVariant { variant }:
                    if !mir_type_variant_valid(types, type_present, variant.declaration, variant.index)
                        || !mir_nominal_owner(table, instruction.ty, variant.declaration) {
                        return mir_instruction_failure("valkyrie.mir.variant_owner_invalid", function.symbol, instruction)
                    }
                    let owner: MirTypeDecl = types⁅variant.declaration.value as usize⁆
                    match owner.kind {
                        case Unite:
                            if owner.variant_decls⁅variant.index as usize⁆.fields.length() != 0 {
                                return mir_instruction_failure("valkyrie.mir.variant_field_owner_invalid", function.symbol, instruction)
                            }
                        else: ()
                    }
                case VariantTest { value, variant }:
                    if !mir_type_variant_valid(types, type_present, variant.declaration, variant.index) {
                        return mir_verify_function_failure("valkyrie.mir.variant_owner_invalid", function.symbol)
                    }
                case VariantConstruct { variant, field_ids, field_values }:
                    if !mir_type_variant_valid(types, type_present, variant.declaration, variant.index)
                        || !mir_nominal_owner(table, instruction.ty, variant.declaration) {
                        return mir_instruction_failure("valkyrie.mir.variant_owner_invalid", function.symbol, instruction)
                    }
                    let owner: MirTypeDecl = types⁅variant.declaration.value as usize⁆
                    match owner.kind {
                        case Unite: ()
                        else: return mir_instruction_failure("valkyrie.mir.variant_owner_invalid", function.symbol, instruction)
                    }
                    let member: MirVariantDecl = owner.variant_decls⁅variant.index as usize⁆
                    if field_ids.length() != field_values.length() || field_ids.length() != member.fields.length()
                        || member.field_types.length() != member.fields.length() {
                        return mir_instruction_failure("valkyrie.mir.variant_field_owner_invalid", function.symbol, instruction)
                    }
                    let mut seen: ArrayList<bool> = ArrayList::new(field_ids.length())
                    while seen.length() < field_ids.length() { seen.push(false) }
                    let mut field_index: usize = 0
                    while field_index < field_ids.length() {
                        let field: VariantFieldId = field_ids⁅field_index⁆
                        if field.declaration.value != variant.declaration.value || field.variant != variant.index
                            || !mir_variant_field_valid(types, type_present, field) || seen⁅field.field as usize⁆ {
                            return mir_instruction_failure("valkyrie.mir.variant_field_owner_invalid", function.symbol, instruction)
                        }
                        seen⁅field.field as usize⁆ = true
                        let source: u32 = field_values⁅field_index⁆
                        let declared: TypeId = member.field_types⁅field.field as usize⁆
                        if !mir_has_value_ref(source, function.value_count) || value_types⁅source as usize⁆.is_none()
                            || !type_table_field_matches(table, instruction.ty, declared, value_types⁅source as usize⁆.unwrap()) {
                            return mir_instruction_failure("valkyrie.mir.field_type_mismatch", function.symbol, instruction)
                        }
                        field_index = field_index + 1
                    }
                case VariantField { value, field }:
                    if !mir_variant_field_valid(types, type_present, field) {
                        return mir_verify_function_failure("valkyrie.mir.variant_field_owner_invalid", function.symbol)
                    }
                    if !mir_has_value_ref(value, function.value_count) || value_types⁅value as usize⁆.is_none() {
                        return mir_instruction_failure("valkyrie.mir.field_receiver_invalid", function.symbol, instruction)
                    }
                    let receiver: TypeId = value_types⁅value as usize⁆.unwrap()
                    if !mir_nominal_owner(table, receiver, field.declaration) {
                        return mir_instruction_failure("valkyrie.mir.variant_field_owner_invalid", function.symbol, instruction)
                    }
                    let owner: MirTypeDecl = types⁅field.declaration.value as usize⁆
                    let declared: TypeId = owner.variant_decls⁅field.variant as usize⁆.field_types⁅field.field as usize⁆
                    if !type_table_field_matches(table, receiver, declared, instruction.ty) {
                        return mir_instruction_failure("valkyrie.mir.field_type_mismatch", function.symbol, instruction)
                    }
                else:
                    ()
            }
            instruction_index = instruction_index + 1
        }
        block_index = block_index + 1
    }
    return mir_verify_ok()
}

# Evaluating an assignment target lowers its field path in the same block.
# Check the defining instructions, rather than trusting a flag on FieldSet.
micro mir_writable_receiver(function: MirFunction, block: MirBlock, before: usize, receiver: u32) -> bool {
    let mut value: u32 = receiver
    let mut i: usize = before
    while i > 0 {
        i = i - 1
        let definition: MirInstruction = block.instructions⁅i⁆
        if definition.result != value { continue }
        match definition.kind {
            case LoadLocal { local, ty }:
                if local.owner.index != function.declaration.index { return false }
                if local.index < function.params.length() { return function.params⁅local.index⁆.is_mutable }
                let mut j: usize = 0
                while j < function.writable_locals.length() {
                    if function.writable_locals⁅j⁆.index == local.index { return true }
                    j = j + 1
                }
                return false
            case FieldGet { object, field }: value = object
            case LoadCapture { field }:
                return field.owner.index == function.declaration.index && field.index < function.captures.length()
                    && function.captures⁅field.index⁆.shared
            else: return false
        }
    }
    return false
}

private micro mir_pointer_pointee(table: TypeTable, value_types: [Option<TypeId>], pointer: u32, write: bool) -> Option<TypeId> {
    match value_types⁅pointer as usize⁆ {
        case Some(ty):
            match type_table_record(table, ty) {
                case Fine(record):
                    match record.kind {
                        case Pointer:
                            if record.child_ids.length() == 1 && (!write || record.mutable) {
                                return Some(TypeId { value: record.child_ids⁅0⁆ })
                            }
                        else:
                            ()
                    }
                case Fail(_):
                    ()
            }
        case None:
            ()
    }
    return None
}

# 模型由非泛型名义声明绑定。伪造的类型实参不能沿用声明的字面量事实。
private micro mir_literal_model(table: TypeTable, ty: TypeId) -> Option<AnalysisModelId> {
    if ty.value as usize >= table.records.length() || table.records⁅ty.value as usize⁆.child_ids.length() != 0 { return None }
    return type_model(table, ty)
}

# A pattern consumes the subject's value domain directly. It does not invoke a method.
private micro mir_pattern_fits(table: TypeTable, ty: TypeId, literal: HirPatternValue) -> bool {
    if !type_table_is_closed(table, ty) { return false }
    match literal {
        case PatternInteger { value }:
            match table.integers.lookup(mir_literal_model(table, ty)) {
                case Some(domain): return integer_value_fits(value, domain)
                case None: return false
            }
        case PatternFloat { value }:
            match table.floating.lookup(mir_literal_model(table, ty)) {
                case Some(domain): return binary_constant_valid(value, domain)
                case None: return false
            }
        case PatternText { value }: return type_table_is_utf8(table, ty) || type_table_is_utf16(table, ty)
        case PatternChar { value }: return type_table_is_char(table, ty)
        case PatternBool { value }: return type_table_is_bool(table, ty)
    }
}

# 验证单函数 MIR 的结构闭合：入口存在、分支目标存在、值引用在范围内。
# code 为空表示通过；否则为首个失败的结构化诊断。
micro mir_verify_function(function: MirFunction, table: TypeTable, callables: MirCallableIndex) -> MirVerifyFailure {
    let value_types: [Option<TypeId>] = match mir_value_types(function) {
        case Fine(bound): bound
        case Fail(error): return error
    }
    return mir_verify_body(function, table, callables, value_types)
}

private micro mir_verify_body(function: MirFunction, table: TypeTable, callables: MirCallableIndex, value_types: [Option<TypeId>]) -> MirVerifyFailure {
    if !type_table_is_closed(table, function.return_type) {
        return mir_verify_function_failure("valkyrie.mir.open_return_type", function.symbol)
    }
    let mut param: usize = 0
    let mut writable: usize = 0
    while writable < function.writable_locals.length() {
        let local: LocalId = function.writable_locals⁅writable⁆
        if local.owner.index != function.declaration.index || local.index < function.params.length() || local.index >= function.local_count {
            return mir_verify_function_failure("valkyrie.mir.invalid_writable_local", function.symbol)
        }
        writable = writable + 1
    }
    while param < function.params.length() {
        if !type_table_is_closed(table, function.params⁅param⁆.ty) {
            return mir_verify_function_failure("valkyrie.mir.open_parameter_type", function.symbol)
        }
        let local: LocalId = function.params⁅param⁆.local
        if local.owner.index != function.declaration.index || local.index != param || local.index >= function.local_count {
            return mir_verify_function_failure("valkyrie.mir.invalid_parameter_slot", function.symbol)
        }
        param = param + 1
    }
    let mut field_index: usize = 0
    while field_index < function.captures.length() {
        let item: MirCapture = function.captures⁅field_index⁆
        if item.field.owner.index != function.declaration.index || item.field.index != field_index
            || item.local.owner.index != function.declaration.index || item.local.index >= function.local_count
            || item.local.index < function.params.length() {
            return mir_verify_function_failure("valkyrie.mir.invalid_capture_slot", function.symbol)
        }
        field_index = field_index + 1
    }
    if !mir_valid_callable_source(function) { return mir_verify_function_failure("valkyrie.mir.invalid_implementation", function.symbol) }
    if !function.implementation.has_body() { return mir_verify_ok() }
    let mut callback_writes: bool = false
    let mut scoped: Option<HashMap<u64, TypeId>> = None
    let mut entry_found: bool = false
    let mut block_index: usize = 0
    while block_index < function.blocks.length() {
        let block: MirBlock = function.blocks⁅block_index⁆
        match function.entry_block {
            case Some(entry):
                if block.id.index == entry.index { entry_found = true }
            case None: ()
        }
        let mut instruction_index: usize = 0
        while instruction_index < block.instructions.length() {
            let instruction: MirInstruction = block.instructions⁅instruction_index⁆
            match instruction.kind {
                case ConstInt { value }:
                    match table.integers.lookup(mir_literal_model(table, instruction.ty)) {
                        case None: return mir_instruction_failure("valkyrie.mir.invalid_integer_type", function.symbol, instruction)
                        case Some(domain):
                            if !integer_value_fits(value, domain) {
                                return mir_instruction_failure("valkyrie.mir.invalid_integer_value", function.symbol, instruction)
                            }
                    }
                case ConstFloat { value }:
                    match table.floating.lookup(mir_literal_model(table, instruction.ty)) {
                        case None: return mir_instruction_failure("valkyrie.mir.invalid_float_type", function.symbol, instruction)
                        case Some(domain):
                            if !binary_constant_valid(value, domain) {
                                return mir_instruction_failure("valkyrie.mir.invalid_float_value", function.symbol, instruction)
                            }
                    }
                case ConstUnit:
                    if !type_table_is_unit(table, instruction.ty) {
                        return mir_instruction_failure("valkyrie.mir.invalid_unit_type", function.symbol, instruction)
                    }
                case InvokeDirect { declaration, arguments }:
                    if !mir_refs_in_range(arguments, function.value_count) {
                        return mir_verify_function_failure("valkyrie.mir.call_argument_out_of_range", function.symbol)
                    }
                    if !mir_direct_bound(callables, declaration, value_types, arguments, instruction.ty) {
                        return mir_verify_function_failure("valkyrie.mir.invalid_direct_target", function.symbol)
                    }
                    let parameters: [MirParam] = callables.entries.get(declaration.index).unwrap().params
                    let mut p: usize = 0
                    while p < parameters.length() {
                        if parameters⁅p⁆.is_mutable && !type_table_is_class(table, parameters⁅p⁆.ty)
                            && !mir_writable_receiver(function, block, instruction_index, arguments⁅p⁆) {
                            return mir_instruction_failure("valkyrie.mir.field_write_permission", function.symbol, instruction)
                        }
                        p = p + 1
                    }
                case Closure { declaration, captures }:
                    let mut c: usize = 0
                    while c < captures.length() {
                        let capture: MirCapture = captures⁅c⁆
                        if capture.shared && !type_table_is_class(table, capture.ty) {
                            let source: usize = capture.source.index
                            let mut borrowed: bool = source < function.params.length()
                            if borrowed && !function.params⁅source⁆.is_mutable {
                                return mir_instruction_failure("valkyrie.mir.invalid_closure_environment", function.symbol, instruction)
                            }
                            # A nested closure cannot extend an inherited loan.
                            let mut k: usize = 0
                            while k < function.captures.length() {
                                let parent: MirCapture = function.captures⁅k⁆
                                if parent.local.index == source {
                                    if !parent.shared { return mir_instruction_failure("valkyrie.mir.invalid_closure_environment", function.symbol, instruction) }
                                    borrowed = true
                                }
                                k = k + 1
                            }
                            if borrowed {
                                if scoped.is_none() {
                                    let pending: HashMap<u64, TypeId> = HashMap::new(0)
                                    scoped = Some(pending)
                                }
                                let mut loans: HashMap<u64, TypeId> = scoped.unwrap()
                                loans.insert(instruction.result as u64, instruction.ty)
                            }
                        }
                        c = c + 1
                    }
                    if !mir_closure_bound(callables, table, function, declaration, captures, instruction.ty) {
                        return mir_verify_function_failure("valkyrie.mir.invalid_closure_environment", function.symbol)
                    }
                case MessageReference { key, arguments }:
                    if !mir_refs_in_range(arguments, function.value_count) {
                        return mir_verify_function_failure("valkyrie.mir.message_argument_out_of_range", function.symbol)
                    }
                case InvokeValue { callee, arguments }:
                    if !mir_has_value_ref(callee, function.value_count) {
                        return mir_verify_function_failure("valkyrie.mir.indirect_callee_out_of_range", function.symbol)
                    }
                    if !mir_refs_in_range(arguments, function.value_count) {
                        return mir_verify_function_failure("valkyrie.mir.call_argument_out_of_range", function.symbol)
                    }
                    if !mir_indirect_bound(table, callee, value_types, arguments, instruction.ty) {
                        return mir_verify_function_failure("valkyrie.mir.invalid_indirect_target", function.symbol)
                    }
                    if table.records⁅value_types⁅callee as usize⁆.unwrap().value as usize⁆.writable_params.length() != 0 {
                        callback_writes = true
                    }
                case FieldGet { object, field }:
                    if !mir_has_value_ref(object, function.value_count) {
                        return mir_verify_function_failure("valkyrie.mir.field_get_out_of_range", function.symbol)
                    }
                case TupleField { object, index }:
                    if !mir_has_value_ref(object, function.value_count) {
                        return mir_verify_function_failure("valkyrie.mir.tuple_field_out_of_range", function.symbol)
                    }
                    let receiver: Option<TypeId> = value_types⁅object as usize⁆
                    if receiver.is_none() || !type_table_is_closed(table, receiver.unwrap()) {
                        return mir_instruction_failure("valkyrie.mir.tuple_owner_invalid", function.symbol, instruction)
                    }
                    let tuple: TypeRecord = table.records⁅receiver.unwrap().value as usize⁆
                    match tuple.kind {
                        case Tuple:
                            if index as usize >= tuple.child_ids.length() || tuple.child_ids⁅index as usize⁆ != instruction.ty.value {
                                return mir_instruction_failure("valkyrie.mir.tuple_field_invalid", function.symbol, instruction)
                            }
                        else: return mir_instruction_failure("valkyrie.mir.tuple_owner_invalid", function.symbol, instruction)
                    }
                case FieldReplace { object, field, value }:
                    if !mir_has_value_ref(object, function.value_count) || !mir_has_value_ref(value, function.value_count) {
                        return mir_verify_function_failure("valkyrie.mir.field_set_out_of_range", function.symbol)
                    }
                case FieldSet { object, field, value }:
                    if !mir_has_value_ref(object, function.value_count) || !mir_has_value_ref(value, function.value_count) {
                        return mir_verify_function_failure("valkyrie.mir.field_set_out_of_range", function.symbol)
                    }
                case PointerLoad { pointer }:
                    if !mir_has_value_ref(pointer, function.value_count) {
                        return mir_verify_function_failure("valkyrie.mir.pointer_ref_out_of_range", function.symbol)
                    }
                    match mir_pointer_pointee(table, value_types, pointer, false) {
                        case Some(pointee):
                            if instruction.ty.value != pointee.value {
                                return mir_verify_function_failure("valkyrie.mir.pointer_pointee_type_mismatch", function.symbol)
                            }
                        case None:
                            return mir_verify_function_failure("valkyrie.mir.pointer_read_permission", function.symbol)
                    }
                case PointerStore { pointer, value }:
                    if !mir_has_value_ref(pointer, function.value_count) || !mir_has_value_ref(value, function.value_count) {
                        return mir_verify_function_failure("valkyrie.mir.pointer_ref_out_of_range", function.symbol)
                    }
                    match mir_pointer_pointee(table, value_types, pointer, true) {
                        case Some(pointee):
                            if instruction.ty.value != pointee.value {
                                return mir_verify_function_failure("valkyrie.mir.pointer_pointee_type_mismatch", function.symbol)
                            }
                            match value_types⁅value as usize⁆ {
                                case Some(stored):
                                    if stored.value != pointee.value {
                                        return mir_verify_function_failure("valkyrie.mir.pointer_pointee_type_mismatch", function.symbol)
                                    }
                                case None:
                                    return mir_verify_function_failure("valkyrie.mir.pointer_stored_value_undefined", function.symbol)
                            }
                        case None:
                            return mir_verify_function_failure("valkyrie.mir.pointer_write_permission", function.symbol)
                    }
                case StructNew { declaration, field_ids, field_values }:
                    let mut field_index: usize = 0
                    while field_index < field_values.length() {
                        if !mir_has_value_ref(field_values⁅field_index⁆, function.value_count) {
                            return mir_verify_function_failure("valkyrie.mir.struct_new_out_of_range", function.symbol)
                        }
                        field_index = field_index + 1
                    }
                case ArrayLiteral { elements }:
                    let item: TypeId = match type_table_array_element(table, instruction.ty) {
                        case Some(child): child
                        case None: return mir_instruction_failure("valkyrie.mir.array_literal_type", function.symbol, instruction)
                    }
                    let mut array_index: usize = 0
                    while array_index < elements.length() {
                        if !mir_has_value_ref(elements⁅array_index⁆, function.value_count) {
                            return mir_instruction_failure("valkyrie.mir.array_literal_out_of_range", function.symbol, instruction)
                        }
                        let actual: Option<TypeId> = value_types⁅elements⁅array_index⁆ as usize⁆
                        if actual.is_none() || actual.unwrap().value != item.value {
                            return mir_instruction_failure("valkyrie.mir.array_element_type", function.symbol, instruction)
                        }
                        array_index = array_index + 1
                    }
                case TupleLiteral { elements }:
                    if instruction.ty.value as usize >= table.records.length() {
                        return mir_instruction_failure("valkyrie.mir.tuple_owner_invalid", function.symbol, instruction)
                    }
                    let tuple: TypeRecord = table.records⁅instruction.ty.value as usize⁆
                    match tuple.kind {
                        case Tuple:
                            if tuple.child_ids.length() != elements.length() {
                                return mir_instruction_failure("valkyrie.mir.tuple_arity", function.symbol, instruction)
                            }
                        else: return mir_instruction_failure("valkyrie.mir.tuple_owner_invalid", function.symbol, instruction)
                    }
                    let mut tuple_index: usize = 0
                    while tuple_index < elements.length() {
                        if !mir_has_value_ref(elements⁅tuple_index⁆, function.value_count) {
                            return mir_verify_function_failure("valkyrie.mir.tuple_literal_out_of_range", function.symbol)
                        }
                        let actual: Option<TypeId> = value_types⁅elements⁅tuple_index⁆ as usize⁆
                        if actual.is_none() || actual.unwrap().value != tuple.child_ids⁅tuple_index⁆ {
                            return mir_instruction_failure("valkyrie.mir.tuple_element_type", function.symbol, instruction)
                        }
                        tuple_index = tuple_index + 1
                    }
                case VariantConstruct { variant, field_ids, field_values }:
                    let mut variant_field_index: usize = 0
                    while variant_field_index < field_values.length() {
                        if !mir_has_value_ref(field_values⁅variant_field_index⁆, function.value_count) {
                            return mir_verify_function_failure("valkyrie.mir.variant_construct_out_of_range", function.symbol)
                        }
                        variant_field_index = variant_field_index + 1
                    }
                case VariantTest { value, variant }:
                    if !mir_has_value_ref(value, function.value_count) {
                        return mir_verify_function_failure("valkyrie.mir.variant_test_out_of_range", function.symbol)
                    }
                    let receiver: Option<TypeId> = value_types⁅value as usize⁆
                    if receiver.is_none() || !mir_nominal_owner(table, receiver.unwrap(), variant.declaration)
                        || !type_table_is_bool(table, instruction.ty) {
                        return mir_instruction_failure("valkyrie.mir.variant_owner_invalid", function.symbol, instruction)
                    }
                case VariantField { value, field }:
                    if !mir_has_value_ref(value, function.value_count) {
                        return mir_verify_function_failure("valkyrie.mir.variant_field_out_of_range", function.symbol)
                    }
                    let receiver: Option<TypeId> = value_types⁅value as usize⁆
                    if receiver.is_none() || !mir_nominal_owner(table, receiver.unwrap(), field.declaration) {
                        return mir_instruction_failure("valkyrie.mir.variant_field_owner_invalid", function.symbol, instruction)
                    }
                case Cast { value, ty }:
                    if !mir_has_value_ref(value, function.value_count) {
                        return mir_verify_function_failure("valkyrie.mir.cast_out_of_range", function.symbol)
                    }
                    match value_types⁅value as usize⁆ {
                        case Some(source):
                            if ty.value != instruction.ty.value || !type_table_explicit_cast(table, source, ty) {
                                return mir_instruction_failure("valkyrie.mir.invalid_cast", function.symbol, instruction)
                            }
                        case None: return mir_instruction_failure("valkyrie.mir.undefined_cast_source", function.symbol, instruction)
                    }
                case ConstNullDataPointer:
                    if type_table_data_pointer(table, instruction.ty).is_none() {
                        return mir_instruction_failure("valkyrie.mir.invalid_null_data_pointer", function.symbol, instruction)
                    }
                case LoadLocal { local, ty }:
                    if local.owner.index != function.declaration.index || local.index >= function.local_count || instruction.ty.value != ty.value {
                        return mir_verify_function_failure("valkyrie.mir.invalid_load_local", function.symbol)
                    }
                case LoadCapture { field }:
                    if field.owner.index != function.declaration.index || field.index >= function.captures.length()
                        || function.captures⁅field.index⁆.ty.value != instruction.ty.value {
                        return mir_verify_function_failure("valkyrie.mir.invalid_capture_load", function.symbol)
                    }
                case StoreCapture { field, value }:
                    if field.owner.index != function.declaration.index || field.index >= function.captures.length()
                        || !function.captures⁅field.index⁆.shared || function.captures⁅field.index⁆.ty.value != instruction.ty.value
                        || !mir_has_value_ref(value, function.value_count) {
                        return mir_verify_function_failure("valkyrie.mir.invalid_capture_store", function.symbol)
                    }
                case StoreLocal { local, value, ty }:
                    if local.owner.index != function.declaration.index || local.index >= function.local_count || instruction.ty.value != ty.value {
                        return mir_verify_function_failure("valkyrie.mir.invalid_store_local", function.symbol)
                    }
                    if !mir_has_value_ref(value, function.value_count) {
                        return mir_verify_function_failure("valkyrie.mir.store_local_out_of_range", function.symbol)
                    }
                    if !mir_value_has_type(value_types, value, ty) {
                        return mir_instruction_failure("valkyrie.mir.local_type_mismatch", function.symbol, instruction)
                    }
                else:
                    ()
            }
            instruction_index = instruction_index + 1
        }
        match block.terminator {
            case Raise { value }:
                if !mir_has_value_ref(value, function.value_count) {
                    return mir_verify_function_failure("valkyrie.mir.raise_payload_out_of_range", function.symbol)
                }
            case Return { value }:
                if !mir_has_value_ref(value, function.value_count) {
                    return mir_verify_function_failure("valkyrie.mir.return_out_of_range", function.symbol)
                }
                if !mir_value_has_type(value_types, value, function.return_type) {
                    return mir_verify_function_failure("valkyrie.mir.return_type_mismatch", function.symbol)
                }
            case ReturnVoid:
                if !type_table_is_unit(table, function.return_type) {
                    return mir_verify_function_failure("valkyrie.mir.return_type_mismatch", function.symbol)
                }
            case Jump { target }:
                ()
            case CondBranch { condition, then_target, else_target }:
                if !mir_has_value_ref(condition, function.value_count) {
                    return mir_verify_function_failure("valkyrie.mir.condition_out_of_range", function.symbol)
                }
            case LiteralBranch { value, literal, then_target, else_target }:
                if !mir_has_value_ref(value, function.value_count) || value_types⁅value as usize⁆.is_none()
                    || !mir_pattern_fits(table, value_types⁅value as usize⁆.unwrap(), literal) {
                    let mut failure: MirVerifyFailure = mir_verify_function_failure("valkyrie.mir.invalid_literal_pattern", function.symbol)
                    failure.span = block.span
                    return failure
                }
            else:
                ()
        }
        block_index = block_index + 1
    }
    if !entry_found {
        return mir_verify_function_failure("valkyrie.mir.missing_entry_block", function.symbol)
    }
    let variants: MirVerifyFailure = mir_verify_variant_projections(function)
    if variants.code.length() != 0 { return variants }
    let available: MirVerifyFailure = mir_verify_availability(function)
    if available.code.length() != 0 { return available }
    if scoped.is_some() {
        if !mir_scoped_uses(function, scoped.unwrap(), Some(callables)) {
            return mir_verify_function_failure("valkyrie.mir.invalid_closure_environment", function.symbol)
        }
    }
    if !callback_writes { return available }
    return mir_verify_callback_permissions(function, table, value_types)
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
            case LiteralBranch { value, literal, then_target, else_target }:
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

micro mir_function_has_block(function: MirFunction, block_id: MirBlockId) -> bool {
    let mut index: usize = 0
    while index < function.blocks.length() {
        if function.blocks⁅index⁆.id.index == block_id.index {
            return true
        }
        index = index + 1
    }
    return false
}

