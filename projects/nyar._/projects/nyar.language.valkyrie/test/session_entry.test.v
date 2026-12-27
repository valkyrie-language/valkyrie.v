namespace nyar.language.valkyrie.test;

using nyar;
using nyar.language.valkyrie;

micro entry_fixture(revision: u64, intent: SessionDemand, source: utf8) -> SessionInput {
    return SessionInput {
        link_sources: [],
        revision: revision, demand: intent, packages: ["app"], edges: [],
        sources: [SessionSource { file: SessionFileId { package_id: "app", path: "app.v" }, version: 1, text: source }],
        options: [SessionOption { name: "package_name.app", value: "app" }]
    }
}

micro entry_check(mut session: NyarSession, intent: SessionDemand, source: utf8) -> utf8 {
    let input: SessionInput = entry_fixture(session.next_revision(), intent, source)
    if !session.install(input) { return "install failed" }
    let request: SessionPackageRequest = SessionPackageRequest { language: "valkyrie", dialect: "", root_package_id: "app" }
    let gate: SessionBuildGate = session.check_for_build(request)
    if gate.input.is_some() { return "ok" }
    return session_gate_diagnostics(gate)⁅0⁆.code
}

micro entry_probe() -> i64 {
    let mut session: NyarSession = nyar_session_empty()
    let store: ValkyrieCheckStore = ValkyrieCheckStore::new()
    if !valkyrie_register_frontend(session, store) { return -1 }
    let body: utf8 = r"""namespace app;
[main] micro start() -> i64 { return missing }
[test] micro first() -> i64 { return 12 }
[test] micro second() -> i64 { return missing }
[export] micro value() -> i64 { return 42 }
private micro hidden() -> i64 { return 9 }
micro choose(x: i64) -> i64 { return x }
micro choose(x: bool) -> i64 { return 1 }
"""
    if entry_check(session, LibraryExports, body) != "ok" { return -2 }
    if entry_check(session, ProgramEntry, body) == "ok" { return -3 }
    if entry_check(session, NamedEntry { name: "value" }, body) != "ok" { return -4 }
    if entry_check(session, NamedEntry { name: "absent" }, body) != "valkyrie.bind.missing_entry" { return -5 }
    if entry_check(session, NamedEntry { name: "hidden" }, body) != "valkyrie.bind.missing_entry" { return -6 }
    if entry_check(session, NamedEntry { name: "app.choose" }, body) != "valkyrie.bind.ambiguous_entry" { return -7 }
    if entry_check(session, NamedTest { name: "first" }, body) != "ok" { return -8 }
    if entry_check(session, NamedTest { name: "value" }, body) != "valkyrie.bind.missing_entry" { return -9 }
    if entry_check(session, AllTests, body) == "ok" { return -10 }
    if entry_check(session, NoEntries, body) != "ok" { return -11 }
    if entry_check(session, UnspecifiedDemand, body) != "valkyrie.check.missing_demand" { return -12 }
    if entry_check(session, FullCheck, body) == "ok" { return -13 }
    let calls: usize = session.check_service().provider_calls()
    if entry_check(session, LibraryExports, body) != "ok" { return -17 }
    if entry_check(session, NamedTest { name: "first" }, body) != "ok" { return -18 }
    if session.check_service().provider_calls() != calls { return -19 }
    if session.stage_stats().recomputes != 1 { return -14 }
    let two: utf8 = r"""namespace app;
[main] micro one() -> i64 { return 1 }
[main] micro two() -> i64 { return 2 }
"""
    if entry_check(session, ProgramEntry, two) != "valkyrie.bind.ambiguous_entry" { return -15 }
    if entry_check(session, ProgramEntry, "namespace app;") != "valkyrie.bind.missing_entry" { return -16 }
    return 42
}

[test]
micro `typed roots are bound before checking reachable bodies`() {
    if entry_probe() != 42 { panic("entry resolution failed") }
}
