namespace nyar.language.valkyrie.test;

using nyar;
using nyar.language.valkyrie;

micro valkyrie_session_fixture(revision: u64, dep: utf8, unrelated: utf8, arch: utf8) -> SessionInput {
    let root: SessionSource = SessionSource {
        file: SessionFileId { package_id: "app", path: "source/main.v" }, version: 1,
        text: r"""namespace app;
using math.{pick};
[export]
micro run(value: i64) -> i64 { return pick(value) }
"""
    }
    let dependency: SessionSource = SessionSource {
        file: SessionFileId { package_id: "math#1", path: "source/main.v" }, version: 3, text: dep
    }
    let other: SessionSource = SessionSource {
        file: SessionFileId { package_id: "math#2", path: "source/main.v" }, version: 5, text: unrelated
    }
    return SessionInput {
        link_sources: [],
        demand: FullCheck,
        revision: revision, packages: ["app", "math#1", "math#2"], sources: [root, dependency, other],
        edges: [SessionEdge { from_package: "app", local_name: "math", to_package: "math#1" }],
        options: [SessionOption { name: "arch_tag", value: arch },
                  SessionOption { name: "package_name.app", value: "app" },
                  SessionOption { name: "package_name.math#1", value: "math" }]
    }
}

micro session_with_budget(base: SessionInput, revision: u64, budget: utf8) -> SessionInput {
    return SessionInput {
        link_sources: [],
        demand: base.demand, revision: revision, packages: base.packages, sources: base.sources, edges: base.edges,
        options: [SessionOption { name: "arch_tag", value: "arm" },
                  SessionOption { name: "package_name.app", value: "app" },
                  SessionOption { name: "package_name.math#1", value: "math" },
                  SessionOption { name: "valkyrie.specialization_budget", value: budget }]
    }
}

micro valkyrie_session_probe() -> i64 {
    let valid: utf8 = r"""namespace math;
[export]
micro pick(value: i64) -> i64 { return value }
"""
    let broken: utf8 = r"""namespace math;
# π
[export]
micro pick(value: i64) -> i64 { return missing }
"""
    let input: SessionInput = valkyrie_session_fixture(1, valid, "???", "arm")
    let mut session: NyarSession = nyar_session_create(input)
    let store: ValkyrieCheckStore = ValkyrieCheckStore::new()
    if !valkyrie_register_frontend(session, store) { return -1 }
    let request: SessionPackageRequest = SessionPackageRequest { language: "valkyrie", dialect: "", root_package_id: "app" }
    let first: SessionBuildGate = session.check_for_build(request)
    if first.input.is_none() || first.check.reused || session.stage_stats().recomputes != 2 { return -2 }
    if store.checked(input, "app").is_none() || store.checked(input, "math#1").is_some() { return -3 }
    let packages: [utf8] = store.checked(input, "app").unwrap().module_package_ids
    if packages.length() != 2 || packages⁅0⁆ != "app" || packages⁅1⁆ != "math#1" { return -12 }
    let next: SessionInput = valkyrie_session_fixture(2, valid, "", "wasm32")
    if !session.install(next) || !session.check_for_build(request).check.reused { return -4 }
    if store.checked(next, "app").is_none() { return -5 }
    let changed: SessionInput = valkyrie_session_fixture(3, broken, "", "wasm32")
    if !session.install(changed) || store.checked(changed, "app").is_some() { return -6 }
    let blocked: SessionBuildGate = session.check_for_build(request)
    if blocked.input.is_some() || blocked.check.reused || blocked.check.value.is_none() { return -7 }
    let errors: [SessionDiagnostic] = blocked.check.value.unwrap()
    if errors.length() != 1 || errors⁅0⁆.location.is_none() || errors⁅0⁆.stage != "typecheck" { return -8 }
    let loc: SessionLocation = errors⁅0⁆.location.unwrap()
    if loc.file.package_id != "math#1" || loc.version != 3 || loc.line != 4 { return -9 }
    if !session_valid_byte_range(broken, loc.start, loc.end) || broken.byte_at(loc.start) != 109 { return -10 }
    let stats: StageQueryStats = session.stage_stats()
    if stats.recomputes != 3 || stats.hits != 1 { return -11 }
    let template: utf8 = r"""namespace math;
<% match arch %>
<% case "arm" %>
structure Item { value: i64 }
micro identity<T>(x: T) -> T { return x }
[export]
micro pick(value: i64) -> i64 {
    let item: Item = Item { value: value }
    let chosen: Item = identity(item)
    return chosen.value
}
<% else %>
micro invalid(
<% end match %>
"""
    let selected: SessionInput = valkyrie_session_fixture(4, template, "", "arm")
    if !session.install(selected) || session.check_for_build(request).input.is_none() { return -13 }
    let specialized: [utf8] = store.checked(selected, "app").unwrap().module_package_ids
    if specialized.length() != 3 || specialized⁅2⁆ != "math#1" { return -14 }
    let wrong: SessionInput = valkyrie_session_fixture(5, template, "", "wasm32")
    if !session.install(wrong) || store.checked(wrong, "app").is_some() { return -15 }
    let rejected: SessionBuildGate = session.check_for_build(request)
    if rejected.input.is_some() || rejected.check.value.is_none() { return -16 }
    if rejected.check.value.unwrap()⁅0⁆.stage != "parse" || session.stage_stats().hits != 3 { return -17 }
    let limited: SessionInput = session_with_budget(selected, 6, "0")
    if !session.install(limited) || store.checked(limited, "app").is_some() { return -18 }
    let exhausted: SessionBuildGate = session.check_for_build(request)
    if exhausted.input.is_some() || exhausted.check.value.is_none() || exhausted.check.value.unwrap()⁅0⁆.code != "valkyrie.typecheck.specialization_limit" { return -19 }
    let parses: usize = session.stage_stats().recomputes
    let allowed: SessionInput = session_with_budget(selected, 7, "1")
    if !session.install(allowed) || session.check_for_build(request).input.is_none() { return -20 }
    if store.checked(allowed, "app").unwrap().instances.length() != 1 || session.stage_stats().recomputes != parses { return -21 }
    let invalid: SessionInput = session_with_budget(selected, 8, "-1")
    if !session.install(invalid) { return -22 }
    let denied: SessionBuildGate = session.check_for_build(request)
    if denied.input.is_some() || denied.check.value.is_none() || denied.check.value.unwrap()⁅0⁆.code != "valkyrie.check.invalid_instance_budget" { return -23 }
    return 42
}

[test]
micro `package check observes only reachable files and shares checked modules with projection`() {
    if valkyrie_session_probe() != 42 { panic("session check failed") }
}
