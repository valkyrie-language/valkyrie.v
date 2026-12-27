namespace nyar.test;

using nyar;
using std.types.{Some, None};

micro session_lint_snapshot(revision: u64, level: utf8, first: SessionFileId, second: SessionFileId) -> SessionInput {
    return SessionInput {
        link_sources: [],
        demand: FullCheck,
        revision: revision, packages: ["pkg"], edges: [],
        sources: [
            SessionSource { file: first, version: 1, text: "!" },
            SessionSource { file: second, version: 1, text: "ok" }
        ],
        options: [SessionOption { name: "demo.lint.level", value: level }]
    }
}

micro session_lint_test_run() -> i64 {
    let mut workspace: SessionWorkspace = SessionWorkspace::new()
    let mut lint: SessionLint = SessionLint::new(workspace)
    let first: SessionFileId = SessionFileId { package_id: "pkg", path: "first.demo" }
    let second: SessionFileId = SessionFileId { package_id: "pkg", path: "second.demo" }
    let a: SessionRequest = SessionRequest { language: "demo", dialect: "", file: first, range: None }
    let b: SessionRequest = SessionRequest { language: "demo", dialect: "", file: second, range: None }
    if !workspace.install(session_lint_snapshot(1, "warn", first, second)) { return -1 }
    let mut missing: SessionPending = lint.prepare(a)
    match missing.finish().status {
        case MissingProvider:
            if lint.provider_calls() != 0 { return -2 }
        else:
            return -3
    }
    let provider: SessionProvider = SessionProvider {
        language: "demo", dialect: "", implementation: "demo", version: 1,
        run: micro(mut reads: SessionReads, request: SessionRequest) -> [SessionDiagnostic] {
            let file: SessionSource = reads.source(request.file).unwrap()
            if file.text != "!" { return [] }
            if reads.option("demo.lint.level").unwrap() != "warn" { return [] }
            let loc: SessionLocation = SessionLocation { file: file.file, version: file.version, start: 0, end: 1, line: 1, column: 1 }
            return [SessionDiagnostic { owner: "demo", code: "demo.bang", stage: "lint", severity: Warning, arguments: [], location: Some(loc), related: [] }]
        }
    }
    if !lint.register(provider) { return -4 }
    let mut lint_a: SessionPending = lint.prepare(a)
    let mut lint_b: SessionPending = lint.prepare(b)
    if lint_a.finish().value.unwrap()⁅0⁆.code != "demo.bang" || lint_b.finish().value.unwrap().length() != 0 { return -5 }

    # Register the identical provider identity for check on the same snapshot.
    let mut check: SessionService = SessionService::new(workspace)
    if !check.register(SessionProvider {
        language: "demo", dialect: "", implementation: "demo", version: 1,
        run: micro(mut reads: SessionReads, request: SessionRequest) -> [SessionDiagnostic] { return [] }
    }) { return -6 }
    if check.provider_calls() != 0 || lint.provider_calls() != 2 { return -7 }
    let mut check_a: SessionPending = check.prepare(a)
    if check_a.finish().value.unwrap().length() != 0 { return -8 }

    if !workspace.install(session_lint_snapshot(2, "off", first, second)) { return -9 }
    let mut cancelled: SessionPending = lint.prepare(a)
    cancelled.cancel()
    if cancelled.finish().value.is_some() || lint.provider_calls() != 2 { return -10 }
    let mut independent: SessionPending = lint.prepare(b)
    let mut check_again: SessionPending = check.prepare(a)
    if !independent.finish().reused || !check_again.finish().reused { return -11 }
    let mut changed: SessionPending = lint.prepare(a)
    let result: SessionQueryResult = changed.finish()
    if result.reused || result.value.unwrap().length() != 0 || lint.provider_calls() != 3 || check.provider_calls() != 1 { return -12 }
    return 3
}

[test]
micro `lint runs independently of check and only rechecks option readers`() {
    if session_lint_test_run() != 3 { panic("lint query contract failed") }
}
