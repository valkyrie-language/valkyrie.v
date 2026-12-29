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
private micro node_pointer_scalar_width(records: NodeRecordLayouts, table: TypeTable, ty: TypeId) -> Option<X64MemoryWidth> {
    if node_data_pointer(table, ty, false).is_some() { return Some(Mem64) }
    if type_table_is_class(table, ty) { return Some(Mem64) }
    if node_enum_size(records, table, ty) > 0 { return Some(Mem64) }
    if x64_word_boolean(table, ty) { return Some(Mem8) }
    if node_character(table, ty) { return Some(Mem32) }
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

private micro node_pointer_displacement(base: u32, offset: u32) -> Result<i32, utf8> {
    let total: u64 = (base as u64) + (offset as u64)
    if total > 2147483647_u64 { return Fail("data pointer storage displacement overflow") }
    return Fine(total as i32)
}

# Typed storage read: reconstruct the checked value carrier from the selected
# physical storage layout. Nested records recurse by their own field layout.
private micro node_pointer_load_value(mut builder: X64ModuleBuilder, target: X64FunctionId, block: X64BlockId,
    records: NodeRecordLayouts, table: TypeTable, base: X64ValueId, displacement: u32, ty: TypeId
) -> Result<NodeValue, utf8> {
    if node_function_value(table, ty) || node_utf8_span(table, ty) {
        let code_at: i32 = match node_pointer_displacement(displacement, 0) {
            case Fine(value): value
            case Fail(error): return Fail(error)
        }
        let env_at: i32 = match node_pointer_displacement(displacement, 8) {
            case Fine(value): value
            case Fail(error): return Fail(error)
        }
        let code: X64ValueId = match builder.load(target, block, base, code_at, Mem64) {
            case Fine(value): value
            case Fail(error): return Fail(error)
        }
        let env: X64ValueId = match builder.load(target, block, base, env_at, Mem64) {
            case Fine(value): value
            case Fail(error): return Fail(error)
        }
        return Fine(NodeValue {ty: ty, words: [code, env]})
    }
    match node_pointer_scalar_width(records, table, ty) {
        case Some(width):
            let at: i32 = match node_pointer_displacement(displacement, 0) {
                case Fine(value): value
                case Fail(error): return Fail(error)
            }
            match builder.load(target, block, base, at, width) {
                case Fine(value): return Fine(NodeValue {ty: ty, words: [value]})
                case Fail(error): return Fail(error)
            }
        case None: ()
    }
    if node_is_sum(records, table, ty) {
        let sum_shape: NodeSumCarrier = match node_sum_carrier(records, table, ty) {
            case Fine(value): value
            case Fail(error): return Fail(error)
        }
        let mut words: ArrayList<X64ValueId> = ArrayList::new(sum_shape.words)
        let mut index: usize = 0
        while index < sum_shape.words {
            let offset: i32 = match node_pointer_displacement(displacement, (index * 8) as u32) {
                case Fine(value): value
                case Fail(error): return Fail(error)
            }
            match builder.load(target, block, base, offset, Mem64) {
                case Fine(word): words.push(word)
                case Fail(error): return Fail(error)
            }
            index = index + 1
        }
        return Fine(NodeValue {ty: ty, words: words.to_array()})
    }
    if !type_table_kind_is_nominal(table, ty) { return Fail("unsupported typed storage pointee layout") }
    let owner: TypeDeclId = table.records⁅ty.value as usize⁆.declaration
    let shape: NodeRecord = match node_record_layout(records, table, ty, owner) {
        case Fine(value): value
        case Fail(error): return Fail(error)
    }
    let offsets: [u32] = match node_storage_record_offsets(records, shape.field_types) {
        case Fine(value): value
        case Fail(error): return Fail(error)
    }
    let mut parts: ArrayList<X64ValueId> = ArrayList::new(shape.layout.fields.length())
    let mut i: usize = 0
    while i < shape.field_types.length() {
        let field: TypeId = shape.field_types⁅i⁆
        let field_value: NodeValue = match node_pointer_load_value(builder, target, block, records, records.members.table, base, displacement + offsets⁅i⁆, field) {
            case Fine(value): value
            case Fail(error): return Fail(error)
        }
        let mut j: usize = 0
        while j < field_value.words.length() {
            parts.push(field_value.words⁅j⁆)
            j = j + 1
        }
        i = i + 1
    }
    match x64_pack_words(builder, target, block, shape.layout, parts.to_array()) {
        case Fine(words): return Fine(NodeValue {ty: ty, words: words})
        case Fail(error): return Fail(error)
    }
}

# Typed storage write: unpack the checked carrier by its declared fields, then
# store each field at its own physical displacement.
micro node_pointer_store_value(mut builder: X64ModuleBuilder, target: X64FunctionId, block: X64BlockId,
    records: NodeRecordLayouts, table: TypeTable, base: X64ValueId, displacement: u32, input: NodeValue, ty: TypeId
) -> Result<bool, utf8> {
    if node_function_value(table, ty) || node_utf8_span(table, ty) {
        if input.words.length() != 2 { return Fail("invalid two-word store carrier") }
        let code_at: i32 = match node_pointer_displacement(displacement, 0) {
            case Fine(value): value
            case Fail(error): return Fail(error)
        }
        let env_at: i32 = match node_pointer_displacement(displacement, 8) {
            case Fine(value): value
            case Fail(error): return Fail(error)
        }
        match builder.store(target, block, base, code_at, Mem64, input.words⁅0⁆) {
            case Fine(_): ()
            case Fail(error): return Fail(error)
        }
        match builder.store(target, block, base, env_at, Mem64, input.words⁅1⁆) {
            case Fine(_): return Fine(true)
            case Fail(error): return Fail(error)
        }
    }
    match node_pointer_scalar_width(records, table, ty) {
        case Some(width):
            if input.words.length() != 1 { return Fail("invalid scalar store carrier") }
            let at: i32 = match node_pointer_displacement(displacement, 0) {
                case Fine(value): value
                case Fail(error): return Fail(error)
            }
            match builder.store(target, block, base, at, width, input.words⁅0⁆) {
                case Fine(_): return Fine(true)
                case Fail(error): return Fail(error)
            }
        case None: ()
    }
    if node_is_sum(records, table, ty) {
        let sum_shape: NodeSumCarrier = match node_sum_carrier(records, table, ty) {
            case Fine(value): value
            case Fail(error): return Fail(error)
        }
        if input.words.length() != sum_shape.words { return Fail("invalid sum store carrier") }
        let mut index: usize = 0
        while index < sum_shape.words {
            let offset: i32 = match node_pointer_displacement(displacement, (index * 8) as u32) {
                case Fine(value): value
                case Fail(error): return Fail(error)
            }
            match builder.store(target, block, base, offset, Mem64, input.words⁅index⁆) {
                case Fine(_): ()
                case Fail(error): return Fail(error)
            }
            index = index + 1
        }
        return Fine(true)
    }
    if !type_table_kind_is_nominal(table, ty) { return Fail("unsupported typed storage pointee layout") }
    let owner: TypeDeclId = table.records⁅ty.value as usize⁆.declaration
    let shape: NodeRecord = match node_record_layout(records, table, ty, owner) {
        case Fine(value): value
        case Fail(error): return Fail(error)
    }
    if input.words.length() != shape.layout.words { return Fail("invalid record store carrier") }
    let offsets: [u32] = match node_storage_record_offsets(records, shape.field_types) {
        case Fine(value): value
        case Fail(error): return Fail(error)
    }
    let mut i: usize = 0
    while i < shape.field_types.length() {
        let start: usize = shape.starts⁅i⁆
        let end: usize = shape.starts⁅i + 1⁆
        let mut words: ArrayList<X64ValueId> = ArrayList::new(end - start)
        let mut k: usize = start
        while k < end {
            match x64_unpack_field(builder, target, block, shape.layout, input.words, k) {
                case Fine(word): words.push(word)
                case Fail(error): return Fail(error)
            }
            k = k + 1
        }
        let field_value: NodeValue = NodeValue {ty: shape.field_types⁅i⁆, words: words.to_array()}
        match node_pointer_store_value(builder, target, block, records, records.members.table, base, displacement + offsets⁅i⁆, field_value, shape.field_types⁅i⁆) {
            case Fine(_): ()
            case Fail(error): return Fail(error)
        }
        i = i + 1
    }
    return Fine(true)
}

micro node_pointer_load(mut builder: X64ModuleBuilder, target: X64FunctionId, block: X64BlockId,
    records: NodeRecordLayouts, table: TypeTable, pointer: NodeValue, ty: TypeId
) -> Result<NodeValue, utf8> {
    match node_checked_memory_pointee(table, pointer, ty, false) {
        case Fine(_): ()
        case Fail(error): return Fail(error)
    }
    return node_pointer_load_value(builder, target, block, records, table, pointer.words⁅0⁆, 0, ty)
}

micro node_pointer_store(mut builder: X64ModuleBuilder, target: X64FunctionId, block: X64BlockId,
    records: NodeRecordLayouts, table: TypeTable, pointer: NodeValue, input: NodeValue, ty: TypeId
) -> Result<NodeValue, utf8> {
    if input.ty.value != ty.value { return Fail("invalid data pointer store value") }
    match node_checked_memory_pointee(table, pointer, ty, true) {
        case Fine(_): ()
        case Fail(error): return Fail(error)
    }
    match node_pointer_store_value(builder, target, block, records, table, pointer.words⁅0⁆, 0, input, ty) {
        case Fine(_): return Fine(input)
        case Fail(error): return Fail(error)
    }
}


# Every load/store must traverse a checked data-pointer carrier whose pointee
# and write permission match the requested operation. Managed class references
# and closure environments never become raw pointer dereference targets here;
# typed storage owners use the explicit storage helpers instead.
micro node_checked_memory_pointee(table: TypeTable, pointer: NodeValue, ty: TypeId, write: bool) -> Result<TypeId, utf8> {
    if pointer.words.length() != 1 { return Fail("invalid data pointer carrier") }
    let record: TypeRecord = match type_table_data_pointer(table, pointer.ty) {
        case Some(value): value
        case None: return Fail("pointer is not a data pointer")
    }
    if write && !record.mutable { return Fail("write through immutable data pointer") }
    let pointee: TypeId = TypeId { value: record.child_ids⁅0⁆ }
    if pointee.value != ty.value { return Fail("data pointer pointee type mismatch") }
    if type_table_is_class(table, ty) || node_function_value(table, ty) {
        return Fail("data pointer cannot access managed class or closure value")
    }
    return Fine(ty)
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
