namespace valkyrie.toolchain;

using valkyrie.toolchain;
using nyar.language.valkyrie.mir;
using nyar.language.valkyrie.type_table;
using nyar.emitter.native.x64.program;
using std.collection.{ArrayList};
using std.types.{Result, Fine, Fail, Option, Some, None};

# Verified default array construction plan. The element type comes from the
# declared array type registration; the fallback carrier identities come from
# that declaration, never from spelling a collection or field name. A selected
# host provider must supply its own carrier lowering and is rejected here until
# that binding exists, so fallback fields are never touched under a provider.
structure NodeArrayConstructionPlan {
    result_ty: TypeId
    element_ty: TypeId
    count: usize
    stride: usize
    alignment: usize
    buffer_words: usize
    array_owner: TypeDeclId
    storage_field_ty: TypeId
    storage_owner: TypeDeclId
    storage_base_ty: TypeId
    storage_capacity_ty: TypeId
    storage_stride_ty: TypeId
    storage_alignment_ty: TypeId
}

micro node_array_construction_plan(records: NodeRecordLayouts, table: TypeTable, result_ty: TypeId, count: usize) -> Result<NodeArrayConstructionPlan, utf8> {
    let element_ty: TypeId = match type_table_array_element(table, result_ty) {
        case Some(value): value
        case None: return Fail("array literal requires a declared array element type")
    }
    match records.representations.bindings.get(result_ty.value as u64) {
        case Some(choice):
            match choice {
                case ProvidedRepresentation { candidate }: return Fail("array provider carrier construction is not bound")
                case DeclaredDefault: ()
                case OrdinaryRepresentation: ()
            }
        case None: ()
    }
    let record: TypeRecord = match type_table_record(table, result_ty) {
        case Fine(value): value
        case Fail(error): return Fail(error)
    }
    if !type_table_kind_is_nominal(table, result_ty) { return Fail("array literal requires nominal array type") }
    let owner: TypeDeclId = record.declaration
    let item: MirTypeDecl = match records.declarations.get(owner.value as u64) {
        case Some(value): value
        case None: return Fail("missing array declaration")
    }
    match item.kind {
        case Class: ()
        else: return Fail("array declaration is not a class")
    }
    if item.fields.length() != 1 { return Fail("default array fallback requires one declared storage field") }
    let closed: TypeTable = records.members.table
    let storage_ty: TypeId = match records.members.field(owner, record.child_ids, item.fields⁅0⁆.ty) {
        case Some(value): value
        case None: return Fail("open array storage field")
    }
    if !type_table_is_class(closed, storage_ty) { return Fail("array storage field is not a class reference") }
    let storage_record: TypeRecord = match type_table_record(closed, storage_ty) {
        case Fine(value): value
        case Fail(error): return Fail(error)
    }
    let storage_owner: TypeDeclId = storage_record.declaration
    let storage_item: MirTypeDecl = match records.declarations.get(storage_owner.value as u64) {
        case Some(value): value
        case None: return Fail("missing array storage declaration")
    }
    match storage_item.kind {
        case Class: ()
        else: return Fail("array storage is not a class")
    }
    if storage_item.fields.length() != 4 { return Fail("default array storage carrier field count mismatch") }
    let mut storage_fields: ArrayList<TypeId> = ArrayList::new(4)
    let mut i: usize = 0
    while i < storage_item.fields.length() {
        let fy: TypeId = match records.members.field(storage_owner, storage_record.child_ids, storage_item.fields⁅i⁆.ty) {
            case Some(value): value
            case None: return Fail("open array storage carrier field")
        }
        storage_fields.push(fy)
        i = i + 1
    }
    if node_data_pointer(closed, storage_fields⁅0⁆, false).is_none() { return Fail("array storage base field is not a data pointer") }
    i = 1
    while i < 4 {
        match x64_word_domain(closed, storage_fields⁅i⁆) {
            case Fine(domain): if domain.width != 64 { return Fail("array storage extent field is not 64-bit") }
            case Fail(_): return Fail("array storage extent field requires integer carrier")
        }
        i = i + 1
    }
    let layout: NodeStorageLayout = match node_storage_layout(records, closed, element_ty) {
        case Fine(value): value
        case Fail(error): return Fail(error)
    }
    let alignment: u64 = layout.memory.alignment as u64
    let size: u64 = layout.memory.size as u64
    if size == 0 || alignment == 0 || alignment > 8 || (alignment & (alignment - 1)) != 0_u64 {
        return Fail("unsupported array element storage alignment")
    }
    let stride: u64 = ((size + alignment - 1_u64) / alignment) * alignment
    if stride > 2147483647_u64 { return Fail("array element stride overflow") }
    let total: u64 = (count as u64) * stride
    if total > 2147483647_u64 { return Fail("array construction storage exceeds addressable range") }
    let buffer_words: u64 = (total + 7_u64) / 8_u64
    if buffer_words > 268435455_u64 { return Fail("array construction storage exceeds allocation limit") }
    match node_value_width(records, closed, element_ty) {
        case Fine(_): ()
        case Fail(error): return Fail(error)
    }
    return Fine(NodeArrayConstructionPlan {
        result_ty: result_ty, element_ty: element_ty, count: count,
        stride: stride as usize, alignment: alignment as usize, buffer_words: buffer_words as usize,
        array_owner: owner, storage_field_ty: storage_ty, storage_owner: storage_owner,
        storage_base_ty: storage_fields⁅0⁆, storage_capacity_ty: storage_fields⁅1⁆,
        storage_stride_ty: storage_fields⁅2⁆, storage_alignment_ty: storage_fields⁅3⁆
    })
}
