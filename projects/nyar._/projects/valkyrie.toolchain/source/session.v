namespace valkyrie.toolchain;

using valkyrie.toolchain;
using nyar;
using std.collection.{ArrayList};
using std.io;
using nyar.language.valkyrie;
using nyar.emitter.native.x64;
using nyar.emitter.native.x64.abi;
using nyar.emitter.native.x64.program;
using nyar.emitter.native.link;
using std.types.{Result, Fine, Fail, Option, Some, None};

micro valkyrie_install_services(mut session: NyarSession, stage_log: bool) -> bool {
    let mut checked: ValkyrieCheckStore = ValkyrieCheckStore::with_body_query([], micro(mut reads: SessionReads, conditions: ProviderConditions) -> bool {
        return provider_body_required(reads, conditions)
    })
    checked.stage_log = stage_log
    if !valkyrie_register_frontend(session, checked) { return false }
    let implementation: utf8 = "valkyrie.toolchain.win64.node"
    let provider: SessionBuildProvider = SessionBuildProvider {
        language: "valkyrie", dialect: "", version: 7,
        target: win64_node_platform(), host_abi: target_host_contract_text(NodeApi),
        implementation: implementation,
        run: micro(request: SessionBuildRequest) -> BuildResult {
            return build_node_addon(request, checked, "node.exe")
        }
    }
    return session.register_build_provider(provider)
}

micro node_projection_failure(request: SessionBuildRequest, stage: utf8, detail: utf8) -> BuildResult {
    let diagnostic: SessionDiagnostic = SessionDiagnostic {
        owner: "valkyrie.toolchain.win64.node", code: "valkyrie.target.unsupported",
        stage: stage, severity: Error, location: None, related: [],
        arguments: [SessionOption { name: "detail", value: detail }]
    }
    return BuildResult { revision: Some(request.snapshot.revision), diagnostics: [diagnostic], artifacts: [], statistics: [] }
}

micro node_provider_failure(request: SessionBuildRequest, checked: ValkyrieVerifiedModules, error: ProviderFailure) -> BuildResult {
    return node_provider_diagnostic(request, checked, error, [])
}

private micro node_provider_diagnostic(request: SessionBuildRequest, checked: ValkyrieVerifiedModules, error: ProviderFailure, details: [SessionOption]) -> BuildResult {
    let mut related: ArrayList<SessionLocation> = ArrayList::new(error.candidates.length())
    let mut i: usize = 0
    while i < error.candidates.length() {
        let item: ValkyrieProviderCandidate = checked.provider_candidates⁅error.candidates⁅i⁆⁆
        match checked.source_location(request.snapshot, item.implementation_id, item.origin) {
            case Some(location): related.push(location)
            case None: ()
        }
        i = i + 1
    }
    let primary: Option<SessionLocation> = match error.origin {
        case Some(site): checked.source_location(request.snapshot, site.caller, site.instruction.span)
        case None: None
    }
    let diagnostic: SessionDiagnostic = SessionDiagnostic {
        owner: "valkyrie.toolchain.win64.node", code: error.code, stage: "link", severity: Error,
        location: primary, related: related.to_array(), arguments: [
            SessionOption { name: "contract", value: "{error.contract_id.index}" },
            SessionOption { name: "target", value: request.options.target },
            SessionOption { name: "host_abi", value: request.options.host_abi }
        ] ++ details
    }
    return BuildResult { revision: Some(request.snapshot.revision), diagnostics: [diagnostic], artifacts: [], statistics: [] }
}

private micro node_type_host_failure(request: SessionBuildRequest, origins: DeclarationOrigins, error: TypeHostFailure) -> BuildResult {
    let mut related: ArrayList<SessionLocation> = ArrayList::new(error.candidates.length())
    let mut i: usize = 0
    while i < error.candidates.length() {
        match origins.location(request.snapshot, error.candidates⁅i⁆) {
            case Some(location): related.push(location)
            case None: ()
        }
        i = i + 1
    }
    let diagnostic: SessionDiagnostic = SessionDiagnostic {
        owner: "valkyrie.toolchain.win64.node", code: error.code, stage: "link", severity: Error,
        location: origins.location(request.snapshot, error.contract), related: related.to_array(),
        arguments: [SessionOption {name: "target", value: request.options.target},
            SessionOption {name: "host_abi", value: request.options.host_abi}]
    }
    return BuildResult {revision: Some(request.snapshot.revision), diagnostics: [diagnostic], artifacts: [], statistics: []}
}

micro node_build_stage_begin(enabled: bool, stage: utf8) -> i64 {
    if !enabled { return 0 }
    valkyrie_stage_trace("valkyrie.stage node.{stage}.begin")
    return std.io.monotonic()
}

micro node_build_stage_end(enabled: bool, stage: utf8, started: i64) -> unit {
    if enabled {
        valkyrie_stage_trace("valkyrie.stage node.{stage}.end {std.io.monotonic() - started}ms")
    }
}

private micro node_build_stage_fail(enabled: bool, stage: utf8) -> unit {
    if enabled { valkyrie_stage_trace("valkyrie.stage node.{stage}.fail") }
}

micro build_node_addon(request: SessionBuildRequest, store: ValkyrieCheckStore, library: utf8) -> BuildResult {
    let trace: bool = request.options.stage_log
    let checked: Option<ValkyrieVerifiedModules> = store.checked(request.snapshot, request.root_package_id)
    if checked.is_none() { return node_projection_failure(request, "check", "missing verified modules") }
    let target: CanonicalTarget = match parse_target_resolution(request.options.target) {
        case Resolved { target }: target
        else: return node_projection_failure(request, "link", "invalid target")
    }
    if request.options.host_abi != target_host_contract_text(NodeApi) {
        return node_projection_failure(request, "link", "invalid host contract")
    }
    let feature_prefix: utf8 = "feature."
    let mut features: ArrayList<utf8> = ArrayList::new(0)
    let mut i: usize = 0
    while i < request.snapshot.options.length() {
        let option: SessionOption = request.snapshot.options⁅i⁆
        if option.name.starts_with(feature_prefix) {
            if option.name.length() <= feature_prefix.length() || (option.value != "true" && option.value != "false") {
                return node_projection_failure(request, "link", "invalid feature option")
            }
            if option.value == "true" { features.push(option.name.slice(feature_prefix.length(), option.name.length() - feature_prefix.length())) }
        }
        i = i + 1
    }
    let environment: ProviderEnvironment = ProviderEnvironment {
        target: target, host: NodeApi, features: features.to_array()
    }
    let function_providers_started: i64 = node_build_stage_begin(trace, "function_providers")
    let mut type_link: TypeHostLink = TypeHostLink::new(checked.unwrap().type_hosts, environment)
    let plan: ProviderPlan = match link_node_providers_using(checked.unwrap(), type_link) {
        case Fine(linked): linked
        case Fail(error):
            node_build_stage_fail(trace, "function_providers")
            return node_provider_failure(request, checked.unwrap(), error)
    }
    node_build_stage_end(trace, "function_providers", function_providers_started)
    let type_providers_started: i64 = node_build_stage_begin(trace, "type_providers")
    let representations: NodeTypeHosts = match link_node_type_hosts(checked.unwrap(), plan, type_link) {
        case Fine(value): value
        case Fail(error):
            node_build_stage_fail(trace, "type_providers")
            return node_type_host_failure(request, checked.unwrap().origins, error)
    }
    node_build_stage_end(trace, "type_providers", type_providers_started)
    let record_layouts_started: i64 = node_build_stage_begin(trace, "record_layouts")
    let records: NodeRecordLayouts = match node_record_bindings(checked.unwrap().mir_modules, representations) {
        case Fine(value): value
        case Fail(error):
            node_build_stage_fail(trace, "record_layouts")
            return node_projection_failure(request, "link", error)
    }
    node_build_stage_end(trace, "record_layouts", record_layouts_started)
    let layouts: Win64StaticLayouts = Win64StaticLayouts {
        instances: index_callable_instances(checked.unwrap().instances, checked.unwrap().mir_modules),
        records: records, hosts: type_link
    }
    let mut builder: X64ModuleBuilder = x64_builder()
    let assembly_started: i64 = node_build_stage_begin(trace, "assembly")
    let members: [Win64ArchiveMember] = match win64_archive(request.snapshot.link_sources) {
        case Fine(value): value
        case Fail(error):
            node_build_stage_fail(trace, "assembly")
            return node_projection_failure(request, "link", error)
    }
    node_build_stage_end(trace, "assembly", assembly_started)
    let imports_started: i64 = node_build_stage_begin(trace, "imports")
    let linked: Win64Link = match link_win64_imports(checked.unwrap().mir_modules, checked.unwrap().module_package_ids, plan, builder, members, layouts) {
        case Fine(value): value
        case Fail(error):
            node_build_stage_fail(trace, "imports")
            return node_provider_diagnostic(request, checked.unwrap(), error, records.layout_failure.to_array())
    }
    node_build_stage_end(trace, "imports", imports_started)
    # Link the original graph first. A constant result cannot discharge a
    # missing implementation, and the checked session remains reusable.
    let prepare_calls_started: i64 = node_build_stage_begin(trace, "prepare_calls")
    let input: ValkyrieVerifiedModules = match checked.unwrap().prepare_source_calls(request.snapshot) {
        case Fine(reduced): reduced
        case Fail(error):
            node_build_stage_fail(trace, "prepare_calls")
            return node_projection_failure(request, "optimize", error)
    }
    node_build_stage_end(trace, "prepare_calls", prepare_calls_started)
    let projection_started: i64 = node_build_stage_begin(trace, "projection")
    let projection: NodeProjection = match project_node_module(builder, input, linked, records, request.root_package_id, library, trace) {
        case Fine(value): value
        case Fail(error):
            node_build_stage_fail(trace, "projection")
            return node_projection_failure(request, "projection", error)
    }
    node_build_stage_end(trace, "projection", projection_started)
    let program: X64Module = projection.program
    let x64_emit_started: i64 = node_build_stage_begin(trace, "x64_emit")
    let artifact: NativeX64Artifact = match native_x64_emit_module(program, x64_win64_abi(), program.exports) {
        case Fine(value): value
        case Fail(error):
            node_build_stage_fail(trace, "x64_emit")
            return node_projection_failure(request, "emit", error)
    }
    node_build_stage_end(trace, "x64_emit", x64_emit_started)
    let name: utf8 = request.options.product_name ++ ".win32-x64-msvc.node"
    let pe_link_started: i64 = node_build_stage_begin(trace, "pe_link")
    let bytes: [u8] = match native_pe_link_dll(artifact, name) {
        case Fine(value): value
        case Fail(error):
            node_build_stage_fail(trace, "pe_link")
            return node_projection_failure(request, "link", error)
    }
    node_build_stage_end(trace, "pe_link", pe_link_started)
    let mut metadata: [SessionOption] = []
    if trace {
        let evidence_started: i64 = node_build_stage_begin(trace, "evidence")
        match node_semantic_receipt(request, input, projection, library) {
            case Fine(receipt): metadata = [SessionOption { name: "valkyrie.bootstrap-semantics/v0", value: receipt }]
            case Fail(error):
                node_build_stage_fail(trace, "evidence")
                return node_projection_failure(request, "evidence", error)
        }
        node_build_stage_end(trace, "evidence", evidence_started)
    }
    return BuildResult {
        revision: Some(request.snapshot.revision), diagnostics: [], statistics: [],
        artifacts: [SessionBuildArtifact {
            owner: "valkyrie.toolchain.win64.node", file_name: name,
            target: request.options.target, format: "node", bytes: bytes, metadata: metadata
        }]
    }
}
