namespace valkyrie.toolchain;

using valkyrie.toolchain;
using nyar.analysis.integer.{IntegerDomain};
using nyar.language.valkyrie.type_table;
using nyar.emitter.native.x64.program;
using std.types.{Result, Fine, Fail, Some, None};

# Internal integer values are low-bit patterns. A machine word is not an
# external calling convention or a grant to use any particular operation.
micro x64_word_domain(table: TypeTable, ty: TypeId) -> Result<IntegerDomain, utf8> {
    if !type_table_fieldless_value(table, ty) { return Fail("missing integer value representation") }
    match table.integers.lookup(type_model(table, ty)) {
        case Some(domain):
            if domain.width > 0 && domain.width <= 64 { return Fine(domain) }
            return Fail("integer does not fit one x64 word")
        case None: return Fail("missing integer domain")
    }
}

micro x64_word_scalar_domain(table: TypeTable, ty: TypeId) -> Result<IntegerDomain, utf8> {
    if node_character(table, ty) {
        return Fine(IntegerDomain { width: 32 as usize, signed: false })
    }
    return x64_word_domain(table, ty)
}

micro node_word_integer(table: TypeTable, ty: TypeId) -> bool {
    match x64_word_domain(table, ty) {
        case Fine(_): return true
        case Fail(_): return false
    }
}

micro x64_word_boolean(table: TypeTable, ty: TypeId) -> bool {
    return type_table_fieldless_value(table, ty) && type_table_is_bool(table, ty)
}

# Only called for a checked explicit cast. Never shift by the word width.
micro x64_word_cast(mut builder: X64ModuleBuilder, target: X64FunctionId, current: X64BlockId,
    table: TypeTable, source: NodeValue, ty: TypeId
) -> Result<NodeValue, utf8> {
    let from: IntegerDomain = match x64_word_scalar_domain(table, source.ty) {
        case Fine(value): value
        case Fail(error): return Fail(error)
    }
    let to: IntegerDomain = match x64_word_scalar_domain(table, ty) {
        case Fine(value): value
        case Fail(error): return Fail(error)
    }
    if source.words.length() != 1 { return Fail("invalid integer value") }
    let word: X64ValueId = match builder.resize_word(target, current, source.words⁅0⁆, from.width, to.width, from.signed) {
        case Fine(value): value
        case Fail(error): return Fail(error)
    }
    return Fine(NodeValue { ty: ty, words: [word] })
}
