namespace valkyrie.toolchain;

using valkyrie.toolchain;
using nyar.{SessionOption};
using nyar.language.valkyrie.mir;
using nyar.language.valkyrie.type_table;
using nyar.emitter.native.x64.program;
using std.types.{Result, Fine, Fail, Option, Some, None};
using std.collection.{ArrayList, HashMap};

# A record copies references, never class payloads. Reference offsets remain
# visible to memory consumers even when a register carries a single word.
structure NodeRecordLayouts {
    layout_failure: ArrayList<SessionOption>
    declarations: HashMap<u64, MirTypeDecl>
    active: HashMap<u64, bool>
    computed: HashMap<u64, NodeRecord>
    sums: HashMap<u64, NodeSumCarrier>
    representations: NodeTypeHosts
    members: TypeMemberTypes
}

# All modules of a verified snapshot use the same linked TypeTable. Index
# declarations by their owner, but cache physical layouts by closed TypeId.
micro node_record_bindings(modules: [MirModule], representations: NodeTypeHosts) -> Result<NodeRecordLayouts, utf8> {
    if modules.length() == 0 { return Fail("missing linked type table") }
    let mut declarations: HashMap<u64, MirTypeDecl> = HashMap::new(0)
    let mut m: usize = 0
    while m < modules.length() {
        let module: MirModule = modules⁅m⁆
        if module.types.length() != module.type_present.length() { return Fail("missing record ownership") }
        let mut i: usize = 0
        while i < module.types.length() {
            if module.type_present⁅i⁆ {
                let item: MirTypeDecl = module.types⁅i⁆
                let old: Option<MirTypeDecl> = declarations.insert(item.declaration.value as u64, item)
                if old.is_some() { return Fail("ambiguous type declaration") }
            }
            i = i + 1
        }
        m = m + 1
    }
    let members: TypeMemberTypes = TypeMemberTypes::new(modules⁅0⁆.type_table)
    return Fine(NodeRecordLayouts { layout_failure: ArrayList::new(0), active: HashMap::new(0), declarations: declarations, computed: HashMap::new(0), sums: HashMap::new(0),
        representations: representations, members: members })
}

# A payload-free enum uses its declaration-local ordinal internally. This
# carrier grants neither an integer domain nor a foreign ABI to the type.
micro node_enum_size(records: NodeRecordLayouts, table: TypeTable, ty: TypeId) -> usize {
    let record: TypeRecord = match type_table_record(table, ty) {
        case Fine(value): value
        case Fail(_): return 0
    }
    if !type_table_kind_is_nominal(table, ty) || record.child_ids.length() != 0 { return 0 }
    match records.declarations.get(record.declaration.value as u64) {
        case None: return 0
        case Some(item):
            match item.kind {
                case Enum: return item.variants.length()
                else: return 0
            }
    }
}

micro node_word_result(records: NodeRecordLayouts, table: TypeTable, ty: TypeId) -> bool {
    if !type_table_is_closed(table, ty) { return false }
    return node_word_integer(table, ty) || x64_word_boolean(table, ty)
        || node_data_pointer(table, ty, false).is_some() || node_enum_size(records, table, ty) > 0
}

micro node_return_transport(records: NodeRecordLayouts, table: TypeTable, ty: TypeId) -> Result<X64InternalReturn, utf8> {
    if !type_table_is_closed(table, ty) { return Fail("open return type") }
    if type_table_is_unit(table, ty) { return x64_internal_return(0) }
    if node_function_value(table, ty) || node_utf8_span(table, ty) { return x64_internal_return(2) }
    if node_word_result(records, table, ty) { return x64_internal_return(1) }
    if type_table_is_class(table, ty) {
        match node_value_width(records, table, ty) {
            case Fine(width): return x64_internal_return(width)
            case Fail(error): return Fail(error)
        }
    }
    if !type_table_kind_is_nominal(table, ty) { return Fail("unsupported return layout") }
    if node_is_sum(records, table, ty) {
        match node_sum_carrier(records, table, ty) {
            case Fine(shape): return x64_internal_return(shape.words)
            case Fail(error): return Fail(error)
        }
    }
    let owner: TypeDeclId = table.records⁅ty.value as usize⁆.declaration
    match node_record_layout(records, table, ty, owner) {
        case Fine(record): return x64_internal_return(record.layout.words)
        case Fail(error): return Fail("unsupported return layout: " ++ error)
    }
}

structure NodeRecord {
    owner: TypeDeclId
    field_types: [TypeId]
    starts: [usize]
    aggregate: bool
    layout: X64WordRecord
}

structure NodeStorageLayout {
    owner: Option<TypeDeclId>
    memory: X64RecordLayout
}

micro node_storage_layout(records: NodeRecordLayouts, table: TypeTable, ty: TypeId) -> Result<NodeStorageLayout, utf8> {
    if !type_table_is_closed(table, ty) { return Fail("open storage type") }
    let mut owner: Option<TypeDeclId> = None
    if type_table_kind_is_nominal(table, ty) { owner = Some(table.records⁅ty.value as usize⁆.declaration) }
    # A selected representation takes precedence over the declared default.
    let mut selected: bool = false
    match records.representations.bindings.get(ty.value as u64) {
        case Some(choice):
            match choice {
                case ProvidedRepresentation { candidate }: selected = true
                else: ()
            }
        case None: ()
    }
    if !selected {
        let mut bits: usize = 0
        if type_table_is_class(table, ty) {
            match node_value_width(records, table, ty) {
                case Fine(width): if width != 1 { return Fail("invalid class reference representation") }
                case Fail(error): return Fail(error)
            }
            let origin: [u32] = [0_u32]
            return Fine(NodeStorageLayout {owner: owner, memory: X64RecordLayout {
                size: 8, alignment: 8, offsets: origin, reference_offsets: origin}})
        }
        if node_data_pointer(table, ty, false).is_some() || node_enum_size(records, table, ty) > 0 { bits = 64 }
        else if x64_word_boolean(table, ty) { bits = 1 }
        else {
            match x64_word_domain(table, ty) {
                case Fine(domain): bits = domain.width
                case Fail(_): ()
            }
        }
        if bits != 0 {
            let field: X64FieldLayout = match x64_scalar_storage(bits) {
                case Fine(value): value
                case Fail(error): return Fail(error)
            }
            return Fine(NodeStorageLayout { owner: owner, memory: X64RecordLayout {
                size: field.size, alignment: field.alignment, offsets: [], reference_offsets: [] } })
        }
    }
    if owner.is_none() { return Fail("unsupported storage type") }
    match node_record_layout(records, table, ty, owner.unwrap()) {
        case Fine(record):
            if record.aggregate { return Fail("nested record requires a typed storage layout") }
            return Fine(NodeStorageLayout { owner: Some(record.owner), memory: record.layout.memory })
        case Fail(error): return Fail(error)
    }
}

micro node_record_layout(bindings: NodeRecordLayouts, table: TypeTable, ty: TypeId, owner: TypeDeclId) -> Result<NodeRecord, utf8> {
    let record: TypeRecord = match type_table_record(table, ty) {
        case Fine(value): value
        case Fail(error): return Fail(error)
    }
    if !type_table_kind_is_nominal(table, ty) || record.declaration.value != owner.value || !type_table_is_closed(table, ty) {
        return Fail("missing closed record declaration")
    }
    let item: MirTypeDecl = match bindings.declarations.get(owner.value as u64) {
        case Some(found): found
        case None: return Fail("missing record declaration")
    }
    match bindings.computed.get(ty.value as u64) {
        case Some(existing): return Fine(existing)
        case None: ()
    }
    if bindings.active.length() >= 256 || bindings.active.insert(ty.value as u64, true).is_some() { return Fail("recursive or excessive value layout") }
    let result: Result<NodeRecord, utf8> = node_build_record(bindings, table, ty, record, item)
    bindings.active.remove(ty.value as u64)
    return result
}

private micro node_build_record(bindings: NodeRecordLayouts, table: TypeTable, ty: TypeId, record: TypeRecord, original: MirTypeDecl) -> Result<NodeRecord, utf8> {
    let mut item: MirTypeDecl = original
    let mut arguments: [u32] = record.child_ids
    match bindings.representations.bindings.get(ty.value as u64) {
        case Some(choice):
            match choice {
                case ProvidedRepresentation { candidate }:
                    match provider_representation_arguments(candidate, arguments) {
                        case Some(mapped): arguments = mapped
                        case None: return Fail("invalid representation type arguments")
                    }
                    match bindings.declarations.get(candidate.implementation.value as u64) {
                        case Some(found): item = found
                        case None: return Fail("missing selected type declaration")
                    }
                else: ()
            }
        case None: ()
    }
    match item.kind {
        case Structure: ()
        else: return Fail("expected value record")
    }
    let mut starts: ArrayList<usize> = ArrayList::new(item.fields.length() + 1)
    let mut aggregate: bool = false
    let mut widths: ArrayList<usize> = ArrayList::new(item.fields.length())
    let mut field_types: ArrayList<TypeId> = ArrayList::new(item.fields.length())
    let mut i: usize = 0
    while i < item.fields.length() {
        let field: TypeId = match bindings.members.field(item.declaration, arguments, item.fields⁅i⁆.ty) {
            case Some(closed): closed
            case None: return Fail("open record field")
        }
        starts.push(widths.length())
        field_types.push(field)
        let field_table: TypeTable = bindings.members.table
        if type_table_is_class(field_table, field) {
            match node_value_width(bindings, field_table, field) {
                case Fine(width): if width != 1 { return Fail("invalid reference field width") }
                case Fail(error): return Fail(error)
            }
            widths.push(64)
        }
        else if node_data_pointer(field_table, field, false).is_some() { widths.push(64) }
        else if node_enum_size(bindings, field_table, field) > 0 { widths.push(64) }
        else if x64_word_boolean(field_table, field) { widths.push(1) }
        else {
            match x64_word_domain(field_table, field) {
                case Fine(domain): widths.push(domain.width)
                case Fail(_):
                    # Embedded composite values retain their complete internal word
                    # sequence. They do not thereby acquire a raw C memory layout.
                    aggregate = true
                    let count: usize = match node_value_width(bindings, field_table, field) {
                        case Fine(value): value
                        case Fail(error): return Fail(error)
                    }
                    if count > 268435455 - widths.length() { return Fail("record width overflow") }
                    let mut part: usize = 0
                    while part < count {
                        widths.push(64)
                        part = part + 1
                    }
            }
        }
        i = i + 1
    }
    starts.push(widths.length())
    let layout: X64WordRecord = match x64_word_record(widths.to_array()) {
        case Fine(value): value
        case Fail(error): return Fail(error)
    }
    let mut refs: ArrayList<u32> = ArrayList::new(0)
    i = 0
    while i < field_types.length() {
        if type_table_is_class(bindings.members.table, field_types⁅i⁆) { refs.push(layout.memory.offsets⁅starts⁅i⁆⁆) }
        i = i + 1
    }
    let memory: X64RecordLayout = X64RecordLayout {size: layout.memory.size, alignment: layout.memory.alignment,
        offsets: layout.memory.offsets, reference_offsets: refs.to_array()}
    match x64_reference_map_valid(memory) {
        case Fine(_): ()
        case Fail(error): return Fail(error)
    }
    let result: NodeRecord = NodeRecord { starts: starts.to_array(), aggregate: aggregate, owner: item.declaration, field_types: field_types.to_array(),
        layout: X64WordRecord {fields: layout.fields, words: layout.words, memory: memory} }
    bindings.computed.insert(ty.value as u64, result)
    return Fine(result)
}

micro node_record_new(mut builder: X64ModuleBuilder, target: X64FunctionId, current: X64BlockId,
    bindings: NodeRecordLayouts, table: TypeTable, values: HashMap<u64, NodeValue>, ty: TypeId, owner: TypeDeclId,
    ids: [TypeFieldId], sources: [u32]
) -> Result<NodeValue, utf8> {
    let shape: NodeRecord = match node_record_layout(bindings, table, ty, owner) {
        case Fine(value): value
        case Fail(error): return Fail(error)
    }
    if shape.owner.value != owner.value { return Fail("fallback constructor unavailable for selected representation") }
    if ids.length() != shape.field_types.length() || sources.length() != ids.length() { return Fail("incomplete record initializer") }
    # Operand values are already evaluated. Reorder only the resulting SSA
    # references, never the source expressions that produced them.
    let mut assigned: HashMap<u64, NodeValue> = HashMap::new(ids.length())
    let mut i: usize = 0
    while i < ids.length() {
        let field: TypeFieldId = ids⁅i⁆
        let index: usize = field.index as usize
        if field.declaration.value != owner.value || index >= shape.field_types.length() { return Fail("invalid record field owner") }
        let source: NodeValue = match node_value(values, sources⁅i⁆) {
            case Fine(value): value
            case Fail(error): return Fail(error)
        }
        if shape.field_types⁅index⁆.value != source.ty.value || source.words.length() != shape.starts⁅index + 1⁆ - shape.starts⁅index⁆ { return Fail("record field type mismatch") }
        if assigned.insert(field.index as u64, source).is_some() { return Fail("duplicate record field") }
        i = i + 1
    }
    let mut ordered: ArrayList<X64ValueId> = ArrayList::new(ids.length())
    i = 0
    while i < ids.length() {
        match assigned.get(i as u64) {
            case Some(value):
                let mut part: usize = 0
                while part < value.words.length() {
                    ordered.push(value.words⁅part⁆)
                    part = part + 1
                }
            case None: return Fail("unassigned record field")
        }
        i = i + 1
    }
    match x64_pack_words(builder, target, current, shape.layout, ordered.to_array()) {
        case Fine(words): return Fine(NodeValue { ty: ty, words: words })
        case Fail(error): return Fail(error)
    }
}

micro node_record_get(mut builder: X64ModuleBuilder, target: X64FunctionId, current: X64BlockId,
    bindings: NodeRecordLayouts, table: TypeTable, source: NodeValue, field: TypeFieldId, ty: TypeId
) -> Result<NodeValue, utf8> {
    let shape: NodeRecord = match node_record_layout(bindings, table, source.ty, field.declaration) {
        case Fine(value): value
        case Fail(error): return Fail(error)
    }
    if shape.owner.value != field.declaration.value { return Fail("fallback field unavailable for selected representation") }
    let index: usize = field.index as usize
    if index >= shape.field_types.length() || shape.field_types⁅index⁆.value != ty.value { return Fail("record field type mismatch") }
    let mut start: usize = shape.starts⁅index⁆
    let end: usize = shape.starts⁅index + 1⁆
    let mut parts: ArrayList<X64ValueId> = ArrayList::new(end - start)
    while start < end {
        match x64_unpack_field(builder, target, current, shape.layout, source.words, start) {
            case Fine(word): parts.push(word)
            case Fail(error): return Fail(error)
        }
        start = start + 1
    }
    return Fine(NodeValue {ty: ty, words: parts.to_array()})
}
