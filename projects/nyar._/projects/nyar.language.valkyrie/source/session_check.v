namespace nyar.language.valkyrie;

using nyar;
using std.io;
using nyar.language.valkyrie;
using nyar.language.valkyrie.hir.{DeclarationId};
using nyar.language.valkyrie.mir;
using std.collection.{ArrayList};
using std.types.{Option, Some, None, Fine, Fail};
using std.data.text.valkyrie;

# A projection can borrow verified modules only from a successful package
# check whose observed inputs still match the requested snapshot.
structure ValkyrieVerifiedModules {
    origins: DeclarationOrigins
    roots: [DeclarationId]
    module_package_ids: [utf8]
    mir_modules: [MirModule]
    provider_candidates: [ValkyrieProviderCandidate]
    type_hosts: TypeHostDeclarations
    instances: [ValkyrieSpecializationRecord]
    type_applications: [TypeApplicationEvidence]
}

imply ValkyrieVerifiedModules {
    micro is_root(self, declaration: DeclarationId) -> bool {
        let mut index: usize = 0
        while index < self.roots.length() {
            if self.roots⁅index⁆.index == declaration.index { return true }
            index = index + 1
        }
        return false
    }

    micro source_location(self, snapshot: SessionInput, declaration: DeclarationId, span: ValkyrieSpan) -> Option<SessionLocation> {
        let mut m: usize = 0
        while m < self.mir_modules.length() && m < self.module_package_ids.length() {
            let module: MirModule = self.mir_modules⁅m⁆
            let mut f: usize = 0
            while f < module.functions.length() {
                if module.functions⁅f⁆.declaration.index == declaration.index {
                    let file: SessionFileId = SessionFileId { package_id: self.module_package_ids⁅m⁆, path: module.name }
                    return valkyrie_location_in(snapshot, file, span)
                }
                f = f + 1
            }
            m = m + 1
        }
        return None
    }
}

private micro valkyrie_location_in(snapshot: SessionInput, file: SessionFileId, span: ValkyrieSpan) -> Option<SessionLocation> {
    let mut i: usize = 0
    while i < snapshot.sources.length() {
        let source: SessionSource = snapshot.sources⁅i⁆
        if session_same_file(source.file, file) {
            if span.start > span.stop || span.stop > source.text.length() { return None }
            let position: TextPosition = valkyrie_position_at(source.text, span.start)
            return Some(SessionLocation {file: file, version: source.version,
                start: source.text.slice(0, span.start).byte_length(),
                end: source.text.slice(0, span.stop).byte_length(), line: position.line, column: position.column})
        }
        i = i + 1
    }
    return None
}

imply DeclarationOrigins {
    micro location(self, snapshot: SessionInput, site: DeclarationSite) -> Option<SessionLocation> {
        if site.source >= self.files.length() { return None }
        return valkyrie_location_in(snapshot, self.files⁅site.source⁆, site.span)
    }
}

structure ValkyrieCheckedPackage {
    root: utf8
    reads: SessionObservations
    result: ValkyrieVerifiedModules
}

class ValkyrieCheckStore {
    # Observability belongs to this service, never to the semantic cache key.
    stage_log: bool
    _packages: ArrayList<ValkyrieCheckedPackage>
    _extensions: [AnalysisExtension]
    _provider_body: micro(mut SessionReads, ProviderConditions) -> bool
}

imply ValkyrieCheckStore {
    micro new() -> Self {
        return ValkyrieCheckStore::with_analysis([])
    }

    micro with_analysis(extensions: [AnalysisExtension]) -> Self {
        return ValkyrieCheckStore::with_body_query(extensions, micro(mut reads: SessionReads, conditions: ProviderConditions) -> bool { return true })
    }

    micro with_body_query(extensions: [AnalysisExtension], required: micro(mut SessionReads, ProviderConditions) -> bool) -> Self {
        let mut frozen: ArrayList<AnalysisExtension> = ArrayList::new(extensions.length())
        let mut i: usize = 0
        while i < extensions.length() {
            frozen.push(extensions⁅i⁆)
            i = i + 1
        }
        return ValkyrieCheckStore { stage_log: false, _packages: ArrayList::new(0), _extensions: frozen.to_array(), _provider_body: required }
    }

    micro publish(mut self, root: utf8, reads: SessionObservations, result: ValkyrieVerifiedModules) -> unit {
        let item: ValkyrieCheckedPackage = ValkyrieCheckedPackage { root: root, reads: reads, result: result }
        let mut index: usize = 0
        while index < self._packages.length() {
            let previous: ValkyrieCheckedPackage = self._packages⁅index⁆
            if previous.root == root && session_same_observed_demand(previous.reads.demand, reads.demand) {
                self._packages⁅index⁆ = item
                return
            }
            index = index + 1
        }
        self._packages.push(item)
    }

    micro checked(self, input: SessionInput, root_package_id: utf8) -> Option<ValkyrieVerifiedModules> {
        let mut index: usize = 0
        while index < self._packages.length() {
            let item: ValkyrieCheckedPackage = self._packages⁅index⁆
            if item.root == root_package_id && item.reads.demand.is_some()
                && session_same_demand(item.reads.demand.unwrap(), input.demand) && item.reads.matches(input) {
                return Some(item.result)
            }
            index = index + 1
        }
        return None
    }
}

private micro session_work_budget(setting: Option<utf8>, fallback: usize) -> Option<usize> {
    match setting {
        case None: return Some(fallback)
        case Some(value):
            match valkyrie_parse_i64_literal(value) {
                case Fine(limit):
                    if limit < 0 || (limit as usize) as i64 != limit { return None }
                    return Some(limit as usize)
                case Fail(reason): return None
            }
    }
}

micro valkyrie_session_check(
    mut reads: SessionReads, request: SessionRequest,
    mut stages: StageQueryService, parses: ValkyrieParseStore, mut store: ValkyrieCheckStore
) -> [SessionDiagnostic] {
    let root: utf8 = request.file.package_id
    let mut demand: ValkyrieBodyDemand = ValkyrieBodyDemand::all()
    if request.is_package() {
        let intent: SessionDemand = reads.demand()
        match intent {
            case FullCheck: ()
            case UnspecifiedDemand:
                return [valkyrie_request_diagnostic("check", "valkyrie.check.missing_demand", request.file)]
            else:
                demand = ValkyrieBodyDemand::from_package(root, intent)
                demand.body_query = Some(ProviderBodyQuery { reads: reads, required: store._provider_body })
        }
    }
    let parse_started: i64 = if store.stage_log { std.io.monotonic() } else { 0 }
    if store.stage_log { valkyrie_stage_trace("valkyrie.stage parse_queries.begin") }
    let packages: [utf8] = session_project_packages(reads, root)
    if store.stage_log { valkyrie_stage_trace("valkyrie.stage parse_queries.packages count={packages.length()}") }
    let mut edges: ArrayList<ValkyriePackageEdge> = ArrayList::new(0)
    let mut units: ArrayList<ValkyrieSourceUnit> = ArrayList::new(0)
    let mut ids: ArrayList<utf8> = ArrayList::new(0)
    let mut modules: ArrayList<ValkyrieModule> = ArrayList::new(0)
    let mut package_index: usize = 0
    while package_index < packages.length() {
        let id: utf8 = packages⁅package_index⁆
        let name: Option<utf8> = reads.option("package_name." ++ id)
        if name.is_none() || name.unwrap().length() == 0 {
            return [valkyrie_request_diagnostic("bind", "valkyrie.compile.package_name_missing", SessionFileId { package_id: id, path: "" })]
        }
        let dependencies: [SessionEdge] = reads.package_dependencies(id)
        let mut edge_index: usize = 0
        while edge_index < dependencies.length() {
            let edge: SessionEdge = dependencies⁅edge_index⁆
            edges.push(ValkyriePackageEdge { from_id: edge.from_package, local_name: edge.local_name, to_id: edge.to_package })
            edge_index = edge_index + 1
        }
        let files: [SessionFileId] = reads.package_files(id)
        if store.stage_log {
            valkyrie_stage_trace("valkyrie.stage parse_queries.package.begin package={id} files={files.length()}")
        }
        let mut index: usize = 0
        while index < files.length() {
            let file: SessionFileId = files⁅index⁆
            if store.stage_log && (index == 0 || index % 16 == 0) {
                valkyrie_stage_trace("valkyrie.stage parse_queries.file.begin package={id} index={index} file={file.path}")
            }
            let subject: StageSubject = StageSubject { package_id: id, file_path: file.path, declaration: "", params: [] }
            let mut pending: StagePending = stages.query(Parse, request.language, request.dialect, subject)
            let parsed: StageQueryResult = pending.finish()
            match parsed.status {
                case Ready: ()
                else: return [valkyrie_session_error("valkyrie.parse.unavailable", file)]
            }
            if parsed.revision.is_none() || !reads.observe_child(parsed.observations) {
                return [valkyrie_session_error("valkyrie.parse.stale", file)]
            }
            if session_has_errors(parsed.diagnostics) { return parsed.diagnostics }
            let module: Option<ValkyrieModule> = parses.resolve(file, parsed.reference)
            if module.is_none() {
                return [valkyrie_session_error("valkyrie.parse.unavailable", file)]
            }
            let observed: [SessionSourceRead] = parsed.observations.sources
            if observed.length() != 1 || !session_same_file(observed⁅0⁆.file, file) || observed⁅0⁆.observed.is_none() {
                return [valkyrie_session_error("valkyrie.parse.missing_source", file)]
            }
            let original: SessionSource = observed⁅0⁆.observed.unwrap()
            units.push(ValkyrieSourceUnit { package_name: name.unwrap(), path: file.path, source: original.text })
            ids.push(id)
            modules.push(module.unwrap())
            index = index + 1
        }
        if store.stage_log {
            valkyrie_stage_trace("valkyrie.stage parse_queries.package.end package={id} files={files.length()}")
        }
        package_index = package_index + 1
    }
    if units.length() == 0 {
        return [valkyrie_session_error("valkyrie.parse.no_sources", request.file)]
    }
    if store.stage_log {
        valkyrie_stage_trace("valkyrie.stage parse_queries.end {std.io.monotonic() - parse_started}ms units={units.length()}")
    }
    let instances: Option<usize> = session_work_budget(reads.option("valkyrie.specialization_budget"), valkyrie_default_instance_budget())
    if instances.is_none() {
        return [valkyrie_request_diagnostic("check", "valkyrie.check.invalid_instance_budget", request.file)]
    }
    let applications: Option<usize> = session_work_budget(reads.option("valkyrie.type_application_budget"), valkyrie_default_application_budget())
    if applications.is_none() {
        return [valkyrie_request_diagnostic("check", "valkyrie.check.invalid_type_application_budget", request.file)]
    }
    let result: ValkyrieCompileResult = valkyrie_analyze_modules(
        units.to_array(), modules.to_array(), ids.to_array(), edges.to_array(), store.stage_log, demand,
        instances.unwrap(), applications.unwrap(), store._extensions)
    if !result.success {
        let error: ValkyrieCompileError = result.error
        let mut original: Option<SessionSource> = None
        if error.package_id != "" && error.path != "" {
            original = reads.source(SessionFileId { package_id: error.package_id, path: error.path })
        }
        return [valkyrie_session_diagnostic(error, original)]
    }
    if request.is_package() {
        store.publish(root, reads.observations(), ValkyrieVerifiedModules {
            origins: result.origins,
            roots: demand.roots.to_array(),
            module_package_ids: result.module_package_ids, mir_modules: result.mir_modules,
            type_applications: result.type_applications,
            type_hosts: result.type_hosts,
            instances: result.instances, provider_candidates: result.provider_candidates
        })
    }
    return []
}

micro valkyrie_check_provider(stages: StageQueryService, parses: ValkyrieParseStore, store: ValkyrieCheckStore) -> SessionProvider {
    return SessionProvider {
        language: "valkyrie", dialect: "", implementation: "nyar.language.valkyrie.check", version: 21,
        run: micro(mut reads: SessionReads, request: SessionRequest) -> [SessionDiagnostic] {
            return valkyrie_session_check(reads, request, stages, parses, store)
        }
    }
}

micro valkyrie_register_frontend(mut session: NyarSession, store: ValkyrieCheckStore) -> bool {
    let parses: ValkyrieParseStore = ValkyrieParseStore::new()
    if !session.register_stage(StageProvider {
        stage: Parse, language: "valkyrie", dialect: "", owner: "nyar.language.valkyrie", version: 9,
        run: micro(mut reads: SessionReads, query: StageQuery) -> StageQueryResult {
            return valkyrie_parse_source(reads, query.request.file, parses)
        }
    }) { return false }
    return session.register_check(valkyrie_check_provider(session.stage_service(), parses, store))
}
