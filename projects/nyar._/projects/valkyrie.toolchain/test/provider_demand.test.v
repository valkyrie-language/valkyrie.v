namespace valkyrie.toolchain.test;

using nyar;
using nyar.language.valkyrie;
using valkyrie.toolchain;
using std.types.{Fine, Fail};

micro gated_input(revision: u64, platform: utf8, extra: SessionOption) -> SessionInput {
    let app: utf8 = r"""namespace app;
[host_contract] micro pass<T>(x:T):T
[host_provider(app::pass)] [when(system = "windows")] private micro active<P>(x:P):P {return x}
[host_provider(app::pass)] [when(system = "linux")] private micro inactive<P>(x:P):P {return missing_platform}
[host_provider(app::pass)] [gate(feature = "experimental")] private micro opt<P>(x:P):P {return missing_feature}
[export] micro run(x:i64):i64 {return pass(x)}
"""
    return SessionInput {
        link_sources: [],
        revision: revision, demand: LibraryExports, packages: ["app", "std"],
        edges: [SessionEdge { from_package: "app", local_name: "std", to_package: "std" }],
        sources: [SessionSource { file: SessionFileId { package_id: "app", path: "app.v" }, version: 1, text: app },
            SessionSource { file: SessionFileId { package_id: "std", path: "primitive.v" }, version: 1,
                text: r"namespace std.primitive; [primitive(integer.signed(64))] structure i64 {}" }],
        options: [SessionOption { name: "package_name.app", value: "app" }, SessionOption { name: "package_name.std", value: "std" },
            SessionOption { name: "target", value: platform }, extra]
    }
}

micro provider_demand_probe() -> i64 {
    let mut session: NyarSession = nyar_session_empty()
    let store: ValkyrieCheckStore = ValkyrieCheckStore::with_body_query([], micro(mut reads: SessionReads, conditions: ProviderConditions) -> bool {
        return provider_body_required(reads, conditions)
    })
    if !valkyrie_register_frontend(session, store) { return -1 }
    let request: SessionPackageRequest = SessionPackageRequest { language: "valkyrie", dialect: "", root_package_id: "app" }
    let platform: utf8 = "x86_64-pc-windows-msvc"
    let other: SessionOption = SessionOption { name: "feature.other", value: "false" }
    let input: SessionInput = gated_input(session.next_revision(), platform, other)
    if !session.install(input) || session.check_for_build(request).input.is_none() { return -2 }
    if store.checked(input, "app").is_none() { return -3 }
    let checked: ValkyrieVerifiedModules = store.checked(input, "app").unwrap()
    if checked.provider_candidates.length() != 3 { return -4 }
    # Keep all candidate identities, but materialize only the contract and active provider.
    if checked.instances.length() != 2 || checked.mir_modules.length() != input.sources.length() + 2 { return -12 }
    let mut closed: usize = 0
    let mut candidate: usize = 0
    while candidate < checked.provider_candidates.length() {
        if checked.provider_candidates⁅candidate⁆.instances.is_some() { closed = closed + 1 }
        candidate = candidate + 1
    }
    if closed != 1 { return -14 }
    let mut m: usize = input.sources.length()
    while m < checked.mir_modules.length() {
        if checked.module_package_ids⁅m⁆ != "app" || checked.mir_modules⁅m⁆.name != "app.v" { return -13 }
        m = m + 1
    }
    let env: ProviderEnvironment = ProviderEnvironment { target: parse_target(platform).unwrap(), host: NodeApi, features: [] }
    match link_node_providers(checked, env) {
        case Fine(plan): if plan.bindings.length() != 1 { return -5 }
        case Fail(_): return -6
    }
    let unchanged: SessionInput = gated_input(session.next_revision(), platform, SessionOption { name: "feature.other", value: "true" })
    if !session.install(unchanged) || !session.check_for_build(request).check.reused { return -7 }
    let enabled: SessionInput = gated_input(session.next_revision(), platform, SessionOption { name: "feature.experimental", value: "true" })
    if !session.install(enabled) || store.checked(enabled, "app").is_some() { return -8 }
    let feature_gate: SessionBuildGate = session.check_for_build(request)
    if feature_gate.input.is_some() || feature_gate.check.reused { return -9 }
    let linux: SessionInput = gated_input(session.next_revision(), "x86_64-unknown-linux-gnu", other)
    if !session.install(linux) || store.checked(linux, "app").is_some() { return -10 }
    let linux_gate: SessionBuildGate = session.check_for_build(request)
    if linux_gate.input.is_some() || linux_gate.check.reused { return -11 }
    return 42
}

[test]
micro provider_demand_tracks_only_observed_options() {
    let result: i64 = provider_demand_probe()
    if result != 42 { panic("provider demand failed: {result}") }
}
