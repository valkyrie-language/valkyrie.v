namespace nyar.test;

using nyar;
using std.types.{Option, Some, None};

micro session_build_fixture(revision: u64, target_text: utf8, version: u64, third: bool) -> SessionInput {
    let app: SessionSource = SessionSource { file: SessionFileId { package_id: "app", path: "source/main.v" }, version: 1, text: "app" }
    let math: SessionSource = SessionSource { file: SessionFileId { package_id: "math#1", path: "source/main.v" }, version: 7, text: "ok" }
    let namesake: SessionSource = SessionSource {
        file: SessionFileId { package_id: "math#2", path: "source/main.v" }, version: version, text: target_text
    }
    let primary: SessionEdge = SessionEdge { from_package: "app", local_name: "math", to_package: "math#1" }
    let transitive: SessionEdge = SessionEdge { from_package: "math#1", local_name: "helper", to_package: "math#2" }
    if third {
        return SessionInput { link_sources: [], revision: revision, demand: LibraryExports, packages: ["math#2", "math#1", "app"], sources: [namesake, math, app], edges: [transitive, primary], options: [] }
    }
    return SessionInput { link_sources: [], revision: revision, demand: LibraryExports, packages: ["math#1", "app"], sources: [math, app], edges: [primary], options: [] }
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
    let mut cancelled: SessionPending = check.prepare_package(request)
    cancelled.cancel()
    if cancelled.finish().value.is_some() || check.provider_calls() != 1 { return -12 }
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

micro session_build_test_options(language: utf8, target: utf8) -> SessionBuildOptions {
    return SessionBuildOptions {
        language: language,
        dialect: "",
        product_name: "demo-product",
        target: target,
        host_abi: "win64",
        stage_log: false,
        locale_bundle: []
    }
}

micro session_build_test_provider_run() -> i64 {
    let mut work: SessionWorkspace = SessionWorkspace::new()
    let mut service: SessionService = SessionService::new(work)
    let request: SessionPackageRequest = SessionPackageRequest { language: "demo", dialect: "", root_package_id: "app" }

    if !work.install(session_build_fixture(1, "", 0, false)) { return -1 }
    if !service.register(SessionProvider {
        language: "demo", dialect: "", implementation: "build-gate", version: 1,
        run: micro(mut reads: SessionReads, request: SessionRequest) -> [SessionDiagnostic] {
            return nyar.test.session_build_fixture_check(reads, request)
        }
    }) { return -2 }
    if !service.register_build_provider(SessionBuildProvider {
        target: "x64-pe", host_abi: "win64",
        language: "demo", dialect: "", implementation: "demo.provider", version: 1,
        run: micro(request: SessionBuildRequest) -> BuildResult {
            return BuildResult {
                revision: Some(request.snapshot.revision),
                diagnostics: [],
                artifacts: [SessionBuildArtifact {
                    owner: "demo.provider", file_name: "demo.bin",
                    target: request.options.target,
                    format: "demo-bin",
                    bytes: [1 as u8, 2 as u8, 3 as u8],
                    metadata: [SessionOption { name: "entry", value: request.root_package_id }]
                }],
                statistics: [SessionBuildStatistic { name: "artifact-bytes", value: 3 as i64 }]
            }
        }
    }) { return -3 }
    if service.register_build_provider(SessionBuildProvider {
        target: "x64-pe", host_abi: "win64",
        language: "demo", dialect: "", implementation: "demo.duplicate", version: 2,
        run: micro(request: SessionBuildRequest) -> BuildResult {
            return BuildResult { revision: None, diagnostics: [], artifacts: [], statistics: [] }
        }
    }) { return -4 }

    let missing_gate: SessionBuildGate = service.check_for_build(request)
    let missing: BuildResult = service.build(missing_gate, session_build_test_options("other", "x64-pe"))
    if missing.artifacts.length() != 0 || missing.diagnostics.length() != 1 { return -5 }
    if missing.diagnostics⁅0⁆.code != "nyar.build.provider_missing" || missing.diagnostics⁅0⁆.owner != "nyar" { return -6 }

    let gate: SessionBuildGate = service.check_for_build(request)
    let mut foreign_work: SessionWorkspace = SessionWorkspace::new()
    if !foreign_work.install(session_build_fixture(1, "!", 1, true)) { return -18 }
    let mut foreign: SessionService = SessionService::new(foreign_work)
    let unverified: BuildResult = foreign.build(gate, session_build_test_options("demo", "x64-pe"))
    if unverified.artifacts.length() != 0 || unverified.diagnostics⁅0⁆.code != "nyar.build.gate_blocked" { return -19 }
    let other: BuildResult = service.build(gate, session_build_test_options("demo", "other"))
    if other.artifacts.length() != 0 || other.diagnostics⁅0⁆.code != "nyar.build.provider_missing" { return -17 }
    let built: BuildResult = service.build(gate, session_build_test_options("demo", "x64-pe"))
    if built.revision.unwrap() != 1 || built.diagnostics.length() != 0 { return -7 }
    if built.artifacts.length() != 1 || built.artifacts⁅0⁆.bytes.length() != 3 || built.artifacts⁅0⁆.target != "x64-pe" { return -8 }
    if built.artifacts⁅0⁆.format != "demo-bin" || built.artifacts⁅0⁆.metadata⁅0⁆.value != "app" { return -9 }
    if built.statistics.length() != 1 || built.statistics⁅0⁆.value != 3 { return -10 }

    if !work.install(session_build_fixture(2, "!", 29, true)) { return -11 }
    let expired: BuildResult = service.build(gate, session_build_test_options("demo", "x64-pe"))
    if expired.artifacts.length() != 0 || expired.diagnostics⁅0⁆.code != "nyar.build.stale" { return -16 }
    let blocked: SessionBuildGate = service.check_for_build(request)
    let rejected: BuildResult = service.build(blocked, session_build_test_options("demo", "x64-pe"))
    if rejected.artifacts.length() != 0 || rejected.diagnostics.length() == 0 { return -12 }
    if rejected.diagnostics⁅0⁆.owner != "demo" || rejected.diagnostics⁅0⁆.code != "unexpected-token" { return -13 }

    let stale_gate: SessionBuildGate = SessionBuildGate {
        check: SessionQueryResult { status: Stale, revision: Some(1), value: None, reused: false },
        input: None
    }
    let stale: BuildResult = service.build(stale_gate, session_build_test_options("demo", "x64-pe"))
    if stale.artifacts.length() != 0 || stale.diagnostics.length() != 1 { return -14 }
    if stale.diagnostics⁅0⁆.code != "nyar.build.gate_blocked" { return -15 }
    return 15
}

[test]
micro `build delegates only after a passing gate and reports missing providers`() {
    if session_build_test_provider_run() != 15 { panic("build provider contract failed") }
}
