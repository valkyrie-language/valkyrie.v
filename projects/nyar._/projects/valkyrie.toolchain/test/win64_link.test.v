namespace valkyrie.toolchain.test;

using nyar;
using nyar.language.valkyrie;
using nyar.language.valkyrie.mir;
using valkyrie.toolchain;
using nyar.emitter.native.x64.program.{X64ModuleBuilder, x64_builder};
using std.types.{Some, None, Fine, Fail};

micro check_external_link(source: utf8) -> utf8 {
    let mut session: NyarSession = nyar_session_empty()
    let store: ValkyrieCheckStore = ValkyrieCheckStore::new()
    if !valkyrie_register_frontend(session, store) { return "registration" }
    let input: SessionInput = SessionInput {
        link_sources: [],
        revision: session.next_revision(), demand: LibraryExports, packages: ["app"], edges: [],
        sources: [SessionSource { file: SessionFileId { package_id: "app", path: "app.v" }, version: 1, text: source }],
        options: [SessionOption { name: "package_name.app", value: "app" }]
    }
    if !session.install(input) { return "snapshot" }
    let gate: SessionBuildGate = session.check_for_build(SessionPackageRequest { language: "valkyrie", dialect: "", root_package_id: "app" })
    if gate.input.is_none() { return gate.check.value.unwrap()⁅0⁆.code }
    let checked: ValkyrieVerifiedModules = store.checked(input, "app").unwrap()
    let env: ProviderEnvironment = ProviderEnvironment {
        target: parse_target("x86_64-pc-windows-msvc").unwrap(), host: NodeApi, features: []
    }
    let plan: ProviderPlan = match link_node_providers(checked, env) {
        case Fail(error): return error.code
        case Fine(value): value
    }
    let mut builder: X64ModuleBuilder = x64_builder()
    let layouts: Win64StaticLayouts = Win64StaticLayouts {
        instances: index_callable_instances(checked.instances, checked.mir_modules),
        records: node_record_bindings(checked.mir_modules, empty_node_type_hosts()).unwrap(),
        hosts: TypeHostLink::new(checked.type_hosts, env)
    }
    match link_win64_imports(checked.mir_modules, checked.module_package_ids, plan, builder, [], layouts) {
        case Fail(error):
            if error.origin.is_none() { return "missing location" }
            return error.code
        case Fine(linked):
            if plan.bindings.length() != 1 { return "provider count" }
            let key: usize = plan.bindings⁅0⁆.implementation_id.index
            if linked.imports.get(key).is_none() { return "missing import" }
            let entry: Win64Import = linked.imports.get(key).unwrap()
            let mut index: usize = 0
            while index < plan.external_uses.length() {
                let location: ExternalLocation = plan.external_uses⁅index⁆.location
                let owner: MirModule = checked.mir_modules⁅location.module_index⁆
                let item: MirFunction = owner.functions⁅location.function_index⁆
                let actual: Win64Import = linked.imports.get(item.declaration.index).unwrap()
                if !win64_matches_binding(actual, owner.type_table, item) { return "stale matching declaration" }
                if item.return_type.value != entry.return_type.value {
                    let mut changed: Win64Import = actual
                    changed.return_type = entry.return_type
                    if win64_matches_binding(changed, owner.type_table, item) { return "accepted changed binding" }
                }
                index = index + 1
            }
            let wrong: ProviderPlan = ProviderPlan {
                environment: ProviderEnvironment {
                    target: parse_target("x86_64-unknown-linux-gnu").unwrap(), host: NodeApi, features: []
                }, bindings: plan.bindings, external_uses: plan.external_uses, reachable: plan.reachable
            }
            match link_win64_imports(checked.mir_modules, checked.module_package_ids, wrong, builder, [], layouts) {
                case Fine(_): return "accepted another platform"
                case Fail(error): if error.code != "valkyrie.target.invalid_import_environment" { return error.code }
            }
            return "ok"
    }
}

micro win64_link_probe() -> i64 {
    let header: utf8 = r"""namespace app;
[primitive(integer.signed(64))] structure Word {}
[primitive(integer.signed(64))] structure Other {}
[primitive(integer.unsigned(64))] structure Bits {}
[primitive(integer.signed(3))] structure Tiny {}
[host_contract] micro call(x:Word):Word
[host_provider(app::call)] [c("Sample.DLL","transform")] private micro perform(x:Word):Word
"""
    let conflict: utf8 = "valkyrie.target.conflicting_c_prototype"
    let changed: utf8 = r"""[c("sample.dll","transform")] private micro next(x:Word):Bits
"""
    let run: utf8 = r"[export] micro run(x:Word):Word { return next(call(x)) as Word }"
    if check_external_link(header ++ changed ++ r"[export] micro run(x:Word):Word { return call(x) }") != "ok" { return -1 }
    if check_external_link(header ++ changed ++ run) != conflict { return -2 }
    if check_external_link(header ++ r"""[c("sample.dll","transform")] private micro next(x:Bits):Word
[export] micro run(x:Word):Word { return next(call(x) as Bits) }""") != conflict { return -3 }
    if check_external_link(header ++ r"""[c("sample.dll","transform")] private micro next(x:Other):Other
[export] micro run(x:Word):Word { return next(call(x) as Other) as Word }""") != "ok" { return -4 }
    if check_external_link(header ++ r"""[c("sample.dll","Transform")] private micro next(x:Word):Bits
""" ++ run) != "ok" { return -5 }
    if check_external_link(header ++ r"""[c("sample.dll","narrow")] private micro next(x:Word):Tiny
""" ++ run) != "valkyrie.target.invalid_c_import" { return -6 }
    return 42
}

micro win64_bool_probe() -> i64 {
    let header: utf8 = r"""namespace app;
[primitive(logic.boolean())] structure Flag {}
[primitive(logic.boolean())] structure Other {}
[primitive(integer.signed(64))] structure Word {}
[primitive(integer.signed(8))] structure Octet {}
[primitive(integer.unsigned(8))] structure Byte {}
structure bool {}
[host_contract] micro call(x:Flag):Flag
[host_provider(app::call)] [c("Sample.DLL","transform")] private micro perform(x:Flag):Flag
"""
    let conflict: utf8 = "valkyrie.target.conflicting_c_prototype"
    let invalid: utf8 = "valkyrie.target.invalid_c_import"
    if check_external_link(header ++ r"[export] micro run(x:Flag):Flag { return call(x) }") != "ok" { return -1 }
    if check_external_link(header ++ r"""[c("sample.dll","transform")] private micro next(x:Flag):Word
[export] micro run(x:Flag):Word { return next(call(x)) }""") != conflict { return -2 }
    if check_external_link(header ++ r"""[c("sample.dll","transform")] private micro next(x:Word):Flag
[export] micro run(x:Word):Flag { return call(next(x)) }""") != conflict { return -3 }
    if check_external_link(header ++ r"""[c("sample.dll","transform")] private micro next(x:Other):Other
[export] micro run(x:Flag,y:Other):Other { let used:Flag = call(x); return next(y) }""") != "ok" { return -4 }
    if check_external_link(header ++ r"""[c("sample.dll","narrow")] private micro next(x:Byte):Flag
[export] micro run(x:Byte):Flag { return call(next(x)) }""") != invalid { return -5 }
    if check_external_link(header ++ r"""[c("sample.dll","narrow")] private micro next(x:Flag):Octet
[export] micro run(x:Flag):Octet { return next(call(x)) }""") != invalid { return -6 }
    if check_external_link(header ++ r"""[c("sample.dll","fake")] private micro next(x:bool):Flag
[export] micro run(x:bool):Flag { return call(next(x)) }""") != invalid { return -7 }
    return 42
}

micro win64_pointer_probe() -> i64 {
    let header: utf8 = r"""namespace app;
[primitive(integer.signed(64))] structure Word {}
structure Opaque {}
[host_contract] micro call(x:◇Opaque):◇Opaque
[host_provider(app::call)] [c("Sample.DLL","transfer")] private micro perform(x:◇Opaque):◇Opaque
"""
    let conflict: utf8 = "valkyrie.target.conflicting_c_prototype"
    let invalid: utf8 = "valkyrie.target.invalid_c_import"
    if check_external_link(header ++ r"[export] micro run(x:◇Opaque):◇Opaque { return call(x) }") != "ok" { return -1 }
    if check_external_link(header ++ r"""[c("sample.dll","transfer")] private micro next(x:◇Opaque):◇Opaque
[export] micro run(x:◇Opaque):◇Opaque { return next(call(x)) }""") != "ok" { return -2 }
    if check_external_link(header ++ r"""[c("sample.dll","transfer")] private micro next(x:◆Opaque):◇Opaque
[export] micro run(x:◇Opaque,y:◆Opaque):◇Opaque { let used:◇Opaque = call(x); return next(y) }""") != conflict { return -3 }
    if check_external_link(header ++ r"""[c("sample.dll","transfer")] private micro next(x:◇Word):◇Opaque
[export] micro run(x:◇Opaque,y:◇Word):◇Opaque { let used:◇Opaque = call(x); return next(y) }""") != conflict { return -4 }
    if check_external_link(header ++ r"""[c("sample.dll","other")] private micro next(x:&Opaque):◇Opaque
[export] micro run(x:◇Opaque,y:&Opaque):◇Opaque { let used:◇Opaque = call(x); return next(y) }""") != invalid { return -5 }
    return 42
}

[test]
micro test_win64_preserves_c_data_pointer_prototypes() {
    let result: i64 = win64_pointer_probe()
    if result != 42 { panic("Win64 data pointer link failed: {result}") }
}

[test]
micro `Win64 accepts only the boolean model for C bool`() {
    let result: i64 = win64_bool_probe()
    if result != 42 { panic("Win64 boolean link failed: {result}") }
}

[test]
micro `Win64 validates reachable C declarations before projection`() {
    let result: i64 = win64_link_probe()
    if result != 42 { panic("Win64 link failed: {result}") }
}
