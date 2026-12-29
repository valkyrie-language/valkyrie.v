namespace valkyrie.toolchain;

using valkyrie.toolchain;
using nyar.language.valkyrie.mir;
using nyar.language.valkyrie.type_table;
using nyar.emitter.native.x64.program;
using std.collection.{ArrayList, HashMap};
using std.types.{Result, Fine, Fail, Option, Some, None};

# A class payload is distinct from both its reference and a by-value record.
# Each admitted field uses one existing internal word carrier.
micro node_class_fields(bindings: NodeRecordLayouts, table: TypeTable, ty: TypeId, owner: TypeDeclId) -> Result<[TypeId], utf8> {
    let fields: [TypeId] = match node_class_member_types(bindings, table, ty, owner) {
        case Fine(found): found
        case Fail(error): return Fail(error)
    }
    let mut i: usize = 0
    while i < fields.length() {
        let field: TypeId = fields⁅i⁆
        match node_frame_field(bindings, field) {
            case Fine(_): ()
            case Fail(error): return Fail(error)
        }
        i = i + 1
    }
    return Fine(fields)
}

micro node_class_member_types(bindings: NodeRecordLayouts, table: TypeTable, ty: TypeId, owner: TypeDeclId) -> Result<[TypeId], utf8> {
    if !type_table_is_class(table, ty) || !type_table_is_closed(table, ty) { return Fail("expected closed class") }
    let record: TypeRecord = table.records⁅ty.value as usize⁆
    if record.declaration.value != owner.value { return Fail("different class field owner") }
    match bindings.representations.bindings.get(ty.value as u64) {
        case Some(choice):
            match choice {
                case ProvidedRepresentation { candidate }: return Fail("class payload representation is supplied by provider")
                else: ()
            }
        case None: ()
    }
    let item: MirTypeDecl = match bindings.declarations.get(owner.value as u64) {
        case Some(found): found
        case None: return Fail("missing class declaration")
    }
    match item.kind {
        case Class: ()
        else: return Fail("expected class declaration")
    }
    if item.fields.length() == 0 { return Fail("empty class payload is unsupported") }
    match x64_word_offset(item.fields.length() - 1) {
        case Fine(_): ()
        case Fail(error): return Fail(error)
    }
    let mut fields: ArrayList<TypeId> = ArrayList::new(item.fields.length())
    let mut i: usize = 0
    while i < item.fields.length() {
        let field: TypeId = match bindings.members.field(owner, record.child_ids, item.fields⁅i⁆.ty) {
            case Some(closed): closed
            case None: return Fail("open class field")
        }
        fields.push(field)
        i = i + 1
    }
    return Fine(fields.to_array())
}

private micro node_frame_field(bindings: NodeRecordLayouts, field: TypeId) -> Result<bool, utf8> {
    let closed: TypeTable = bindings.members.table
    if !node_data_pointer(closed, field, false).is_some() && node_enum_size(bindings, closed, field) == 0 {
        match x64_word_domain(closed, field) {
            case Fine(domain):
                if domain.width != 64 { return Fail("class field requires a different layout") }
            case Fail(_): return Fail("class field requires a different layout or lifetime")
        }
    }
    return Fine(true)
}

structure NodeClassLayout {
    fields: [TypeId]
    starts: [usize]
    words: usize
}

# One closed layout for frame and callback allocations. A nested class
# contributes its reference, never a recursive copy of its payload.
micro node_class_layout(bindings: NodeRecordLayouts, table: TypeTable, ty: TypeId, owner: TypeDeclId) -> Result<NodeClassLayout, utf8> {
    let fields: [TypeId] = match node_class_member_types(bindings, table, ty, owner) {
        case Fine(found): found
        case Fail(error): return Fail(error)
    }
    let mut starts: ArrayList<usize> = ArrayList::new(fields.length())
    let mut words: usize = 0
    let mut i: usize = 0
    while i < fields.length() {
        starts.push(words)
        let width: usize = match node_value_width(bindings, bindings.members.table, fields⁅i⁆) {
            case Fine(value): value
            case Fail(error): return Fail(error)
        }
        if width > 268435455 - words { return Fail("class payload too large") }
        words = words + width
        i = i + 1
    }
    if words == 0 { return Fail("missing class payload") }
    return Fine(NodeClassLayout {fields: fields, starts: starts.to_array(), words: words})
}

private micro node_class_store(mut builder: X64ModuleBuilder, target: X64FunctionId, current: X64BlockId,
    base: X64ValueId, shape: NodeClassLayout, index: usize, source: NodeValue
) -> Result<NodeValue, utf8> {
    let start: usize = shape.starts⁅index⁆
    let mut end: usize = shape.words
    if index + 1 < shape.fields.length() { end = shape.starts⁅index + 1⁆ }
    if source.ty.value != shape.fields⁅index⁆.value || source.words.length() != end - start { return Fail("invalid class field value") }
    let mut i: usize = start
    while i < end {
        match builder.store(target, current, base, x64_word_offset(i).unwrap(), Mem64, source.words⁅i - start⁆) {
            case Fine(_): ()
            case Fail(error): return Fail(error)
        }
        i = i + 1
    }
    return Fine(source)
}

micro node_class_new(mut builder: X64ModuleBuilder, mut active: NodeActivation, frame_local: bool,
    bindings: NodeRecordLayouts, table: TypeTable, values: HashMap<u64, NodeValue>, ty: TypeId, owner: TypeDeclId,
    ids: [TypeFieldId], sources: [u32]
) -> Result<NodeValue, utf8> {
    let shape: NodeClassLayout = match node_class_layout(bindings, table, ty, owner) {
        case Fine(found): found
        case Fail(error): return Fail(error)
    }
    if ids.length() != shape.fields.length() || ids.length() != sources.length() { return Fail("incomplete class initializer") }
    let mut address: Option<X64ValueId> = None
    let mut use_stack: bool = false
    if frame_local {
        match node_class_fields(bindings, table, ty, owner) {
            case Fine(_): use_stack = true
            case Fail(_): ()
        }
    }
    if use_stack {
        match builder.stack_area(active.function, active.current, shape.words as u32) {
            case Fine(value): address = Some(value)
            case Fail(error): return Fail(error)
        }
    }
    else {
        match active.reserve(builder, shape.words) {
            case Fine(value): address = Some(value)
            case Fail(error): return Fail(error)
        }
    }
    # MIR has checked the complete, unique set of field identities. Publish
    # the reference only after writing every word of every initializer.
    let base: X64ValueId = address.unwrap()
    let mut i: usize = 0
    while i < ids.length() {
        let field: TypeFieldId = ids⁅i⁆
        let source: NodeValue = match node_value(values, sources⁅i⁆) {
            case Fine(value): value
            case Fail(error): return Fail(error)
        }
        let index: usize = field.index as usize
        if field.declaration.value != owner.value || index >= shape.fields.length() { return Fail("invalid class initializer field") }
        match node_class_store(builder, active.function, active.current, base, shape, index, source) {
            case Fine(_): ()
            case Fail(error): return Fail(error)
        }
        i = i + 1
    }
    return Fine(NodeValue { ty: ty, words: [base] })
}

micro node_class_access(mut builder: X64ModuleBuilder, target: X64FunctionId, current: X64BlockId,
    bindings: NodeRecordLayouts, table: TypeTable, source: NodeValue, field: TypeFieldId, ty: TypeId, write: Option<NodeValue>
) -> Result<NodeValue, utf8> {
    let shape: NodeClassLayout = match node_class_layout(bindings, table, source.ty, field.declaration) {
        case Fine(found): found
        case Fail(error): return Fail(error)
    }
    let index: usize = field.index as usize
    if source.words.length() != 1 || index >= shape.fields.length() || shape.fields⁅index⁆.value != ty.value { return Fail("invalid class field access") }
    let base: X64ValueId = source.words⁅0⁆
    if write.is_some() { return node_class_store(builder, target, current, base, shape, index, write.unwrap()) }
    let mut i: usize = shape.starts⁅index⁆
    let mut end: usize = shape.words
    if index + 1 < shape.fields.length() { end = shape.starts⁅index + 1⁆ }
    let mut words: ArrayList<X64ValueId> = ArrayList::new(end - i)
    while i < end {
        match builder.load(target, current, base, x64_word_offset(i).unwrap(), Mem64) {
            case Fine(word): words.push(word)
            case Fail(error): return Fail(error)
        }
        i = i + 1
    }
    return Fine(NodeValue {ty: ty, words: words.to_array()})
}
