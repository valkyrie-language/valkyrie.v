namespace valkyrie.toolchain;

using valkyrie.toolchain;
using nyar.language.valkyrie.mir;
using nyar.language.valkyrie.type_table;
using nyar.emitter.native.x64.program;
using std.types.{Result, Fine, Fail, Option, Some, None};
using std.collection.{ArrayList, HashMap};

# Only value records with a fully known scalar layout are copied into words.
# Class identity, managed fields and unresolved substitutions need a provider.
class NodeRecordBinding {
    table: TypeTable
    item: MirTypeDecl
    computed: Option<NodeRecord>
}

# The index is private to a single verified snapshot. It only computes the
# physical layout of declarations reached from projected code.
micro node_record_bindings(modules: [MirModule]) -> Result<HashMap<u64, NodeRecordBinding>, utf8> {
    let mut declarations: HashMap<u64, NodeRecordBinding> = HashMap::new(0)
    let mut m: usize = 0
    while m < modules.length() {
        let module: MirModule = modules⁅m⁆
        if module.types.length() != module.type_present.length() { return Fail("missing record ownership") }
        let mut i: usize = 0
        while i < module.types.length() {
            if module.type_present⁅i⁆ {
                let item: MirTypeDecl = module.types⁅i⁆
                let binding: NodeRecordBinding = NodeRecordBinding { table: module.type_table, item: item, computed: None }
                let old: Option<NodeRecordBinding> = declarations.insert(item.declaration.value as u64, binding)
                if old.is_some() { return Fail("ambiguous type declaration") }
            }
            i = i + 1
        }
        m = m + 1
    }
    return Fine(declarations)
}

structure NodeRecord {
    fields: [X64Scalar]
    declarations: [MirField]
    layout: X64RecordLayout
}

micro node_record_layout(bindings: HashMap<u64, NodeRecordBinding>, source: TypeTable, ty: TypeId, owner: TypeDeclId) -> Result<NodeRecord, utf8> {
    let record: TypeRecord = match type_table_record(source, ty) {
        case Fine(value): value
        case Fail(error): return Fail(error)
    }
    if !type_table_kind_is_nominal(source, ty) || record.declaration.value != owner.value || record.child_ids.length() != 0 {
        return Fail("missing closed record declaration")
    }
    let binding: NodeRecordBinding = match bindings.get(owner.value as u64) {
        case Some(found): found
        case None: return Fail("missing record declaration")
    }
    match binding.computed {
        case Some(existing): return Fine(existing)
        case None: ()
    }
    let table: TypeTable = binding.table
    let item: MirTypeDecl = binding.item
    match item.kind {
        case Structure: ()
        else: return Fail("expected value record")
    }
    let mut scalars: ArrayList<X64Scalar> = ArrayList::new(item.fields.length())
    let mut fields: ArrayList<X64FieldLayout> = ArrayList::new(item.fields.length())
    let mut i: usize = 0
    while i < item.fields.length() {
        let field: TypeId = item.fields⁅i⁆.ty
        if !type_table_is_closed(table, field) { return Fail("invalid scalar field") }
        if node_i64_carrier(table, field) {
            scalars.push(I64)
            fields.push(X64FieldLayout { size: 8, alignment: 8, managed: false })
        }
        else if type_table_is_bool(table, field) {
            scalars.push(Bool)
            fields.push(X64FieldLayout { size: 1, alignment: 1, managed: false })
        }
        else { return Fail("unsupported field layout") }
        i = i + 1
    }
    let layout: X64RecordLayout = match x64_layout_record(fields.to_array()) {
        case Fine(value): value
        case Fail(error): return Fail(error)
    }
    if layout.size == 0 || layout.size > 4088 { return Fail("record does not fit an x64 stack area") }
    let result: NodeRecord = NodeRecord { fields: scalars.to_array(), declarations: item.fields, layout: layout }
    binding.computed = Some(result)
    return Fine(result)
}

micro node_record_new(mut builder: X64ModuleBuilder, target: X64FunctionId, current: X64BlockId,
    bindings: HashMap<u64, NodeRecordBinding>, table: TypeTable, values: HashMap<u64, NodeValue>, ty: TypeId, owner: TypeDeclId,
    ids: [TypeFieldId], sources: [u32]
) -> Result<NodeValue, utf8> {
    let shape: NodeRecord = match node_record_layout(bindings, table, ty, owner) {
        case Fine(value): value
        case Fail(error): return Fail(error)
    }
    if ids.length() != shape.fields.length() || sources.length() != ids.length() { return Fail("incomplete record initializer") }
    let width: usize = ((shape.layout.size as usize) + 7) / 8
    let base: X64ValueId = match builder.stack_area(target, current, width as u32) {
        case Fine(value): value
        case Fail(error): return Fail(error)
    }
    # Define padding bytes before copying the completed value, including tail padding.
    let zero: X64ValueId = match builder.integer_constant(target, current, 0) {
        case Fine(value): value
        case Fail(error): return Fail(error)
    }
    let mut i: usize = 0
    while i < width {
        let displacement: i32 = match x64_word_offset(i) {
            case Fine(value): value
            case Fail(error): return Fail(error)
        }
        match builder.store(target, current, base, displacement, I64, zero) {
            case Fine(_): ()
            case Fail(error): return Fail(error)
        }
        i = i + 1
    }
    let mut seen: HashMap<u64, bool> = HashMap::new(ids.length())
    i = 0
    while i < ids.length() {
        let field: TypeFieldId = ids⁅i⁆
        let index: usize = field.index as usize
        if field.declaration.value != owner.value || index >= shape.fields.length() { return Fail("invalid record field owner") }
        if seen.insert(field.index as u64, true).is_some() { return Fail("duplicate record field") }
        let source: NodeValue = match node_value(values, sources⁅i⁆) {
            case Fine(value): value
            case Fail(error): return Fail(error)
        }
        if shape.declarations⁅index⁆.ty.value != source.ty.value || source.words.length() != 1 { return Fail("record field type mismatch") }
        let scalar: X64Scalar = shape.fields⁅index⁆
        match builder.store(target, current, base, shape.layout.offsets⁅index⁆ as i32, scalar, source.words⁅0⁆) {
            case Fine(_): ()
            case Fail(error): return Fail(error)
        }
        i = i + 1
    }
    let mut words: ArrayList<X64ValueId> = ArrayList::new(width)
    i = 0
    while i < width {
        let offset: i32 = match x64_word_offset(i) {
            case Fine(value): value
            case Fail(error): return Fail(error)
        }
        let word: X64ValueId = match builder.load(target, current, base, offset, I64) {
            case Fine(value): value
            case Fail(error): return Fail(error)
        }
        words.push(word)
        i = i + 1
    }
    return Fine(NodeValue { ty: ty, words: words.to_array() })
}

micro node_record_get(mut builder: X64ModuleBuilder, target: X64FunctionId, current: X64BlockId,
    bindings: HashMap<u64, NodeRecordBinding>, table: TypeTable, source: NodeValue, field: TypeFieldId, ty: TypeId
) -> Result<NodeValue, utf8> {
    let shape: NodeRecord = match node_record_layout(bindings, table, source.ty, field.declaration) {
        case Fine(value): value
        case Fail(error): return Fail(error)
    }
    let index: usize = field.index as usize
    if index >= shape.fields.length() || shape.declarations⁅index⁆.ty.value != ty.value { return Fail("record field type mismatch") }
    let offset: usize = shape.layout.offsets⁅index⁆ as usize
    if offset / 8 >= source.words.length() { return Fail("missing record field storage") }
    let word: X64ValueId = source.words⁅offset / 8⁆
    if node_i64_carrier(table, ty) { return Fine(NodeValue { ty: ty, words: [word] }) }
    let shift: X64ValueId = match builder.integer_constant(target, current, ((offset % 8) * 8) as i64) {
        case Fine(value): value
        case Fail(error): return Fail(error)
    }
    let shifted: X64ValueId = match builder.integer_binary(target, current, ShiftRightUnsigned, I64, word, shift, Wrap) {
        case Fine(value): value
        case Fail(error): return Fail(error)
    }
    let mask: X64ValueId = match builder.integer_constant(target, current, 255) {
        case Fine(value): value
        case Fail(error): return Fail(error)
    }
    let flag: X64ValueId = match builder.integer_binary(target, current, BitAnd, I64, shifted, mask, Wrap) {
        case Fine(value): value
        case Fail(error): return Fail(error)
    }
    return Fine(NodeValue { ty: ty, words: [flag] })
}
