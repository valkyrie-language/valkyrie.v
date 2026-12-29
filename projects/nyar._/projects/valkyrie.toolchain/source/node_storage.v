namespace valkyrie.toolchain;

using valkyrie.toolchain;
using nyar.language.valkyrie.type_table;
using nyar.emitter.native.x64.program;
using std.collection.{ArrayList};
using std.types.{Result, Fine, Fail, Option, Some, None};

# A path is a conjunction of enclosing variant tests, from outer to inner.
# Only roots without a test belong in the unconditional reference map.
structure NodeStorageTest {
    offset: u32
    ordinal: usize
}

structure NodeStorageRoot {
    offset: u32
    path: [NodeStorageTest]
}

structure NodeStorageLayout {
    owner: Option<TypeDeclId>
    memory: X64RecordLayout
    conditional: [NodeStorageRoot]
}

# Flatten physical fields only after the target has aligned each whole child.
# For sums all alternatives start after an aligned ordinal. Payload offsets
# overlap across variants; their references retain the enclosing guard.
private micro node_append_storage_roots(mut roots: ArrayList<NodeStorageRoot>, child: NodeStorageLayout,
    base: u32, branch: Option<usize>) -> unit {
    let mut i: usize = 0
    if branch.is_some() {
        let guard: [NodeStorageTest] = [NodeStorageTest {offset: 0, ordinal: branch.unwrap()}]
        while i < child.memory.reference_offsets.length() {
            roots.push(NodeStorageRoot {offset: base + child.memory.reference_offsets⁅i⁆, path: guard})
            i = i + 1
        }
    }
    i = 0
    while i < child.conditional.length() {
        let root: NodeStorageRoot = child.conditional⁅i⁆
        let mut path: ArrayList<NodeStorageTest> = ArrayList::new(root.path.length() + 1)
        if branch.is_some() { path.push(NodeStorageTest {offset: 0, ordinal: branch.unwrap()}) }
        let mut j: usize = 0
        while j < root.path.length() {
            let test: NodeStorageTest = root.path⁅j⁆
            path.push(NodeStorageTest {offset: base + test.offset, ordinal: test.ordinal})
            j = j + 1
        }
        roots.push(NodeStorageRoot {offset: base + root.offset, path: path.to_array()})
        i = i + 1
    }
}

private micro node_storage_product(records: NodeRecordLayouts, table: TypeTable, owner: Option<TypeDeclId>,
    fields: [TypeId], depth: usize) -> Result<NodeStorageLayout, utf8> {
    if fields.length() == 0 { return Fail("empty storage product") }
    let mut children: ArrayList<NodeStorageLayout> = ArrayList::new(fields.length())
    let mut parts: ArrayList<X64FieldLayout> = ArrayList::new(fields.length())
    let mut i: usize = 0
    while i < fields.length() {
        let child: NodeStorageLayout = match node_storage_child(records, table, fields⁅i⁆, depth + 1) {
            case Fine(value): value
            case Fail(error): return Fail(error)
        }
        children.push(child)
        parts.push(X64FieldLayout {size: child.memory.size, alignment: child.memory.alignment, managed: false})
        i = i + 1
    }
    let area: X64RecordLayout = match x64_layout_record(parts.to_array()) {
        case Fine(value): value
        case Fail(error): return Fail(error)
    }
    let mut offsets: ArrayList<u32> = ArrayList::new(fields.length())
    let mut refs: ArrayList<u32> = ArrayList::new(0)
    let mut roots: ArrayList<NodeStorageRoot> = ArrayList::new(0)
    i = 0
    while i < children.length() {
        let base: u32 = area.offsets⁅i⁆
        let child: NodeStorageLayout = children⁅i⁆
        let mut j: usize = 0
        if child.memory.offsets.length() == 0 { offsets.push(base) }
        while j < child.memory.offsets.length() {
            offsets.push(base + child.memory.offsets⁅j⁆)
            j = j + 1
        }
        j = 0
        while j < child.memory.reference_offsets.length() {
            refs.push(base + child.memory.reference_offsets⁅j⁆)
            j = j + 1
        }
        node_append_storage_roots(roots, child, base, None)
        i = i + 1
    }
    let memory: X64RecordLayout = X64RecordLayout {size: area.size, alignment: area.alignment,
        offsets: offsets.to_array(), reference_offsets: refs.to_array()}
    match x64_reference_map_valid(memory) {
        case Fine(_): return Fine(NodeStorageLayout {owner: owner, memory: memory, conditional: roots.to_array()})
        case Fail(error): return Fail(error)
    }
}

private micro node_storage_sum(records: NodeRecordLayouts, table: TypeTable, ty: TypeId,
    owner: Option<TypeDeclId>, depth: usize) -> Result<NodeStorageLayout, utf8> {
    if !type_table_is_closed(table, ty) { return Fail("open storage type") }
    match records.representations.bindings.get(ty.value as u64) {
        case Some(choice):
            match choice {
                case ProvidedRepresentation { candidate }: return Fail("unsupported substituted sum storage")
                else: ()
            }
        case None: ()
    }
    let shape: NodeSumCarrier = match node_sum_carrier(records, table, ty) {
        case Fine(value): value
        case Fail(error): return Fail(error)
    }
    if shape.words == 0 || shape.words > 268435455 { return Fail("sum storage overflow") }
    let mut offsets: ArrayList<u32> = ArrayList::new(shape.words)
    let mut i: usize = 0
    while i < shape.words {
        offsets.push((i * 8) as u32)
        i = i + 1
    }
    let mut roots: ArrayList<NodeStorageRoot> = ArrayList::new(0)
    let closed: TypeTable = records.members.table
    i = 0
    while i < shape.alternatives.length() {
        let fields: [NodeVariantField] = shape.alternatives⁅i⁆
        let mut j: usize = 0
        while j < fields.length() {
            let field: NodeVariantField = fields⁅j⁆
            if field.start + field.words > shape.words { return Fail("sum payload exceeds carrier") }
            let child: NodeStorageLayout = match node_storage_child(records, closed, field.ty, depth + 1) {
                case Fine(value): value
                case Fail(error): return Fail(error)
            }
            if child.memory.alignment > 8 || child.memory.size > (field.words * 8) as u32 {
                return Fail("sum payload storage exceeds carrier slot")
            }
            let base: u32 = (field.start * 8) as u32
            node_append_storage_roots(roots, child, base, Some(i))
            j = j + 1
        }
        i = i + 1
    }
    let memory: X64RecordLayout = X64RecordLayout {size: (shape.words * 8) as u32, alignment: 8, offsets: offsets.to_array(), reference_offsets: []}
    return Fine(NodeStorageLayout {owner: owner, memory: memory, conditional: roots.to_array()})
}

micro node_storage_layout(records: NodeRecordLayouts, table: TypeTable, ty: TypeId) -> Result<NodeStorageLayout, utf8> {
    return node_storage_child(records, table, ty, 0)
}

private micro node_storage_child(records: NodeRecordLayouts, table: TypeTable, ty: TypeId, depth: usize) -> Result<NodeStorageLayout, utf8> {
    if depth >= 256 { return Fail("excessive storage nesting") }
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
        if node_utf8_span(table, ty) {
            # Borrowed UTF-8 span: data address and byte length, neither an owned reference.
            let bytes: X64FieldLayout = X64FieldLayout {size: 8, alignment: 8, managed: false}
            let length: X64FieldLayout = X64FieldLayout {size: 8, alignment: 8, managed: false}
            match x64_layout_record([bytes, length]) {
                case Fine(memory): return Fine(NodeStorageLayout {owner: None, memory: memory, conditional: []})
                case Fail(error): return Fail(error)
            }
        }
        if type_table_function(table, ty).is_some() {
            # Only the environment is a reference. The code address never is.
            let code: X64FieldLayout = X64FieldLayout {size: 8, alignment: 8, managed: false}
            let env: X64FieldLayout = X64FieldLayout {size: 8, alignment: 8, managed: true}
            match x64_layout_record([code, env]) {
                case Fine(memory): return Fine(NodeStorageLayout {owner: None, memory: memory, conditional: []})
                case Fail(error): return Fail(error)
            }
        }
        let item: TypeRecord = table.records⁅ty.value as usize⁆
        match item.kind {
            case Tuple:
                let mut fields: ArrayList<TypeId> = ArrayList::new(item.child_ids.length())
                let mut i: usize = 0
                while i < item.child_ids.length() {
                    fields.push(TypeId {value: item.child_ids⁅i⁆})
                    i = i + 1
                }
                return node_storage_product(records, table, None, fields.to_array(), depth)
            else: ()
        }
        if node_is_sum(records, table, ty) { return node_storage_sum(records, table, ty, owner, depth) }
        let mut bits: usize = 0
        if type_table_is_class(table, ty) {
            match node_value_width(records, table, ty) {
                case Fine(width): if width != 1 { return Fail("invalid class reference representation") }
                case Fail(error): return Fail(error)
            }
            let origin: [u32] = [0_u32]
            return Fine(NodeStorageLayout {owner: owner, conditional: [], memory: X64RecordLayout {
                size: 8, alignment: 8, offsets: origin, reference_offsets: origin}})
        }
        if node_data_pointer(table, ty, false).is_some() || node_enum_size(records, table, ty) > 0 { bits = 64 }
        else if x64_word_boolean(table, ty) { bits = 1 }
        else if node_character(table, ty) { bits = 32 }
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
            return Fine(NodeStorageLayout { owner: owner, conditional: [], memory: X64RecordLayout {
                size: field.size, alignment: field.alignment, offsets: [], reference_offsets: [] } })
        }
    }
    if owner.is_none() { return Fail("unsupported storage type") }
    match node_record_layout(records, table, ty, owner.unwrap()) {
        case Fine(record):
            if record.aggregate { return node_storage_product(records, records.members.table, Some(record.owner), record.field_types, depth) }
            return Fine(NodeStorageLayout { owner: Some(record.owner), memory: record.layout.memory, conditional: [] })
        case Fail(error): return Fail(error)
    }
}

# Byte displacement of each record field in the physical storage product.
micro node_storage_record_offsets(records: NodeRecordLayouts, fields: [TypeId]) -> Result<[u32], utf8> {
    if fields.length() == 0 { return Fail("empty storage product") }
    let table: TypeTable = records.members.table
    let mut parts: ArrayList<X64FieldLayout> = ArrayList::new(fields.length())
    let mut i: usize = 0
    while i < fields.length() {
        let child: NodeStorageLayout = match node_storage_child(records, table, fields⁅i⁆, 0) {
            case Fine(value): value
            case Fail(error): return Fail(error)
        }
        parts.push(X64FieldLayout {size: child.memory.size, alignment: child.memory.alignment, managed: false})
        i = i + 1
    }
    match x64_layout_record(parts.to_array()) {
        case Fine(area): return Fine(area.offsets)
        case Fail(error): return Fail(error)
    }
}
