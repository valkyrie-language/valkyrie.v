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
    alternatives: [[NodeVariantField]]
    words: usize
}

private structure NodeVariantField {
    ty: TypeId
    start: usize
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

# Even a field of an inactive variant contributes to the carrier width. A
# nested contract needs a linked choice; missing one cannot mean ordinary.
private micro node_sum_ordinary_field(records: NodeRecordLayouts, table: TypeTable, ty: TypeId) -> bool {
    if !type_table_kind_is_nominal(table, ty) { return true }
    let owner: TypeDeclId = table.records⁅ty.value as usize⁆.declaration
    return !records.representations.contracts.get(owner.value as u64).is_some()
}

private micro node_sum_scalar_field(records: NodeRecordLayouts, table: TypeTable, ty: TypeId) -> bool {
    return node_sum_ordinary_field(records, table, ty) && (node_word_integer(table, ty) || x64_word_boolean(table, ty))
}

private micro node_sum_field_width(records: NodeRecordLayouts, table: TypeTable, ty: TypeId) -> Result<usize, utf8> {
    if !node_sum_ordinary_field(records, table, ty) { return Fail("unsupported sum payload with representation contract") }
    if node_sum_scalar_field(records, table, ty) { return Fine(1) }
    if !type_table_kind_is_nominal(table, ty) { return Fail("unsupported sum payload carrier") }
    let owner: TypeDeclId = table.records⁅ty.value as usize⁆.declaration
    let record: NodeRecord = match node_record_layout(records, table, ty, owner) {
        case Fine(value): value
        case Fail(error): return Fail("unsupported sum payload carrier: " ++ error)
    }
    let closed: TypeTable = records.members.table
    let mut i: usize = 0
    while i < record.field_types.length() {
        if !node_sum_scalar_field(records, closed, record.field_types⁅i⁆) { return Fail("unsupported sum record field carrier") }
        i = i + 1
    }
    return Fine(record.layout.words)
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
    let mut alternatives: ArrayList<[NodeVariantField]> = ArrayList::new(item.variant_decls.length())
    let mut i: usize = 0
    while i < item.variant_decls.length() {
        let member: MirVariantDecl = item.variant_decls⁅i⁆
        if member.field_types.length() != member.fields.length() { return Fail("invalid sum payload declaration") }
        let mut fields: ArrayList<NodeVariantField> = ArrayList::new(member.fields.length())
        let mut end: usize = 1
        let mut j: usize = 0
        while j < member.field_types.length() {
            let field: TypeId = match records.members.field(record.declaration, record.child_ids, member.field_types⁅j⁆) {
                case Some(value): value
                case None: return Fail("open sum payload")
            }
            let closed: TypeTable = records.members.table
            let width: usize = match node_sum_field_width(records, closed, field) {
                case Fine(value): value
                case Fail(error): return Fail(error)
            }
            let next: usize = end + width
            if next <= end { return Fail("sum payload word span overflow") }
            match x64_word_offset(next - 1) {
                case Fine(_): ()
                case Fail(error): return Fail(error)
            }
            fields.push(NodeVariantField { ty: field, start: end, words: width })
            end = next
            j = j + 1
        }
        alternatives.push(fields.to_array())
        if end > words { words = end }
        i = i + 1
    }
    let result: NodeSumCarrier = NodeSumCarrier { alternatives: alternatives.to_array(), words: words }
    records.sums.insert(ty.value as u64, result)
    return Fine(result)
}

private micro node_ordinal_owner(table: TypeTable, ty: TypeId, owner: TypeDeclId) -> bool {
    return type_table_kind_is_nominal(table, ty) && table.records⁅ty.value as usize⁆.declaration.value == owner.value
}

micro node_variant_new(mut builder: X64ModuleBuilder, target: X64FunctionId, current: X64BlockId,
    records: NodeRecordLayouts, table: TypeTable, values: HashMap<u64, NodeValue>, ty: TypeId,
    variant: TypeVariantId, fields: [VariantFieldId], sources: [u32]
) -> Result<NodeValue, utf8> {
    if !node_ordinal_owner(table, ty, variant.declaration) { return Fail("different variant owner") }
    let index: usize = variant.index as usize
    let mut payload: [NodeVariantField] = []
    let mut width: usize = 1
    if node_is_sum(records, table, ty) {
        let shape: NodeSumCarrier = match node_sum_carrier(records, table, ty) {
            case Fine(value): value
            case Fail(error): return Fail(error)
        }
        if index >= shape.alternatives.length() { return Fail("missing sum alternative") }
        payload = shape.alternatives⁅index⁆
        width = shape.words
    }
    else if index >= node_enum_size(records, table, ty) { return Fail("missing enum member") }
    if fields.length() != sources.length() || fields.length() != payload.length() { return Fail("wrong variant payload arity") }
    # Operand expressions already ran in MIR order. Only rearrange their words.
    let mut assigned: HashMap<u64, NodeValue> = HashMap::new(fields.length())
    let mut i: usize = 0
    while i < fields.length() {
        let field: VariantFieldId = fields⁅i⁆
        let slot: usize = field.field as usize
        if field.declaration.value != variant.declaration.value || field.variant != variant.index || slot >= payload.length() {
            return Fail("different initializer field")
        }
        let operand: NodeValue = match node_value(values, sources⁅i⁆) {
            case Fine(value): value
            case Fail(error): return Fail(error)
        }
        let span: NodeVariantField = payload⁅slot⁆
        if operand.ty.value != span.ty.value || operand.words.length() != span.words { return Fail("wrong variant payload identity or width") }
        if assigned.insert(field.field as u64, operand).is_some() { return Fail("duplicate variant initializer field") }
        i = i + 1
    }
    let tag: X64ValueId = match builder.integer_constant(target, current, variant.index as i64) {
        case Fine(value): value
        case Fail(error): return Fail(error)
    }
    if width == 1 { return Fine(NodeValue { ty: ty, words: [tag] }) }
    let mut words: ArrayList<X64ValueId> = ArrayList::new(width)
    words.push(tag)
    i = 0
    while i < payload.length() {
        let operand: NodeValue = match assigned.get(i as u64) {
            case Some(value): value
            case None: return Fail("unassigned variant field")
        }
        if words.length() != payload⁅i⁆.start { return Fail("invalid variant initializer span") }
        let mut j: usize = 0
        while j < operand.words.length() {
            words.push(operand.words⁅j⁆)
            j = j + 1
        }
        i = i + 1
    }
    if words.length() > width { return Fail("variant initializer exceeds carrier") }
    if words.length() < width {
        let zero: X64ValueId = match builder.integer_constant(target, current, 0) {
            case Fine(value): value
            case Fail(error): return Fail(error)
        }
        while words.length() < width { words.push(zero) }
    }
    return Fine(NodeValue { ty: ty, words: words.to_array() })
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
        count = shape.alternatives.length()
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
    if !node_ordinal_owner(table, input.ty, field.declaration) { return Fail("invalid variant field identity") }
    let shape: NodeSumCarrier = match node_sum_carrier(records, table, input.ty) {
        case Fine(value): value
        case Fail(error): return Fail(error)
    }
    let variant: usize = field.variant as usize
    if variant >= shape.alternatives.length() || input.words.length() != shape.words {
        return Fail("invalid variant field carrier")
    }
    let fields: [NodeVariantField] = shape.alternatives⁅variant⁆
    let index: usize = field.field as usize
    if index >= fields.length() { return Fail("missing variant field") }
    let span: NodeVariantField = fields⁅index⁆
    if span.ty.value != ty.value { return Fail("wrong variant field type") }
    if span.words == 1 { return Fine(NodeValue { ty: ty, words: [input.words⁅span.start⁆] }) }
    let mut words: ArrayList<X64ValueId> = ArrayList::new(span.words)
    let mut i: usize = 0
    while i < span.words {
        words.push(input.words⁅span.start + i⁆)
        i = i + 1
    }
    return Fine(NodeValue { ty: ty, words: words.to_array() })
}
