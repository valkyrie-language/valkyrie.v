namespace valkyrie.toolchain.test;

using nyar;
using nyar.language.valkyrie;
using valkyrie.toolchain;
using std.types.{Some, None, Fine, Fail};

micro closed_provider_probe() -> i64 {
    let mut session: NyarSession = nyar_session_empty()
    let store: ValkyrieCheckStore = ValkyrieCheckStore::new()
    if !valkyrie_register_frontend(session, store) { return -1 }
    let source: utf8 = r"""namespace app;
structure Left {}
structure Right {}
structure Value {}
[host_contract] micro pass<T>(x:Value):Value
[host_provider(app::pass)] private micro provide<U>(x:Value):Value { return x }
[export] micro run(x:Value):Value { return pass::<Left>(pass::<Right>(x)) }
"""
    let input: SessionInput = SessionInput {
        link_sources: [],
        revision: session.next_revision(), demand: LibraryExports, packages: ["app"], edges: [],
        sources: [SessionSource { file: SessionFileId { package_id: "app", path: "app.v" }, version: 1, text: source }],
        options: [SessionOption { name: "package_name.app", value: "app" }]
    }
    if !session.install(input) { return -2 }
    let request: SessionPackageRequest = SessionPackageRequest { language: "valkyrie", dialect: "", root_package_id: "app" }
    let gate: SessionBuildGate = session.check_for_build(request)
    if gate.input.is_none() || store.checked(input, "app").is_none() { return -3 }
    let mut checked: ValkyrieVerifiedModules = store.checked(input, "app").unwrap()
    if checked.roots.length() != 1 || checked.instances.length() != 4 || checked.provider_candidates.length() != 2 { return -4 }
    let env: ProviderEnvironment = ProviderEnvironment {
        target: CanonicalTarget { architecture: "x86_64", vendor: "pc", system: "windows", abi: Some("msvc"), family: "native" },
        host: NodeApi, features: []
    }
    let plan: ProviderPlan = match link_node_providers(checked, env) {
        case Fail(error): return -5
        case Fine(linked): linked
    }
    if plan.bindings.length() != 2 || plan.bindings⁅0⁆.implementation_id.index == plan.bindings⁅1⁆.implementation_id.index { return -6 }
    let mut first: ValkyrieProviderCandidate = checked.provider_candidates⁅0⁆
    let second: ValkyrieProviderCandidate = checked.provider_candidates⁅1⁆
    if first.instances.is_none() || second.instances.is_none() { return -7 }
    # Swap both the body and its instance. The runtime signatures are identical.
    first.implementation_id = second.implementation_id
    first.instances = Some(ProviderInstances { contract: first.instances.unwrap().contract, implementation: second.instances.unwrap().implementation })
    checked.provider_candidates = [first, second]
    match link_node_providers(checked, env) {
        case Fine(linked): return -8
        case Fail(error):
            if error.code != "valkyrie.target.invalid_provider_instance" || error.contract_id.index != first.contract_id.index { return -9 }
    }
    return 42
}

[test]
micro closed_substitutions_survive_provider_selection() {
    if closed_provider_probe() != 42 { panic("different closed substitutions were conflated") }
}
