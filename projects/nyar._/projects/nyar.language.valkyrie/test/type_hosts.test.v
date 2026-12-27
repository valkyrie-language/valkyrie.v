namespace nyar.language.valkyrie.test;

using nyar;
using nyar.language.valkyrie;

private micro type_host_check(source: utf8) -> utf8 {
    let unit: ValkyrieSourceUnit = ValkyrieSourceUnit { package_name: "sample", path: "sample.v", source: source }
    let result: ValkyrieCompileResult = valkyrie_run_frontend([unit])
    if result.success { return "" }
    if result.type_hosts.contracts.length() != 0 || result.type_hosts.candidates.length() != 0 { return "partial" }
    return result.error.code
}

micro type_host_probe() -> i64 {
    let api: ValkyrieSourceUnit = ValkyrieSourceUnit { package_name: "api", path: "api.v",
        source: r"""namespace api.inner;
[host_contract] class A<T> { value: T }
[opaque] [host_contract] structure Handle {}
[host_contract] micro read<T>(x:T):T""" }
    let platform: ValkyrieSourceUnit = ValkyrieSourceUnit { package_name: "platform", path: "host.v",
        source: r"""[when(system = "windows")] namespace platform;
[host_provider(dep::inner::A)] [gate(feature = "x")] private class B<U> {}
[opaque] [host_provider(dep::inner::A)] class C<V> {}""" }
    let edge: ValkyriePackageEdge = ValkyriePackageEdge { from_id: "host", local_name: "dep", to_id: "one" }
    let other: ValkyriePackageEdge = ValkyriePackageEdge { from_id: "host", local_name: "dep", to_id: "two" }
    let units: [ValkyrieSourceUnit] = [platform, api, api]
    let ids: [utf8] = ["host", "one", "two"]
    let result: ValkyrieCompileResult = valkyrie_run_frontend_with_graph(units, ids, [edge], false)
    if !result.success { return -1 }
    let roles: TypeHostDeclarations = result.type_hosts
    if roles.contracts.length() != 4 || roles.candidates.length() != 2 { return -2 }
    let a: TypeHostContract = roles.contracts⁅0⁆
    let h: TypeHostContract = roles.contracts⁅1⁆
    if !a.has_default || !a.is_class || a.arity != 1 || h.has_default || h.is_class || h.arity != 0 { return -3 }
    let b: TypeHostCandidate = roles.candidates⁅0⁆
    let c: TypeHostCandidate = roles.candidates⁅1⁆
    if b.contract.value != a.declaration.value || c.contract.value != b.contract.value || c.implementation.value == b.implementation.value { return -4 }
    if b.opaque || !c.opaque || b.parameter_positions.length() != 1 || b.parameter_positions⁅0⁆ != 0 { return -5 }
    if b.conditions.requirements.length() != 2 || c.conditions.requirements.length() != 1 { return -6 }
    if result.origins.files⁅a.origin.source⁆.package_id != "one" || result.origins.files⁅b.origin.source⁆.path != "host.v" { return -7 }
    if result.origins.types⁅b.implementation.value as usize⁆.source != b.origin.source || b.origin.span.start >= b.origin.span.stop { return -8 }
    let rerouted: ValkyrieCompileResult = valkyrie_run_frontend_with_graph(units, ids, [other], false)
    if !rerouted.success || rerouted.type_hosts.candidates⁅0⁆.contract.value != roles.contracts⁅2⁆.declaration.value { return -9 }
    if valkyrie_run_frontend_with_graph(units, ids, [], false).error.code != "valkyrie.bind.unresolved_contract" { return -10 }
    if valkyrie_run_frontend_with_graph(units, ids, [edge, other], false).error.code != "valkyrie.bind.ambiguous_contract" { return -11 }
    let hidden: ValkyrieSourceUnit = ValkyrieSourceUnit { package_name: "api", path: "hidden.v",
        source: r"namespace api.inner; [host_contract] private class A<T> { value:T }" }
    if valkyrie_run_frontend_with_graph([platform, hidden], ["host", "one"], [edge], false).error.code != "valkyrie.bind.unresolved_contract" { return -12 }
    let contract: utf8 = r"[host_contract] class A<T> { value:T } "
    let invalid: utf8 = "valkyrie.bind.invalid_type_provider"
    let signature: utf8 = "valkyrie.typecheck.type_provider_signature"
    let owner: utf8 = "valkyrie.bind.invalid_host_type_owner"
    if type_host_check(r"[host_contract] class A {}") != "valkyrie.bind.invalid_type_contract" { return -13 }
    if type_host_check(r"[host_contract(A)] class A<T> { value:T }") != "valkyrie.bind.invalid_type_contract" { return -14 }
    if type_host_check(r"[host_contract] [host_provider(A)] class A<T> { value:T }") != "valkyrie.bind.duplicate_type_host" { return -15 }
    if type_host_check(r"[host_contract] [host_contract] class A<T> { value:T }") != "valkyrie.bind.duplicate_type_host" { return -16 }
    if type_host_check(r"[host_contract] trait A {}") != owner { return -17 }
    if type_host_check(r"[host_provider(A)] type B<T> = T;") != owner { return -18 }
    if type_host_check(r"[host_provider(A)] namespace sample;") != owner { return -19 }
    if type_host_check(contract ++ r"[host_provider(A::<T>)] class B<T> {}") != invalid { return -20 }
    if type_host_check(contract ++ r"[host_provider(target=A)] class B<T> {}") != invalid { return -21 }
    if type_host_check(contract ++ r"[host_provider(A())] class B<T> {}") != invalid { return -22 }
    if type_host_check(contract ++ r"""[host_provider("A")] class B<T> {}""") != invalid { return -23 }
    if type_host_check(contract ++ r"[host_provider(A)] class B {}") != signature { return -24 }
    if type_host_check(contract ++ r"[host_provider(A)] structure B<U> {}") != signature { return -25 }
    if type_host_check(contract ++ r"trait Mark {} [host_provider(A)] class B<T:Mark> {}") != signature { return -26 }
    if type_host_check(contract ++ r"[host_provider(A)] [when(unknown=true)] class B<T> {}") != "valkyrie.bind.invalid_type_host_condition" { return -27 }
    if type_host_check(r"class A {} [host_provider(A)] class B {}") != "valkyrie.bind.unresolved_contract" { return -28 }
    if type_host_check(contract ++ contract ++ r"[host_provider(A)] class B<T> {}") != "valkyrie.bind.ambiguous_contract" { return -29 }
    let bounded: utf8 = r"trait Read<T> {} [host_contract] class A<T:Read<U>,U> { value:T } "
    if type_host_check(bounded ++ r"[host_provider(A)] class B<X:Read<Y>,Y> {}") != "" { return -30 }
    if type_host_check(bounded ++ r"[host_provider(A)] class B<X:Read<X>,Y> {}") != signature { return -31 }
    if type_host_check(bounded ++ r"[host_provider(A)] class B<X,Y> {}") != "" { return -32 }
    return type_host_session()
}

private micro type_host_input(revision: u64, version: u64, dependency: utf8, source: utf8) -> SessionInput {
    let api: utf8 = r"namespace api; [host_contract] class A<T> { value:T }"
    return SessionInput {
        link_sources: [], demand: FullCheck, revision: revision, packages: ["platform", "one", "two"],
        sources: [
            SessionSource { file: SessionFileId { package_id: "platform", path: "host.v" }, version: version, text: source },
            SessionSource { file: SessionFileId { package_id: "one", path: "api.v" }, version: 1, text: api },
            SessionSource { file: SessionFileId { package_id: "two", path: "api.v" }, version: 1, text: api }
        ],
        edges: [SessionEdge { from_package: "platform", local_name: "dep", to_package: dependency }],
        options: [SessionOption { name: "package_name.platform", value: "platform" },
                  SessionOption { name: "package_name.one", value: "api" },
                  SessionOption { name: "package_name.two", value: "api" }]
    }
}

private micro type_host_session() -> i64 {
    let source: utf8 = r"namespace platform; [host_provider(dep::A)] private class B<U> {}"
    let input: SessionInput = type_host_input(1, 1, "one", source)
    let mut session: NyarSession = nyar_session_create(input)
    let store: ValkyrieCheckStore = ValkyrieCheckStore::new()
    if !valkyrie_register_frontend(session, store) { return -40 }
    let request: SessionPackageRequest = SessionPackageRequest { language: "valkyrie", dialect: "", root_package_id: "platform" }
    if session.check_for_build(request).input.is_none() || !session.check_for_build(request).check.reused { return -41 }
    let first: ValkyrieVerifiedModules = store.checked(input, "platform").unwrap()
    if first.type_hosts.candidates.length() != 1 || first.origins.files⁅first.type_hosts.contracts⁅0⁆.origin.source⁆.package_id != "one" { return -42 }
    let routed: SessionInput = type_host_input(2, 1, "two", source)
    if !session.install(routed) || store.checked(routed, "platform").is_some() { return -43 }
    let next: SessionBuildGate = session.check_for_build(request)
    if next.input.is_none() || next.check.reused { return -44 }
    let second: ValkyrieVerifiedModules = store.checked(routed, "platform").unwrap()
    if second.origins.files⁅second.type_hosts.contracts⁅0⁆.origin.source⁆.package_id != "two" { return -45 }
    let invalid: SessionInput = type_host_input(3, 2, "two", r"namespace platform; [host_provider(dep::A)] structure Broken<U> {}")
    if !session.install(invalid) || session.check_for_build(request).input.is_some() || store.checked(invalid, "platform").is_some() { return -46 }
    return 42
}

[test]
micro `type contracts retain identities and all provider declarations`() {
    let result: i64 = type_host_probe()
    if result != 42 { panic("type host failure {result}") }
}
