namespace nyar.test;

using nyar;
using std.types.{Some, None};

micro session_project_input(revision: u64, edges: [SessionEdge], extra: [SessionSource]) -> SessionInput {
    let root: SessionFileId = SessionFileId { package_id: "app#1", path: "source/main.v" }
    let first: SessionFileId = SessionFileId { package_id: "lib#1", path: "source/main.v" }
    let second: SessionFileId = SessionFileId { package_id: "lib#2", path: "source/main.v" }
    let sources: [SessionSource] = [
        SessionSource { file: second, version: 31, text: "unused" },
        SessionSource { file: first, version: 17, text: "math" },
        SessionSource { file: root, version: 2, text: "app" }
    ]
    return SessionInput {
        link_sources: [],
        demand: FullCheck,
        revision: revision, packages: ["lib#2", "lib#1", "app#1"], edges: edges,
        sources: sources ++ extra, options: []
    }
}

micro session_project_diagnostics(mut reads: SessionReads, request: SessionRequest) -> [SessionDiagnostic] {
    if !request.is_package() { return [] }
    let projects: [utf8] = nyar.session_project_packages(reads, request.file.package_id)
    if projects.length() < 3 { return [] }
    let files: [SessionFileId] = reads.package_files("lib#2")
    if files.length() < 2 { return [] }
    let file: SessionSource = reads.source(files⁅1⁆).unwrap()
    let loc: SessionLocation = SessionLocation { file: file.file, version: file.version, start: 0, end: 1, line: 1, column: 1 }
    return [SessionDiagnostic { owner: "demo", code: "extra", stage: "parse", severity: Error, arguments: [], location: Some(loc), related: [] }]
}

micro session_project_test_run() -> i64 {
    let mut work: SessionWorkspace = SessionWorkspace::new()
    let mut check: SessionService = SessionService::new(work)
    let root: SessionPackageRequest = SessionPackageRequest { language: "demo", dialect: "", root_package_id: "app#1" }
    let file: SessionRequest = SessionRequest {
        language: "demo", dialect: "", range: None, file: SessionFileId { package_id: "app#1", path: "source/main.v" }
    }
    let a: SessionEdge = SessionEdge { from_package: "app#1", local_name: "math", to_package: "lib#1" }
    let b: SessionEdge = SessionEdge { from_package: "lib#1", local_name: "numbers", to_package: "lib#2" }
    let c: SessionEdge = SessionEdge { from_package: "lib#2", local_name: "back", to_package: "lib#1" }
    if !work.install(session_project_input(1, [a], [])) { return -1 }
    if !check.register(SessionProvider {
        language: "demo", dialect: "", implementation: "projects", version: 1,
        run: micro(mut reads: SessionReads, request: SessionRequest) -> [SessionDiagnostic] {
            return nyar.test.session_project_diagnostics(reads, request)
        }
    }) { return -2 }
    let mut only_file: SessionPending = check.prepare(file)
    let mut two_packages: SessionPending = check.prepare_package(root)
    if only_file.finish().reused || two_packages.finish().reused || check.provider_calls() != 2 { return -3 }

    if !work.install(session_project_input(2, [a, b, c], [])) { return -4 }
    let mut three_packages: SessionPending = check.prepare_package(root)
    if three_packages.finish().reused || check.provider_calls() != 3 { return -5 }
    let mut same_file: SessionPending = check.prepare(file)
    if !same_file.finish().reused { return -6 }

    let extra: SessionSource = SessionSource {
        file: SessionFileId { package_id: "lib#2", path: "source/extra.v" }, version: 41, text: "!"
    }
    if !work.install(session_project_input(3, [a, b, c], [extra])) { return -7 }
    let mut with_extra: SessionPending = check.prepare_package(root)
    let result: SessionQueryResult = with_extra.finish()
    let loc: SessionLocation = result.value.unwrap()⁅0⁆.location.unwrap()
    if result.reused || loc.file.package_id != "lib#2" || loc.version != 41 { return -8 }
    let mut same: SessionPending = check.prepare_package(root)
    if !same.finish().reused { return -9 }
    let mut missing: SessionPending = check.prepare_package(SessionPackageRequest { language: "demo", dialect: "", root_package_id: "missing" })
    match missing.finish().status {
        case MissingPackage:
            return check.provider_calls() as i64
        else:
            return -10
    }
}

[test]
micro `package checks observe transitive edges and newly added files`() {
    if session_project_test_run() != 4 { panic("package query contract failed") }
}
