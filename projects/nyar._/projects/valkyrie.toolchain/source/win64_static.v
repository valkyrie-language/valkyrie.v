namespace valkyrie.toolchain;

using valkyrie.toolchain;
using nyar.{SessionLinkSource, SessionFileId};
using nyar.language.valkyrie.type_table.{TypeId};
using std.data.digest.{digest_sha256, digest_hex_text};
using std.data.text.assembly.{AssemblyUnit, AssemblyDefinition, read_assembly_unit};
using nyar.emitter.native.x64.program.{X64ModuleBuilder, X64FunctionId};
using nyar.emitter.native.x64.leaf.{Win64Leaf, assemble_win64_leaf, assemble_win64_address_leaf};
using std.types.{Result, Fine, Fail, Option, Some, None};
using std.collection.{ArrayList};

structure Win64StaticBody {
    file: SessionFileId
    digest: utf8
    target: X64FunctionId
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

private micro win64_assemble_static(mut builder: X64ModuleBuilder, member: Win64ArchiveMember,
    entry: Win64Import) -> Result<X64FunctionId, utf8> {
    let signature: [utf8] = member.definition.prototype
    let invalid: utf8 = "valkyrie.target.invalid_static_prototype"
    match entry.result {
        case CDataPointer { ty }:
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
        case CDataPointer { ty }: return false
        case CInteger { domain }:
            if domain.width != 64 { return false }
            if domain.signed { return abi_type == "int64_t" }
            return abi_type == "uint64_t"
    }
}

micro bind_win64_static(mut builder: X64ModuleBuilder, members: [Win64ArchiveMember], owner: utf8,
    entry: Win64Import) -> Result<Win64StaticBody, utf8> {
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
    match member.binding {
        case Some(bound):
            if !win64_same_prototype(bound.prototype, entry) { return Fail("valkyrie.target.conflicting_c_prototype") }
            return Fine(bound.body)
        case None: ()
    }
    let target: X64FunctionId = match win64_assemble_static(builder, member, entry) {
        case Fine(value): value
        case Fail(error): return Fail(error)
    }
    let body: Win64StaticBody = Win64StaticBody { file: member.file, digest: member.digest, target: target }
    member.binding = Some(Win64StaticBinding { prototype: entry, body: body })
    return Fine(body)
}
