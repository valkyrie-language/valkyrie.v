namespace nyar.test;

using nyar;
using std.types.{Option, Some, None};

micro stage_fixture(revision: u64, text: utf8) -> SessionInput {
    let file: SessionFileId = SessionFileId { package_id: "app", path: "lib.v" }
    return SessionInput {
        link_sources: [],
        demand: FullCheck,
        revision: revision, packages: ["app"], edges: [], options: [],
        sources: [SessionSource { file: file, version: 1, text: text }]
    }
}

micro stage_subject(name: utf8) -> StageSubject {
    return StageSubject { package_id: "app", file_path: "lib.v", declaration: name, params: [] }
}

micro stage_ref(name: utf8) -> StageResultRef {
    return StageResultRef { owner: "demo", handle: name }
}

micro stage_fixture_provider(stage: QueryStage) -> StageProvider {
    return StageProvider {
        stage: stage, language: "demo", dialect: "", owner: "demo", version: 1,
        run: micro(mut reads: SessionReads, query: StageQuery) -> StageQueryResult {
            let name: utf8 = query.subject.declaration
            let mut children: [StageResultRef] = []
            if name == "index" || name == "sibling" {
                reads.option("shared")
                if name == "index" { reads.source(query.request.file) }
            }
            if name == "negative" { reads.read_indexed_decl_space("app", "x", "", None, stage_ref("index")) }
            if name == "unproven" { reads.read_decl_space("app", "x", "", None) }
            if name == "parent" { children = [stage_ref("negative")] }
            if name == "orphan" { children = [stage_ref("missing")] }
            return StageQueryResult {
                stage: stage, status: Ready, revision: None, reference: stage_ref(name), diagnostics: [],
                summary: name, depends_on: children, observations: reads.observations(), reused: false
            }
        }
    }
}

micro stage_run(mut service: StageQueryService, stage: QueryStage, name: utf8) -> StageQueryResult {
    let mut pending: StagePending = service.query(stage, "demo", "", stage_subject(name))
    return pending.finish()
}

micro stage_invalidation_probe() -> i64 {
    let mut workspace: SessionWorkspace = SessionWorkspace::new()
    let mut service: StageQueryService = StageQueryService::new(workspace)
    if !workspace.install(stage_fixture(1, "")) { return -1 }
    if !service.register(stage_fixture_provider(DeclIndex)) || !service.register(stage_fixture_provider(MemberCandidates)) { return -2 }
    let mut pending: StagePending = service.query(DeclIndex, "demo", "", stage_subject("index"))
    pending.cancel()
    match pending.finish().status { case Cancelled: () else: return -3 }
    match pending.finish().status { case Finished: () else: return -4 }
    let mut late: StagePending = service.query(DeclIndex, "demo", "", stage_subject("index"))
    if !workspace.install(stage_fixture(2, "")) { return -5 }
    match late.finish().status { case Stale: () else: return -6 }
    if service.stats().memos != 0 || service.stats().recomputes != 0 { return -7 }
    let absent: StageQueryResult = stage_run(service, MemberCandidates, "unproven")
    if absent.observations.matches(stage_fixture(2, "")) || stage_run(service, MemberCandidates, "unproven").reused { return -8 }
    match stage_run(service, MemberCandidates, "orphan").status { case InvalidOutput: () else: return -9 }
    if service.stats().memos != 0 { return -10 }
    stage_run(service, DeclIndex, "index")
    stage_run(service, DeclIndex, "sibling")
    stage_run(service, MemberCandidates, "negative")
    stage_run(service, MemberCandidates, "parent")
    if !stage_run(service, MemberCandidates, "parent").reused { return -11 }
    let source: DependencyId = DependencyId { kind: Source, package_id: "app", local: "lib.v", detail: "" }
    if service.invalidate(source) != 3 || service.invalidate(source) != 0 { return -12 }
    if !stage_run(service, DeclIndex, "sibling").reused { return -13 }
    if stage_run(service, DeclIndex, "index").reused || stage_run(service, MemberCandidates, "negative").reused { return -14 }
    stage_run(service, MemberCandidates, "parent")
    if !workspace.install(stage_fixture(3, "new declaration")) { return -15 }
    match stage_run(service, MemberCandidates, "parent").status { case InvalidOutput: () else: return -16 }
    if stage_run(service, DeclIndex, "index").reused { return -17 }
    if stage_run(service, MemberCandidates, "negative").reused || stage_run(service, MemberCandidates, "parent").reused { return -18 }
    let session: NyarSession = nyar_session_for_workspace(workspace)
    let file: SessionFileId = SessionFileId { package_id: "app", path: "lib.v" }
    let duplicate: SessionSource = SessionSource { file: file, version: 4, text: "replacement" }
    if workspace.install(SessionInput { link_sources: [], demand: FullCheck, revision: 4, packages: ["app"], edges: [], options: [], sources: [duplicate, duplicate] }) { return -22 }
    let revision: u64 = session.next_revision()
    if revision != 4 { return -23 }
    let same: SessionSource = session.frozen_source(file, "new declaration", revision)
    let changed: SessionSource = session.frozen_source(file, "replacement", revision)
    if same.version != 1 || changed.version != revision { return -24 }
    if !workspace.install(SessionInput { link_sources: [], demand: FullCheck, revision: revision, packages: ["app"], edges: [], options: [], sources: [] }) { return -25 }
    let restored: SessionSource = session.frozen_source(file, "new declaration", session.next_revision())
    if restored.version != 5 { return -26 }
    let mut graph: InvalidationGraph = InvalidationGraph::new()
    let replacement: DependencyId = DependencyId { kind: Source, package_id: "app", local: "new.v", detail: "" }
    if !graph.record(1, stage_output(stage_ref("a")), [source]) { return -19 }
    if !graph.record(1, stage_output(stage_ref("b")), [replacement]) { return -20 }
    if graph.invalidate(source) != 0 || graph.invalidate(replacement) != 1 { return -21 }
    return 42
}

[test]
micro `stage invalidation follows committed children without invalidating siblings`() {
    if stage_invalidation_probe() != 42 { panic("stage invalidation failed") }
}
