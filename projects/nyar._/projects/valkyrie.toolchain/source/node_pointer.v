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

# The internal packed representation is memory-compatible only if every
# physical word is one complete field. Never read or write record padding.
private micro node_memory_word_count(records: NodeRecordLayouts, table: TypeTable, ty: TypeId) -> Result<usize, utf8> {
    if !type_table_kind_is_nominal(table, ty) { return Fail("unsupported data pointer pointee layout") }
    let owner: TypeDeclId = table.records⁅ty.value as usize⁆.declaration
    let record: NodeRecord = match node_record_layout(records, table, ty, owner) {
        case Fine(shape): shape
        case Fail(_): return Fail("unsupported data pointer pointee layout")
    }
    if record.layout.fields.length() != record.layout.words { return Fail("record is not a dense machine word layout") }
    let mut index: usize = 0
    while index < record.layout.words {
        let field: X64WordField = record.layout.fields⁅index⁆
        if field.word != index || field.shift != 0 || field.bits != 64 { return Fail("record is not a dense machine word layout") }
        index = index + 1
    }
    match x64_word_offset(record.layout.words - 1) {
        case Fine(_): return Fine(record.layout.words)
        case Fail(error): return Fail(error)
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
    let count: usize = match node_memory_word_count(records, table, ty) {
        case Fine(value): value
        case Fail(error): return Fail(error)
    }
    let mut words: ArrayList<X64ValueId> = ArrayList::new(count)
    while words.length() < count {
        let offset: i32 = x64_word_offset(words.length()).unwrap()
        match builder.load(target, block, pointer.words⁅0⁆, offset, Mem64) {
            case Fine(value): words.push(value)
            case Fail(error): return Fail(error)
        }
    }
    return Fine(NodeValue { ty: ty, words: words.to_array() })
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
    let count: usize = match node_memory_word_count(records, table, ty) {
        case Fine(value): value
        case Fail(error): return Fail(error)
    }
    if input.words.length() != count { return Fail("invalid record store carrier") }
    let mut index: usize = 0
    while index < count {
        let offset: i32 = x64_word_offset(index).unwrap()
        match builder.store(target, block, pointer.words⁅0⁆, offset, Mem64, input.words⁅index⁆) {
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
