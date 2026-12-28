namespace valkyrie.toolchain;

using valkyrie.toolchain;
using nyar.{SessionBuildRequest};
using nyar.language.valkyrie;
using nyar.language.valkyrie.hir.{DeclarationId};
using nyar.language.valkyrie.mir;
using nyar.language.valkyrie.type_table;
using nyar.emitter.native.host.node;
using nyar.emitter.native.x64.program.{X64WordField, X64RecordLayout};
using std.collection.{HashMap};
using std.text.{Utf8Builder};
using std.data.digest.{digest_hex_text};
using std.types.{Some, None, Result, Fine, Fail};

private micro receipt_text(mut rows: Utf8Builder, text: utf8) -> unit {
    rows.append(text)
}

private micro receipt_field(mut rows: Utf8Builder, value: utf8) -> unit {
    receipt_text(rows, "\t")
    rows.append(digest_hex_text(value.bytes()))
}

private micro receipt_binding(mut rows: Utf8Builder, key: utf8, target: utf8) -> unit {
    receipt_text(rows, "binding")
    receipt_field(rows, key)
    receipt_field(rows, target)
    receipt_text(rows, "\n")
}

private micro imported_signature(mut ids: SemanticIdentities, entry: Win64Import) -> Result<utf8, utf8> {
    let mut out: SemanticEncoding = SemanticEncoding::new()
    out.atom("win64.c")
    out.atom(entry.library)
    out.atom(entry.source.symbol)
    match entry.static_body {
        case Some(body):
            out.atom("static")
            out.atom(body.file.path)
            out.atom(body.digest)
            if body.borrow_environment { out.atom("node_env") }
            match body.relocation {
                case Some(relocation):
                    match relocation.property {
                        case StorageSize: out.atom("layout_size")
                        case StorageAlignment: out.atom("layout_alignment")
                    }
                    out.number(relocation.position)
                    ids.encode_type(out, relocation.ty)
                    match relocation.layout.owner {
                        case Some(owner): ids.nominal(out, owner)
                        case None: out.atom("structural")
                    }
                    let memory: X64RecordLayout = relocation.layout.memory
                    out.number(memory.size as usize)
                    out.number(memory.alignment as usize)
                    out.number(memory.offsets.length())
                    let mut j: usize = 0
                    while j < memory.offsets.length() {
                        out.number(memory.offsets⁅j⁆ as usize)
                        j = j + 1
                    }
                    out.number(memory.reference_offsets.length())
                    j = 0
                    while j < memory.reference_offsets.length() {
                        out.number(memory.reference_offsets⁅j⁆ as usize)
                        j = j + 1
                    }
                    out.number(relocation.layout.conditional.length())
                    j = 0
                    while j < relocation.layout.conditional.length() {
                        let root: NodeStorageRoot = relocation.layout.conditional⁅j⁆
                        out.number(root.offset as usize)
                        out.number(root.path.length())
                        let mut k: usize = 0
                        while k < root.path.length() {
                            out.number(root.path⁅k⁆.offset as usize)
                            out.number(root.path⁅k⁆.ordinal)
                            k = k + 1
                        }
                        j = j + 1
                    }
                case None: ()
            }
        case None: out.atom("dynamic")
    }
    ids.encode_type(out, entry.return_type)
    out.number(entry.parameter_types.length())
    let mut i: usize = 0
    while i < entry.parameter_types.length() {
        ids.encode_type(out, entry.parameter_types⁅i⁆)
        i = i + 1
    }
    return out.digest()
}

private micro representation_signature(mut ids: SemanticIdentities, records: NodeRecordLayouts,
    table: TypeTable, edge: NodeProviderEdge, implementation: MirFunction) -> Result<utf8, utf8> {
    let mut out: SemanticEncoding = SemanticEncoding::new()
    out.atom("win64.local.representation")
    ids.encode_type(out, edge.contract.return_type)
    out.number(edge.contract.params.length())
    let mut i: usize = 0
    let mut w: usize = 0
    while i <= edge.contract.params.length() {
        let result_slot: bool = i == edge.contract.params.length()
        let required: TypeId = if result_slot { edge.contract.return_type } else { edge.contract.params⁅i⁆.ty }
        ids.encode_type(out, required)
        let mutable: bool = if result_slot { false } else { edge.contract.params⁅i⁆.is_mutable }
        out.flag(mutable)
        let adapted: bool = w < edge.representations.length() && edge.representations⁅w⁆.position == i
        out.flag(adapted)
        if adapted {
            let ty: TypeId = if result_slot { implementation.return_type } else { implementation.params⁅i⁆.ty }
            ids.encode_type(out, ty)
            let owner: TypeDeclId = table.records⁅required.value as usize⁆.declaration
            let layout: NodeRecord = match node_record_layout(records, table, required, owner) {
                case Fine(value): value
                case Fail(error): return Fail(error)
            }
            out.number(layout.layout.words)
            out.number(layout.layout.fields.length())
            let mut f: usize = 0
            while f < layout.layout.fields.length() {
                let field: X64WordField = layout.layout.fields⁅f⁆
                out.number(field.word)
                out.number(field.shift)
                out.number(field.bits)
                f = f + 1
            }
            w = w + 1
        }
        i = i + 1
    }
    if w != edge.representations.length() { return Fail("unrecorded provider slot") }
    return out.digest()
}

# The declaration used by MIR and the implementation selected for the machine
# call need not coincide. Only record uses in successfully projected bodies.
private micro receipt_target(mut ids: SemanticIdentities, checked: ValkyrieVerifiedModules,
    projection: NodeProjection, source: DeclarationId) -> Result<utf8, utf8> {
    let binding: NodeBodyBinding = match projection.bindings.get(source.index as u64) {
        case Some(item): item
        case None: return Fail("unbound projected call")
    }
    let target: MirFunction = checked.mir_modules⁅binding.module_index⁆.functions⁅binding.function_index⁆
    let key: utf8 = match ids.callable(target.declaration) {
        case Fine(value): value
        case Fail(error): return Fail(error)
    }
    match binding.external_import {
        case Some(entry):
            match imported_signature(ids, entry) {
                case Fine(digest): return Fine("import:" ++ key ++ ":" ++ digest)
                case Fail(error): return Fail(error)
            }
        case None:
            if binding.target.is_none() { return Fail("unprojected call target") }
            match projection.provider_edges.get(source.index as u64) {
                case None: return Fine("body:" ++ key)
                case Some(edge):
                    let table: TypeTable = checked.mir_modules⁅binding.module_index⁆.type_table
                    match representation_signature(ids, projection.records, table, edge, target) {
                        case Fine(digest): return Fine("represented-body:" ++ key ++ ":" ++ digest)
                        case Fail(error): return Fail(error)
                    }
            }
    }
}

micro node_semantic_receipt(request: SessionBuildRequest, checked: ValkyrieVerifiedModules,
    projection: NodeProjection, library: utf8) -> Result<utf8, utf8> {
    let files: [utf8] = match evidence_files(request.snapshot, request.root_package_id, checked.origins) {
        case Fine(value): value
        case Fail(error): return Fail(error)
    }
    let mut ids: SemanticIdentities = match semantic_identities(checked, files) {
        case Fine(value): value
        case Fail(error): return Fail(error)
    }
    let mut rows: Utf8Builder = Utf8Builder::new(256)
    receipt_text(rows, "valkyrie.bootstrap-semantics/v0\n")
    receipt_binding(rows, "target", request.options.target)
    receipt_binding(rows, "host", request.options.host_abi)
    receipt_binding(rows, "library", library)
    if projection.exports.length() != projection.roots.length() { return Fail("missing export declaration") }
    let mut bound: HashMap<usize, utf8> = HashMap::new(0)
    let mut i: usize = 0
    while i < projection.exports.length() {
        let surface: NodeExport = projection.exports⁅i⁆
        let root: DeclarationId = projection.roots⁅i⁆
        let original: utf8 = match ids.callable(root) {
            case Fine(key): key
            case Fail(error): return Fail(error)
        }
        if bound.get(root.index).is_none() {
            match receipt_target(ids, checked, projection, root) {
                case Fine(target): receipt_binding(rows, original, target)
                case Fail(error): return Fail(error)
            }
            bound.insert(root.index, original)
        }
        receipt_text(rows, "export")
        receipt_field(rows, surface.name)
        receipt_field(rows, original)
        receipt_field(rows, "signed-bigint")
        let mut p: usize = 0
        while p < surface.parameters.length() {
            match surface.parameters⁅p⁆ {
                case SignedBigInt: receipt_field(rows, "signed-bigint")
                case BorrowedUtf8: receipt_field(rows, "borrowed-utf8")
            }
            p = p + 1
        }
        receipt_text(rows, "\n")
        i = i + 1
    }
    let mut seen: HashMap<utf8, bool> = HashMap::new(0)
    i = 0
    while i < projection.projected.length() {
        let item: NodeBody = projection.projected⁅i⁆
        let body: MirFunction = checked.mir_modules⁅item.module_index⁆.functions⁅item.function_index⁆
        let key: utf8 = match ids.callable(body.declaration) {
            case Fine(value): value
            case Fail(error): return Fail(error)
        }
        if seen.insert(key, true).is_some() { return Fail("duplicate projected body identity") }
        let source: BodyEvidence = match semantic_body(ids, body) {
            case Fine(value): value
            case Fail(error): return Fail(error)
        }
        let conversions: [DeclarationId] = node_text_dependencies(checked.mir_modules⁅item.module_index⁆.type_table, body, checked.is_root(body.declaration))
        let evidence: BodyEvidence = BodyEvidence {digest: source.digest, calls: source.calls ++ conversions}
        let mut j: usize = 0
        while j < evidence.calls.length() {
            let call: DeclarationId = evidence.calls⁅j⁆
            if bound.get(call.index).is_none() {
                let original: utf8 = ids.callable(call).unwrap()
                match receipt_target(ids, checked, projection, call) {
                    case Fine(target): receipt_binding(rows, original, target)
                    case Fail(error): return Fail(error)
                }
                bound.insert(call.index, original)
            }
            j = j + 1
        }
        receipt_text(rows, "function")
        receipt_field(rows, key)
        receipt_field(rows, evidence.digest)
        j = 0
        while j < evidence.calls.length() {
            receipt_field(rows, bound.get(evidence.calls⁅j⁆.index).unwrap())
            j = j + 1
        }
        receipt_text(rows, "\n")
        i = i + 1
    }
    return Fine(rows.build())
}
