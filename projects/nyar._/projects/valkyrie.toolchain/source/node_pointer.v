namespace valkyrie.toolchain;

using valkyrie.toolchain;
using nyar.analysis.integer.{IntegerDomain};
using nyar.language.valkyrie.type_table;
using nyar.emitter.native.x64.program;
using std.types.{Result, Fine, Fail, Option, Some, None};
using std.collection.{ArrayList, HashMap};

# The address carrier and the layout of the pointed-to value are independent.
micro node_data_pointer(table: TypeTable, ty: TypeId, write: bool) -> Option<TypeId> {
    match type_table_data_pointer(table, ty) {
        case Some(record):
            if !write || record.mutable { return Some(TypeId { value: record.child_ids⁅0⁆ }) }
        case None: ()
    }
    return None
}

# These are the memory widths this projection currently supports. In
# particular, single-word calling convention width does not imply stride.
private micro node_checked_memory_pointee(table: TypeTable, pointer: NodeValue, ty: TypeId, write: bool) -> Result<TypeId, utf8> {
    let pointee: TypeId = match node_data_pointer(table, pointer.ty, write) {
        case Some(value): value
        case None: return Fail("invalid data pointer permission")
    }
    if pointer.words.length() != 1 || pointee.value != ty.value { return Fail("invalid data pointer operand") }
    return Fine(pointee)
}

private micro node_pointee_memory_width(table: TypeTable, ty: TypeId) -> Option<X64MemoryWidth> {
    if node_data_pointer(table, ty, false).is_some() { return Some(Mem64) }
    match x64_word_domain(table, ty) {
        case Fine(domain):
            if domain.width == 8 { return Some(Mem8) }
            if domain.width == 16 { return Some(Mem16) }
            if domain.width == 32 { return Some(Mem32) }
            if domain.width == 64 { return Some(Mem64) }
        case Fail(_): ()
    }
    return None
}

# Address layout is requested only at an actual memory access. Use the same
# selected record as argument packing and check each physical field separately.
private micro node_memory_record(records: NodeRecordLayouts, table: TypeTable, ty: TypeId) -> Result<X64WordRecord, utf8> {
    if !type_table_kind_is_nominal(table, ty) { return Fail("unsupported data pointer pointee layout") }
    let owner: TypeDeclId = table.records⁅ty.value as usize⁆.declaration
    match node_record_layout(records, table, ty, owner) {
        case Fine(shape):
            if shape.aggregate { return Fail("composite record needs typed storage") }
            return Fine(shape.layout)
        case Fail(_): return Fail("unsupported data pointer pointee layout")
    }
}

micro node_pointer_load(mut builder: X64ModuleBuilder, target: X64FunctionId, block: X64BlockId,
    records: NodeRecordLayouts, table: TypeTable, pointer: NodeValue, ty: TypeId
) -> Result<NodeValue, utf8> {
    match node_checked_memory_pointee(table, pointer, ty, false) {
        case Fine(_): ()
        case Fail(error): return Fail(error)
    }
    match node_pointee_memory_width(table, ty) {
        case Some(width):
            match builder.load(target, block, pointer.words⁅0⁆, 0, width) {
                case Fine(value): return Fine(NodeValue { ty: ty, words: [value] })
                case Fail(error): return Fail(error)
            }
        case None: ()
    }
    let shape: X64WordRecord = match node_memory_record(records, table, ty) {
        case Fine(value): value
        case Fail(error): return Fail(error)
    }
    let mut fields: ArrayList<X64ValueId> = ArrayList::new(shape.fields.length())
    while fields.length() < shape.fields.length() {
        let access: X64RecordAccess = match x64_record_access(shape, fields.length()) {
            case Fine(value): value
            case Fail(error): return Fail(error)
        }
        match builder.load(target, block, pointer.words⁅0⁆, access.displacement, access.width) {
            case Fine(value): fields.push(value)
            case Fail(error): return Fail(error)
        }
    }
    match x64_pack_words(builder, target, block, shape, fields.to_array()) {
        case Fine(words): return Fine(NodeValue { ty: ty, words: words })
        case Fail(error): return Fail(error)
    }
}

micro node_pointer_store(mut builder: X64ModuleBuilder, target: X64FunctionId, block: X64BlockId,
    records: NodeRecordLayouts, table: TypeTable, pointer: NodeValue, input: NodeValue, ty: TypeId
) -> Result<NodeValue, utf8> {
    if input.ty.value != ty.value { return Fail("invalid data pointer store value") }
    match node_checked_memory_pointee(table, pointer, ty, true) {
        case Fine(_): ()
        case Fail(error): return Fail(error)
    }
    match node_pointee_memory_width(table, ty) {
        case Some(width):
            if input.words.length() != 1 { return Fail("invalid scalar store carrier") }
            match builder.store(target, block, pointer.words⁅0⁆, 0, width, input.words⁅0⁆) {
                case Fine(_): return Fine(input)
                case Fail(error): return Fail(error)
            }
        case None: ()
    }
    let shape: X64WordRecord = match node_memory_record(records, table, ty) {
        case Fine(value): value
        case Fail(error): return Fail(error)
    }
    if input.words.length() != shape.words { return Fail("invalid record store carrier") }
    let mut index: usize = 0
    while index < shape.fields.length() {
        let access: X64RecordAccess = match x64_record_access(shape, index) {
            case Fine(value): value
            case Fail(error): return Fail(error)
        }
        let value: X64ValueId = match x64_unpack_field(builder, target, block, shape, input.words, index) {
            case Fine(part): part
            case Fail(error): return Fail(error)
        }
        match builder.store(target, block, pointer.words⁅0⁆, access.displacement, access.width, value) {
            case Fine(_): ()
            case Fail(error): return Fail(error)
        }
        index = index + 1
    }
    return Fine(input)
}

# Reinterpretation changes the checked view of the same address. No access to
# the pointed-to storage occurs here.
micro node_pointer_cast(table: TypeTable, pointer: NodeValue, ty: TypeId) -> Result<NodeValue, utf8> {
    if pointer.words.length() != 1 { return Fail("invalid address carrier") }
    if !type_table_explicit_cast(table, pointer.ty, ty) { return Fail("invalid data pointer cast") }
    if node_data_pointer(table, ty, false).is_some() { return Fine(NodeValue { ty: ty, words: pointer.words }) }
    match x64_word_domain(table, ty) {
        case Fine(domain):
            if domain.width == 64 && !domain.signed { return Fine(NodeValue { ty: ty, words: pointer.words }) }
        case Fail(_): ()
    }
    return Fail("data pointer address requires an unsigned 64-bit integer")
}
