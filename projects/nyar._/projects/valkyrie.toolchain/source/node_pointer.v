namespace valkyrie.toolchain;

using valkyrie.toolchain;
using nyar.analysis.integer.{IntegerDomain};
using nyar.language.valkyrie.type_table;
using nyar.emitter.native.x64.program;
using std.types.{Result, Fine, Fail, Option, Some, None};

# The address carrier and the layout of the pointed-to value are independent.
micro node_data_pointer(table: TypeTable, ty: TypeId, write: bool) -> Option<TypeId> {
    if !type_table_is_closed(table, ty) { return None }
    let record: TypeRecord = table.records⁅ty.value as usize⁆
    match record.kind {
        case Pointer:
            if record.child_ids.length() == 1 && (!write || record.mutable) {
                let child: TypeId = TypeId { value: record.child_ids⁅0⁆ }
                if !node_function_value(table, child) { return Some(child) }
            }
        else: ()
    }
    return None
}

# These are the memory widths this projection currently supports. In
# particular, single-word calling convention width does not imply stride.
private micro node_pointer_scalar(table: TypeTable, pointer: NodeValue, ty: TypeId, write: bool) -> Result<X64Scalar, utf8> {
    let child: TypeId = match node_data_pointer(table, pointer.ty, write) {
        case Some(value): value
        case None: return Fail("invalid data pointer permission")
    }
    if pointer.words.length() != 1 || child.value != ty.value { return Fail("invalid data pointer operand") }
    if node_data_pointer(table, child, false).is_some() { return Fine(I64) }
    match x64_word_domain(table, child) {
        case Fine(domain):
            if domain.width == 32 { return Fine(I32) }
            if domain.width == 64 { return Fine(I64) }
        case Fail(_): ()
    }
    return Fail("unsupported data pointer pointee layout")
}

micro node_pointer_load(mut builder: X64ModuleBuilder, target: X64FunctionId, block: X64BlockId,
    table: TypeTable, pointer: NodeValue, ty: TypeId
) -> Result<NodeValue, utf8> {
    let scalar: X64Scalar = match node_pointer_scalar(table, pointer, ty, false) {
        case Fine(value): value
        case Fail(error): return Fail(error)
    }
    match builder.load(target, block, pointer.words⁅0⁆, 0, scalar) {
        case Fine(value): return Fine(NodeValue { ty: ty, words: [value] })
        case Fail(error): return Fail(error)
    }
}

micro node_pointer_store(mut builder: X64ModuleBuilder, target: X64FunctionId, block: X64BlockId,
    table: TypeTable, pointer: NodeValue, input: NodeValue, ty: TypeId
) -> Result<NodeValue, utf8> {
    if input.ty.value != ty.value || input.words.length() != 1 { return Fail("invalid data pointer store value") }
    let scalar: X64Scalar = match node_pointer_scalar(table, pointer, ty, true) {
        case Fine(value): value
        case Fail(error): return Fail(error)
    }
    match builder.store(target, block, pointer.words⁅0⁆, 0, scalar, input.words⁅0⁆) {
        case Fine(_): return Fine(input)
        case Fail(error): return Fail(error)
    }
}

# Explicit address observation, e.g. checking a nullable C return. This
# projection does not manufacture a pointer from an integer.
micro node_pointer_address(table: TypeTable, pointer: NodeValue, ty: TypeId) -> Result<NodeValue, utf8> {
    if pointer.words.length() != 1 { return Fail("invalid address carrier") }
    match x64_word_domain(table, ty) {
        case Fine(domain):
            if domain.width == 64 && !domain.signed { return Fine(NodeValue { ty: ty, words: pointer.words }) }
        case Fail(_): ()
    }
    return Fail("data pointer address requires an unsigned 64-bit integer")
}
