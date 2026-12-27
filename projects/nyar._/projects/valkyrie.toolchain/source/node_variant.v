namespace valkyrie.toolchain;

using valkyrie.toolchain;
using nyar.language.valkyrie.mir;
using nyar.language.valkyrie.type_table;
using nyar.emitter.native.x64.program;
using std.collection.{ArrayList, HashMap};
using std.types.{Result, Fine, Fail, Option, Some, None};

# A closed sum's internal value carrier has an ordinal and room for its
# largest supported payload. It specifies no memory layout or external ABI.
structure NodeSumCarrier {
    payloads: [Option<TypeId>]
    words: usize
}

micro node_is_sum(records: NodeRecordLayouts, table: TypeTable, ty: TypeId) -> bool {
    if !type_table_kind_is_nominal(table, ty) { return false }
    let owner: TypeDeclId = table.records⁅ty.value as usize⁆.declaration
    match records.declarations.get(owner.value as u64) {
        case Some(item):
            match item.kind {
                case Unite: return true
                else: ()
            }
        case None: ()
    }
    return false
}

micro node_sum_carrier(records: NodeRecordLayouts, table: TypeTable, ty: TypeId) -> Result<NodeSumCarrier, utf8> {
    match records.sums.get(ty.value as u64) {
        case Some(found): return Fine(found)
        case None: ()
    }
    if !type_table_is_closed(table, ty) || !node_is_sum(records, table, ty) { return Fail("expected closed sum") }
    match records.representations.bindings.get(ty.value as u64) {
        case Some(choice):
            match choice {
                case ProvidedRepresentation { candidate }: return Fail("unsupported substituted sum carrier")
                else: ()
            }
        case None: ()
    }
    let record: TypeRecord = table.records⁅ty.value as usize⁆
    let item: MirTypeDecl = records.declarations.get(record.declaration.value as u64).unwrap()
    if item.variant_decls.length() == 0 { return Fail("missing sum alternatives") }
    let mut words: usize = 1
    let mut alternatives: ArrayList<Option<TypeId>> = ArrayList::new(item.variant_decls.length())
    let mut i: usize = 0
    while i < item.variant_decls.length() {
        let member: MirVariantDecl = item.variant_decls⁅i⁆
        if member.field_types.length() != member.fields.length() || member.fields.length() > 1 {
            return Fail("unsupported sum payload arity")
        }
        if member.fields.length() == 0 { alternatives.push(None) }
        else {
            let field: TypeId = match records.members.field(record.declaration, record.child_ids, member.field_types⁅0⁆) {
                case Some(value): value
                case None: return Fail("open sum payload")
            }
            let closed: TypeTable = records.members.table
            if !node_word_integer(closed, field) && !x64_word_boolean(closed, field) { return Fail("unsupported sum payload carrier") }
            alternatives.push(Some(field))
            words = 2
        }
        i = i + 1
    }
    let result: NodeSumCarrier = NodeSumCarrier { payloads: alternatives.to_array(), words: words }
    records.sums.insert(ty.value as u64, result)
    return Fine(result)
}

private micro node_ordinal_owner(table: TypeTable, ty: TypeId, owner: TypeDeclId) -> bool {
    return type_table_kind_is_nominal(table, ty) && table.records⁅ty.value as usize⁆.declaration.value == owner.value
}

private micro node_variant_value(mut builder: X64ModuleBuilder, target: X64FunctionId, current: X64BlockId,
    records: NodeRecordLayouts, table: TypeTable, ty: TypeId, variant: TypeVariantId, operand: Option<NodeValue>
) -> Result<NodeValue, utf8> {
    if !node_ordinal_owner(table, ty, variant.declaration) { return Fail("different variant owner") }
    let index: usize = variant.index as usize
    let mut payload: Option<TypeId> = None
    let mut width: usize = 1
    if node_is_sum(records, table, ty) {
        let shape: NodeSumCarrier = match node_sum_carrier(records, table, ty) {
            case Fine(value): value
            case Fail(error): return Fail(error)
        }
        if index >= shape.payloads.length() { return Fail("missing sum alternative") }
        payload = shape.payloads⁅index⁆
        width = shape.words
    }
    else if index >= node_enum_size(records, table, ty) { return Fail("missing enum member") }
    if payload.is_some() != operand.is_some() { return Fail("wrong variant payload arity") }
    let tag: X64ValueId = match builder.integer_constant(target, current, variant.index as i64) {
        case Fine(value): value
        case Fail(error): return Fail(error)
    }
    if width == 1 { return Fine(NodeValue { ty: ty, words: [tag] }) }
    let word: X64ValueId = match operand {
        case Some(value):
            if value.words.length() != 1 || value.ty.value != payload.unwrap().value { return Fail("wrong variant payload identity") }
            value.words⁅0⁆
        case None:
            match builder.integer_constant(target, current, 0) {
                case Fine(zero): zero
                case Fail(error): return Fail(error)
            }
    }
    return Fine(NodeValue { ty: ty, words: [tag, word] })
}

micro node_variant_new(mut builder: X64ModuleBuilder, target: X64FunctionId, current: X64BlockId,
    records: NodeRecordLayouts, table: TypeTable, values: HashMap<u64, NodeValue>, ty: TypeId,
    variant: TypeVariantId, fields: [VariantFieldId], sources: [u32]
) -> Result<NodeValue, utf8> {
    if fields.length() != sources.length() || fields.length() > 1 { return Fail("unsupported variant initializer") }
    let mut operand: Option<NodeValue> = None
    if fields.length() == 1 {
        let field: VariantFieldId = fields⁅0⁆
        if field.declaration.value != variant.declaration.value || field.variant != variant.index || field.field != 0 {
            return Fail("different initializer field")
        }
        match node_value(values, sources⁅0⁆) {
            case Fine(value): operand = Some(value)
            case Fail(error): return Fail(error)
        }
    }
    return node_variant_value(builder, target, current, records, table, ty, variant, operand)
}

micro node_variant_test(mut builder: X64ModuleBuilder, target: X64FunctionId, current: X64BlockId,
    records: NodeRecordLayouts, table: TypeTable, ty: TypeId, input: NodeValue, variant: TypeVariantId
) -> Result<NodeValue, utf8> {
    if !x64_word_boolean(table, ty) || !node_ordinal_owner(table, input.ty, variant.declaration) { return Fail("invalid variant test identity") }
    let mut count: usize = node_enum_size(records, table, input.ty)
    let mut width: usize = 1
    if node_is_sum(records, table, input.ty) {
        let shape: NodeSumCarrier = match node_sum_carrier(records, table, input.ty) {
            case Fine(value): value
            case Fail(error): return Fail(error)
        }
        count = shape.payloads.length()
        width = shape.words
    }
    if variant.index as usize >= count || input.words.length() != width { return Fail("invalid variant test carrier") }
    let tag: X64ValueId = match builder.integer_constant(target, current, variant.index as i64) {
        case Fine(value): value
        case Fail(error): return Fail(error)
    }
    match builder.compare(target, current, Equal, I64, input.words⁅0⁆, tag) {
        case Fine(test): return Fine(NodeValue { ty: ty, words: [test] })
        case Fail(error): return Fail(error)
    }
}

micro node_variant_get(records: NodeRecordLayouts, table: TypeTable, input: NodeValue, ty: TypeId, field: VariantFieldId) -> Result<NodeValue, utf8> {
    if field.field != 0 || !node_ordinal_owner(table, input.ty, field.declaration) { return Fail("invalid variant field identity") }
    let shape: NodeSumCarrier = match node_sum_carrier(records, table, input.ty) {
        case Fine(value): value
        case Fail(error): return Fail(error)
    }
    if field.variant as usize >= shape.payloads.length() || shape.words != 2 || input.words.length() != shape.words {
        return Fail("invalid variant field carrier")
    }
    match shape.payloads⁅field.variant as usize⁆ {
        case Some(payload):
            if payload.value == ty.value { return Fine(NodeValue { ty: ty, words: [input.words⁅1⁆] }) }
        case None: ()
    }
    return Fail("wrong variant field type")
}
