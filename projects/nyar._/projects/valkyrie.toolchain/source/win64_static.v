namespace valkyrie.toolchain;

using valkyrie.toolchain;
using nyar.{SessionLinkSource, SessionFileId, SessionOption};
using nyar.language.valkyrie.{CallableInstances, ItemInstanceId};
using nyar.language.valkyrie.type_table.{TypeId, TypeTable, type_table_kind_is_nominal, type_table_child_count};
using std.data.digest.{digest_sha256, digest_hex_text};
using std.data.text.assembly.{AssemblyUnit, AssemblyDefinition, read_assembly_unit};
using nyar.emitter.native.x64.program.{X64ModuleBuilder, X64FunctionId};
using nyar.emitter.native.x64.leaf.{Win64Leaf, assemble_win64_leaf, assemble_win64_address_leaf, assemble_win64_relocated_leaf};
using std.types.{Result, Fine, Fail, Option, Some, None};
using std.collection.{ArrayList};

structure Win64StaticBody {
    borrow_environment: bool
    file: SessionFileId
    digest: utf8
    target: X64FunctionId
    relocation: Option<Win64LayoutRelocation>
}

enums Win64LayoutProperty {
    StorageSize
    StorageAlignment
}

structure Win64LayoutRelocation {
    position: usize
    property: Win64LayoutProperty
    ty: TypeId
    layout: NodeStorageLayout
}

structure Win64StaticLayouts {
    instances: CallableInstances
    records: NodeRecordLayouts
    hosts: TypeHostLink
}

structure Win64StaticBinding {
    prototype: Win64Import
    body: Win64StaticBody
}

class Win64ArchiveMember {
    file: SessionFileId
    digest: utf8
    library: utf8
    definition: AssemblyDefinition
    binding: Option<Win64StaticBinding>
}

micro win64_archive(sources: [SessionLinkSource]) -> Result<[Win64ArchiveMember], utf8> {
    let mut members: ArrayList<Win64ArchiveMember> = ArrayList::new(0)
    let mut i: usize = 0
    while i < sources.length() {
        let source: SessionLinkSource = sources⁅i⁆
        i = i + 1
        if digest_hex_text(digest_sha256(source.text.bytes())) != source.digest { return Fail("static source changed") }
        let unit: AssemblyUnit = match read_assembly_unit(source.text) {
            case Fine(value): value
            case Fail(error): return Fail(source.file.path ++ ": " ++ error)
        }
        if unit.target != win64_node_platform() { continue }
        let library: utf8 = win64_library_name(unit.library)
        if !library.ends_with(".lib") { return Fail("expected static library") }
        let mut j: usize = 0
        while j < unit.definitions.length() {
            members.push(Win64ArchiveMember { file: source.file, digest: source.digest,
                library: library, definition: unit.definitions⁅j⁆, binding: None })
            j = j + 1
        }
    }
    return Fine(members.to_array())
}

private micro win64_address_prototype(entry: Win64Import, result: TypeId, signature: [utf8]) -> bool {
    if signature.length() != 3 || signature⁅0⁆ != "ptr" || signature⁅1⁆ != "ptr" || signature⁅2⁆ != "uint64_t"
        || entry.parameters.length() != 2 { return false }
    # The C prototype builder has checked that this is a closed data pointer.
    # Exact identity preserves both its pointee and its access permissions.
    match entry.parameters⁅0⁆ {
        case CDataPointer { ty }:
            if ty.value != result.value { return false }
        else: return false
    }
    match entry.parameters⁅1⁆ {
        case CInteger { domain }: return domain.width == 64 && !domain.signed
        else: return false
    }
}

private micro win64_borrows_environment(signature: [utf8]) -> bool {
    return signature.length() == 2 && signature⁅0⁆ == "ptr" && signature⁅1⁆ == "node_env"
}

private micro win64_environment_pointer(table: TypeTable, ty: TypeId) -> bool {
    if node_data_pointer(table, ty, true).is_some() { return false }
    let child: TypeId = match node_data_pointer(table, ty, false) {
        case Some(value): value
        case None: return false
    }
    if !type_table_kind_is_nominal(table, child) || type_table_child_count(table, child) != 0 { return false }
    let slot: usize = table.records⁅child.value as usize⁆.declaration.value as usize
    if slot >= table.products.length() { return false }
    match table.products⁅slot⁆ {
        case Some(product): return product.opaque && !product.is_class && product.field_count == 0
        case None: return false
    }
}

private micro win64_assemble_static(mut builder: X64ModuleBuilder, member: Win64ArchiveMember,
    entry: Win64Import, table: TypeTable) -> Result<X64FunctionId, utf8> {
    let signature: [utf8] = member.definition.prototype
    let invalid: utf8 = "valkyrie.target.invalid_static_prototype"
    if win64_reference_pair(entry) {
        if signature.length() != 3 || signature⁅0⁆ != "_Bool" || signature⁅1⁆ != "borrowed_ref" || signature⁅2⁆ != "borrowed_ref" { return Fail(invalid) }
        let code: [utf8] = member.definition.lines
        if code.length() != 3 || code⁅0⁆ != "cmp rcx, rdx" || code⁅1⁆ != "sete al" || code⁅2⁆ != "ret" {
            return Fail("valkyrie.target.invalid_static_body")
        }
        return assemble_win64_leaf(builder, Win64Leaf {parameters: 2, predicate: true, instructions: code})
    }
    match entry.result {
        case CDataPointer { ty }:
            if win64_borrows_environment(signature) {
                if entry.parameters.length() != 0 || !win64_environment_pointer(table, ty) { return Fail(invalid) }
                let lines: [utf8] = member.definition.lines
                if lines.length() != 2 || lines⁅0⁆ != "mov rax, rcx" || lines⁅1⁆ != "ret" {
                    return Fail("valkyrie.target.invalid_static_body")
                }
                return assemble_win64_leaf(builder, Win64Leaf {parameters: 1, predicate: false, instructions: lines})
            }
            if !win64_address_prototype(entry, ty, signature) { return Fail(invalid) }
            match assemble_win64_address_leaf(builder, member.definition.lines) {
                case Fine(value): return Fine(value)
                case Fail(error): return Fail("valkyrie.target.invalid_static_body")
            }
        else: ()
    }
    if signature.length() != entry.parameters.length() + 1 || !win64_leaf_scalar(entry.result, signature⁅0⁆) { return Fail(invalid) }
    let mut i: usize = 0
    while i < entry.parameters.length() {
        match entry.parameters⁅i⁆ {
            case CInteger { domain }:
                if !win64_leaf_scalar(entry.parameters⁅i⁆, signature⁅i + 1⁆) { return Fail(invalid) }
            else: return Fail(invalid)
        }
        i = i + 1
    }
    let predicate: bool = match entry.result { case CBoolean: true else: false }
    match assemble_win64_leaf(builder, Win64Leaf {
        parameters: entry.parameters.length(), predicate: predicate, instructions: member.definition.lines
    }) {
        case Fine(value): return Fine(value)
        case Fail(error): return Fail("valkyrie.target.invalid_static_body")
    }
}

private micro win64_leaf_scalar(scalar: Win64CScalar, abi_type: utf8) -> bool {
    match scalar {
        case CBoolean: return abi_type == "_Bool"
        case StaticBorrow: return false
        case CDataPointer { ty }: return false
        case CInteger { domain }:
            if domain.width != 64 { return false }
            if domain.signed { return abi_type == "int64_t" }
            return abi_type == "uint64_t"
    }
}

private micro win64_layout_relocation(annotation: [utf8], entry: Win64Import, table: TypeTable,
    context: Win64StaticLayouts) -> Result<Win64LayoutRelocation, utf8> {
    let invalid: utf8 = "valkyrie.target.invalid_layout_relocation"
    if annotation.length() != 2 || entry.parameters.length() != 0 || !win64_leaf_scalar(entry.result, "uint64_t") { return Fail(invalid) }
    let kind: utf8 = annotation⁅0⁆
    let mut property: Win64LayoutProperty = StorageSize
    if kind == "layout_alignment" { property = StorageAlignment }
    else if kind != "layout_size" { return Fail(invalid) }
    let instance: Option<Option<ItemInstanceId>> = context.instances.bodies.get(entry.declaration.index)
    if instance.is_none() || instance.unwrap().is_none() { return Fail(invalid) }
    let arguments: [TypeId] = context.instances.records⁅instance.unwrap().unwrap().index⁆.key.argument_types
    let mut position: usize = 0
    while position < arguments.length() && "{position}" != annotation⁅1⁆ { position = position + 1 }
    if position >= arguments.length() { return Fail(invalid) }
    let ty: TypeId = arguments⁅position⁆
    let mut hosts: TypeHostLink = context.hosts
    match resolve_node_type_host(hosts, table, ty) {
        case Fine(_): ()
        case Fail(error): return Fail(error.code)
    }
    let layout: NodeStorageLayout = match node_storage_layout(context.records, table, ty) {
        case Fine(value): value
        case Fail(reason):
            context.records.layout_failure.push(SessionOption {name: "element", value: table.records⁅ty.value as usize⁆.display})
            context.records.layout_failure.push(SessionOption {name: "type_id", value: "{ty.value}"})
            context.records.layout_failure.push(SessionOption {name: "detail", value: reason})
            return Fail("valkyrie.target.unsupported_storage_layout")
    }
    return Fine(Win64LayoutRelocation { position: position, property: property, ty: ty, layout: layout })
}

micro bind_win64_static(mut builder: X64ModuleBuilder, members: [Win64ArchiveMember], owner: utf8,
    entry: Win64Import, table: TypeTable, layouts: Win64StaticLayouts) -> Result<Win64StaticBody, utf8> {
    let mut found: Option<Win64ArchiveMember> = None
    let mut i: usize = 0
    while i < members.length() {
        let item: Win64ArchiveMember = members⁅i⁆
        if item.file.package_id == owner && item.library == entry.library && item.definition.symbol == entry.source.symbol {
            if found.is_some() { return Fail("valkyrie.target.ambiguous_static_definition") }
            found = Some(item)
        }
        i = i + 1
    }
    if found.is_none() { return Fail("valkyrie.target.missing_static_definition") }
    let mut member: Win64ArchiveMember = found.unwrap()
    if member.definition.relocation.length() != 0 {
        let signature: [utf8] = member.definition.prototype
        if signature.length() != 1 || signature⁅0⁆ != "uint64_t" {
            return Fail("valkyrie.target.invalid_layout_relocation")
        }
        let relocation: Win64LayoutRelocation = match win64_layout_relocation(member.definition.relocation, entry, table, layouts) {
            case Fine(value): value
            case Fail(error): return Fail(error)
        }
        let mut immediate: u32 = relocation.layout.memory.size
        match relocation.property {
            case StorageAlignment: immediate = relocation.layout.memory.alignment
            case StorageSize: ()
        }
        let target: X64FunctionId = match assemble_win64_relocated_leaf(builder, member.definition.lines, immediate) {
            case Fine(value): value
            case Fail(_): return Fail("valkyrie.target.invalid_static_body")
        }
        # The link table already deduplicates the materialized declaration.
        # Other instances still have to resolve their own type argument.
        return Fine(Win64StaticBody { file: member.file, digest: member.digest, target: target, relocation: Some(relocation), borrow_environment: false })
    }
    match member.binding {
        case Some(bound):
            if !win64_same_prototype(bound.prototype, entry) { return Fail("valkyrie.target.conflicting_c_prototype") }
            if win64_reference_pair(bound.prototype) && !win64_reference_pair(entry) { return Fail("valkyrie.target.conflicting_c_prototype") }
            return Fine(bound.body)
        case None: ()
    }
    let target: X64FunctionId = match win64_assemble_static(builder, member, entry, table) {
        case Fine(value): value
        case Fail(error): return Fail(error)
    }
    let body: Win64StaticBody = Win64StaticBody { file: member.file, digest: member.digest, target: target, relocation: None,
        borrow_environment: win64_borrows_environment(member.definition.prototype) }
    member.binding = Some(Win64StaticBinding { prototype: entry, body: body })
    return Fine(body)
}
