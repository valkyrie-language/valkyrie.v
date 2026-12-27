namespace valkyrie.toolchain;

using valkyrie.toolchain;
using nyar.language.valkyrie.mir;
using nyar.language.valkyrie.type_table;
using nyar.emitter.native.x64.program;
using std.collection.{ArrayList, HashMap};
using std.types.{Result, Fine, Fail, Option, Some, None};

# A class payload is distinct from both its reference and a by-value record.
# This layout accepts contiguous full-width integers and raw data addresses.
micro node_class_fields(bindings: NodeRecordLayouts, table: TypeTable, ty: TypeId, owner: TypeDeclId) -> Result<[TypeId], utf8> {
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
        let closed: TypeTable = bindings.members.table
        if !node_data_pointer(closed, field, false).is_some() {
            match x64_word_domain(closed, field) {
                case Fine(domain):
                    if domain.width != 64 { return Fail("class field requires a different layout") }
                case Fail(_): return Fail("class field requires a different layout or lifetime")
            }
        }
        fields.push(field)
        i = i + 1
    }
    return Fine(fields.to_array())
}

micro node_class_new(mut builder: X64ModuleBuilder, target: X64FunctionId, current: X64BlockId,
    bindings: NodeRecordLayouts, table: TypeTable, values: HashMap<u64, NodeValue>, ty: TypeId, owner: TypeDeclId,
    ids: [TypeFieldId], sources: [u32]
) -> Result<NodeValue, utf8> {
    let fields: [TypeId] = match node_class_fields(bindings, table, ty, owner) {
        case Fine(found): found
        case Fail(error): return Fail(error)
    }
    if ids.length() != fields.length() || ids.length() != sources.length() { return Fail("incomplete class initializer") }
    # MIR verifies that every field is initialized exactly once. Only the
    # resulting address is published, after all initialization stores.
    let base: X64ValueId = match builder.stack_area(target, current, fields.length() as u32) {
        case Fine(value): value
        case Fail(error): return Fail(error)
    }
    let mut i: usize = 0
    while i < ids.length() {
        let field: TypeFieldId = ids⁅i⁆
        let source: NodeValue = match node_value(values, sources⁅i⁆) {
            case Fine(value): value
            case Fail(error): return Fail(error)
        }
        let index: usize = field.index as usize
        if field.declaration.value != owner.value || index >= fields.length() || fields⁅index⁆.value != source.ty.value
            || source.words.length() != 1 { return Fail("invalid class initializer field") }
        match builder.store(target, current, base, x64_word_offset(index).unwrap(), Mem64, source.words⁅0⁆) {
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
    let fields: [TypeId] = match node_class_fields(bindings, table, source.ty, field.declaration) {
        case Fine(found): found
        case Fail(error): return Fail(error)
    }
    let index: usize = field.index as usize
    if source.words.length() != 1 || index >= fields.length() || fields⁅index⁆.value != ty.value { return Fail("invalid class field access") }
    let offset: i32 = x64_word_offset(index).unwrap()
    let base: X64ValueId = source.words⁅0⁆
    match write {
        case Some(value):
            if value.ty.value != ty.value || value.words.length() != 1 { return Fail("invalid class field value") }
            match builder.store(target, current, base, offset, Mem64, value.words⁅0⁆) {
                case Fine(_): return Fine(value)
                case Fail(error): return Fail(error)
            }
        case None:
            match builder.load(target, current, base, offset, Mem64) {
                case Fine(word): return Fine(NodeValue { ty: ty, words: [word] })
                case Fail(error): return Fail(error)
            }
    }
}
