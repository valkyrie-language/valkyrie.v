namespace nyar.test;

using nyar;
using std.types.{Some, None};

micro session_build_fixture(revision: u64, target_text: utf8, version: u64, third: bool) -> SessionInput {
    let app: SessionSource = SessionSource { file: SessionFileId { package_id: "app", path: "source/main.v" }, version: 1, text: "app" }
    let math: SessionSource = SessionSource { file: SessionFileId { package_id: "math#1", path: "source/main.v" }, version: 7, text: "ok" }
    let namesake: SessionSource = SessionSource {
        file: SessionFileId { package_id: "math#2", path: "source/main.v" }, version: version, text: target_text
    }
    let primary: SessionEdge = SessionEdge { from_package: "app", local_name: "math", to_package: "math#1" }
    let transitive: SessionEdge = SessionEdge { from_package: "math#1", local_name: "helper", to_package: "math#2" }
    if third {
        return SessionInput { revision: revision, packages: ["math#2", "math#1", "app"], sources: [namesake, math, app], edges: [transitive, primary], options: [] }
    }
    return SessionInput { revision: revision, packages: ["math#1", "app"], sources: [math, app], edges: [primary], options: [] }
}

micro session_build_fixture_check(mut reads: SessionReads, request: SessionRequest) -> [SessionDiagnostic] {
    let packages: [utf8] = nyar.session_project_packages(reads, request.file.package_id)
    let mut index: usize = 0
    while index < packages.length() {
        let source: SessionSource = reads.source(SessionFileId { package_id: packages⁅index⁆, path: "source/main.v" }).unwrap()
        if source.text == "!" || source.text == "?" {
            let loc: SessionLocation = SessionLocation { file: source.file, version: source.version, start: 0, end: 1, line: 1, column: 1 }
            let mut severity: SessionSeverity = Error
            if source.text == "?" { severity = Warning }
            return [SessionDiagnostic {
                owner: "demo", code: "unexpected-token", stage: "parse", severity: severity,
                arguments: [SessionOption { name: "token", value: source.text }], location: Some(loc), related: []
            }]
        }
        index = index + 1
    }
    return []
}

# The counter stands in for an emitter. Nothing is emitted by the check query.
class SessionBuildTestHost {
    _emits: usize
}

imply SessionBuildTestHost {
    micro new() -> Self { return SessionBuildTestHost { _emits: 0 } }

    micro emit(mut self, gate: SessionBuildGate) -> Option<u64> {
        if gate.input.is_none() { return None }
        let input: SessionBuildInput = gate.input.unwrap()
        if input.root_package_id != "app" { return None }
        self._emits = self._emits + 1
        return Some(input.snapshot.revision)
    }

    micro emits(self) -> usize { return self._emits }
}

micro session_build_test_run() -> i64 {
    let mut work: SessionWorkspace = SessionWorkspace::new()
    let mut check: SessionService = SessionService::new(work)
    let request: SessionPackageRequest = SessionPackageRequest { language: "demo", dialect: "", root_package_id: "app" }

    if !work.install(session_build_fixture(1, "", 0, false)) { return -1 }
    if check.check_for_build(request).input.is_some() { return -2 }
    if !check.register(SessionProvider {
        language: "demo", dialect: "", implementation: "build-gate", version: 1,
        run: micro(mut reads: SessionReads, request: SessionRequest) -> [SessionDiagnostic] {
            return nyar.test.session_build_fixture_check(reads, request)
        }
    }) { return -3 }
    let mut independent: SessionPending = check.prepare_package(request)
    if independent.finish().value.unwrap().length() != 0 || check.provider_calls() != 1 { return -4 }

    let mut host: SessionBuildTestHost = SessionBuildTestHost::new()
    let two: SessionBuildGate = check.check_for_build(request)
    if !two.check.reused || host.emit(two).unwrap() != 1 || check.provider_calls() != 1 { return -5 }
    if !work.install(session_build_fixture(2, "!", 29, true)) { return -6 }
    let blocked: SessionBuildGate = check.check_for_build(request)
    if blocked.check.reused || host.emit(blocked).is_some() || host.emits() != 1 { return -7 }
    let mut again: SessionPending = check.prepare_package(request)
    let same: SessionQueryResult = again.finish()
    let diagnostic: SessionDiagnostic = same.value.unwrap()⁅0⁆
    let loc: SessionLocation = diagnostic.location.unwrap()
    if !same.reused || check.provider_calls() != 2 || loc.file.package_id != "math#2" || loc.file.path != "source/main.v" || loc.version != 29 { return -8 }
    if diagnostic.code != blocked.check.value.unwrap()⁅0⁆.code || diagnostic.arguments⁅0⁆.value != "!" || loc.start != 0 || loc.end != 1 { return -9 }

    if !work.install(session_build_fixture(3, "?", 30, true)) { return -10 }
    let warning: SessionBuildGate = check.check_for_build(request)
    if warning.check.value.unwrap().length() != 1 || host.emit(warning).unwrap() != 3 || host.emits() != 2 { return -11 }
    return check.provider_calls() as i64
}

[test]
micro `build and check share package legality before calling the target adapter`() {
    if session_build_test_run() != 3 { panic("build gate contract failed") }
}
