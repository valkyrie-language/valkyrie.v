namespace nyar.test;

using nyar;
using std.types.{Option, Some, None};

micro session_test_id(package_id: utf8) -> SessionFileId {
    return SessionFileId { package_id: package_id, path: "main.demo" }
}

micro session_test_request(package_id: utf8) -> SessionRequest {
    return SessionRequest { language: "demo", dialect: "v1", file: session_test_id(package_id), range: None }
}

micro session_test_source(package_id: utf8, version: u64, text: utf8) -> SessionSource {
    return SessionSource { file: session_test_id(package_id), version: version, text: text }
}

micro session_test_snapshot(revision: u64, dep_version: u64, dep_text: utf8, edges: [SessionEdge]) -> SessionInput {
    return SessionInput {
        link_sources: [],
        demand: FullCheck,
        revision: revision,
        packages: ["app#1", "lib#1", "lib#2", "unrelated#1"],
        sources: [
            session_test_source("app#1", 1, "import"),
            session_test_source("unrelated#1", 1, "ok"),
            session_test_source("lib#1", dep_version, dep_text),
            session_test_source("lib#2", 1, "ok")
        ],
        edges: edges,
        options: [SessionOption { name: "enabled", value: "yes" }]
    }
}

micro session_test_check(mut reads: SessionReads, request: SessionRequest) -> [SessionDiagnostic] {
    let file: SessionSource = reads.source(request.file).unwrap()
    if file.text != "import" {
        return []
    }
    if reads.option("enabled").unwrap() != "yes" {
        return []
    }
    let dep: Option<utf8> = reads.dependency(file.file.package_id, "lib")
    let mut error_source: SessionSource = file
    let mut code: utf8 = "missing-import"
    if dep.is_some() {
        error_source = reads.source(session_test_id(dep.unwrap())).unwrap()
        if error_source.text == "ok" {
            return []
        }
        code = "invalid-declaration"
    }
    let location: SessionLocation = SessionLocation {
        file: error_source.file, version: error_source.version, start: 0, end: 1, line: 1, column: 1
    }
    return [SessionDiagnostic {
        owner: "demo", stage: "check", code: code, severity: Error,
        arguments: [SessionOption { name: "import", value: "lib" }], location: Some(location), related: []
    }]
}

# Returns the actual provider-call count on success; negative values locate a failing assertion.
micro session_test_run() -> i64 {
    let mut workspace: SessionWorkspace = SessionWorkspace::new()
    let mut check: SessionService = SessionService::new(workspace)
    let app: SessionRequest = session_test_request("app#1")
    let unrelated: SessionRequest = session_test_request("unrelated#1")
    let edge: SessionEdge = SessionEdge { from_package: "app#1", local_name: "lib", to_package: "lib#1" }
    if !workspace.install(session_test_snapshot(1, 1, "bad", [edge])) { return -1 }

    let mut missing: SessionPending = check.prepare(app)
    if !session_test_missing(missing.finish().status) || check.provider_calls() != 0 { return -2 }
    let provider: SessionProvider = SessionProvider {
        language: "demo", dialect: "v1", implementation: "demo-check", version: 1,
        run: micro(mut reads: SessionReads, request: SessionRequest) -> [SessionDiagnostic] {
            return nyar.test.session_test_check(reads, request)
        }
    }
    if !check.register(provider) || check.register(provider) { return -3 }

    let mut first: SessionPending = check.prepare(app)
    let result: SessionQueryResult = first.finish()
    if !session_test_ready(result.status) || result.reused || result.value.unwrap().length() != 1 { return -4 }
    let diagnostic: SessionDiagnostic = result.value.unwrap()⁅0⁆
    if diagnostic.owner != "demo" || diagnostic.code != "invalid-declaration" || diagnostic.stage != "check" { return -5 }
    let location: SessionLocation = diagnostic.location.unwrap()
    if location.file.package_id != "lib#1" || location.file.path != "main.demo" || location.version != 1 || diagnostic.arguments⁅0⁆.value != "lib" { return -6 }
    let mut same: SessionPending = check.prepare(app)
    if !same.finish().reused || check.provider_calls() != 1 { return -7 }
    let mut independent: SessionPending = check.prepare(unrelated)
    if independent.finish().value.unwrap().length() != 0 || check.provider_calls() != 2 { return -8 }

    if !workspace.install(session_test_snapshot(2, 2, "ok", [edge])) { return -9 }
    let mut changed: SessionPending = check.prepare(app)
    changed.cancel()
    let cancelled: SessionQueryResult = changed.finish()
    if !session_test_cancelled(cancelled.status) || cancelled.value.is_some() || check.provider_calls() != 2 { return -10 }
    let mut old: SessionPending = check.prepare(app)
    if check.provider_calls() != 2 { return -11 }

    if !workspace.install(session_test_snapshot(3, 3, "bad", [])) { return -12 }
    let mut fresh: SessionPending = check.prepare(app)
    let updated: SessionQueryResult = fresh.finish()
    if updated.value.unwrap()⁅0⁆.code != "missing-import" || check.provider_calls() != 3 { return -13 }
    let stale: SessionQueryResult = old.finish()
    if !session_test_stale(stale.status) || stale.value.is_some() { return -14 }
    let mut recheck: SessionPending = check.prepare(app)
    let mut unaffected: SessionPending = check.prepare(unrelated)
    if !recheck.finish().reused || !unaffected.finish().reused || check.provider_calls() != 3 { return -15 }

    let alias: SessionEdge = SessionEdge { from_package: "app#1", local_name: "lib", to_package: "lib#2" }
    if !workspace.install(session_test_snapshot(4, 3, "bad", [alias])) { return -16 }
    let mut restored: SessionPending = check.prepare(app)
    if restored.finish().value.unwrap().length() != 0 || check.provider_calls() != 4 { return -17 }
    let mut still_unaffected: SessionPending = check.prepare(unrelated)
    if !still_unaffected.finish().reused || check.provider_calls() != 4 { return -18 }
    return check.provider_calls() as i64
}

[test]
micro `independent provider observes revisions dependencies and cancellation`() {
    if session_test_run() != 4 {
        panic("session query contract failed")
    }
}

micro session_test_missing(status: SessionQueryStatus) -> bool {
    match status {
        case MissingProvider:
            return true
        else:
            return false
    }
}

micro session_test_ready(status: SessionQueryStatus) -> bool {
    match status {
        case Ready:
            return true
        else:
            return false
    }
}

micro session_test_cancelled(status: SessionQueryStatus) -> bool {
    match status {
        case Cancelled:
            return true
        else:
            return false
    }
}

micro session_test_stale(status: SessionQueryStatus) -> bool {
    match status {
        case Stale:
            return true
        else:
            return false
    }
}
