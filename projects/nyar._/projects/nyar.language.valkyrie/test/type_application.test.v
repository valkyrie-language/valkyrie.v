namespace nyar.language.valkyrie.test;

using nyar.language.valkyrie;
using nyar.language.valkyrie.type_table;
using nyar.language.valkyrie.mir;

micro application_fixture(tail: utf8) -> ValkyrieCompileResult {
    let source: utf8 = r"""namespace sample;
structure Good {}
structure Bad {}
trait Mark {}
imply Good: Mark {}
structure Guard<T: Mark> { value: T }
""" ++ tail
    return valkyrie_run_frontend([ValkyrieSourceUnit { package_name: "sample", path: "app.v", source: source }])
}

micro type_application_probe() -> i64 {
    let pass: ValkyrieCompileResult = application_fixture(r"micro keep(x:Guard<Good>):Guard<Good> {return x}")
    if !pass.success || pass.type_applications.length() != 1 { return -1 }
    let proof: TypeApplicationEvidence = pass.type_applications⁅0⁆
    if proof.arguments.length() != 1 || proof.proofs.length() != 1 || proof.proofs⁅0⁆.implementation.impl_index != 0 { return -2 }
    let lowered: MirModule = pass.mir_modules⁅0⁆
    let returned: TypeRecord = lowered.type_table.records⁅lowered.functions⁅0⁆.return_type.value as usize⁆
    if returned.declaration.value != proof.declaration.value || returned.child_ids⁅0⁆ != proof.arguments⁅0⁆.value { return -3 }
    let missing: utf8 = "valkyrie.typecheck.unsatisfied_constraint"
    let failed: ValkyrieCompileResult = application_fixture(r"[host_contract] micro no(x:Guard<Bad>):Good")
    if failed.error.code != missing || failed.type_applications.length() != 0 { return -4 }
    if application_fixture(r"structure Nested { bad: [Guard<Bad>] }").error.code != missing { return -5 }
    if application_fixture(r"unite Wrapped { Test { x: Guard<Bad> } }").error.code != missing { return -6 }
    if application_fixture(r"type Drop<T: Mark> = Good; micro no(x:Drop<Bad>):Good{return x}").error.code != missing { return -7 }
    if application_fixture(r"imply Good:Mark {} micro no(x:Guard<Good>):Good{return x.value}").error.code != "valkyrie.typecheck.ambiguous_constraint" { return -8 }
    if application_fixture(r"structure Broken<T: Absent> {}").error.code != "valkyrie.bind.invalid_type_requirement" { return -9 }
    let pair: utf8 = r"trait Iter<P> { type Item; } imply Good: Iter<Bad> { type Item=Good; } structure Data<A,B> where A: Iter<B, Item=A> {} "
    if !application_fixture(pair ++ r"micro f(x:Data<Good,Bad>):Data<Good,Bad>{return x}").success { return -10 }
    if application_fixture(pair ++ r"micro f(x:Data<Good,Good>):Good{return Good {}}").error.code != missing { return -11 }
    let generic: utf8 = r"[host_contract] micro make<T>(x:T):Guard<T>; "
    if !application_fixture(generic).success { return -12 }
    if application_fixture(generic ++ r"micro run(x:Bad):Good { let y = make(x) return Good {} }").error.code != missing { return -13 }
    if application_fixture(r"structure Owner<T> {} imply Owner<T>: Mark {} [host_contract] micro valid(x:Guard<Owner<Bad>>):Good").type_applications.length() != 1 { return -14 }
    let outer: utf8 = r"structure Outer<T> { field: Guard<T> } "
    if application_fixture(outer ++ r"[host_contract] micro f(x:Outer<Bad>):Good").error.code != missing { return -15 }
    if application_fixture(outer ++ r"[host_contract] micro f(x:Outer<Good>):Good").type_applications.length() != 1 { return -16 }
    if application_fixture(r"trait Needs<T:Mark> {} imply Bad:Needs<Bad>{}").error.code != missing { return -17 }
    if application_fixture(r"type Only<T: Mark> = Good; structure Outer<T> { field:Only<T> } [host_contract] micro f(x:Outer<Bad>):Good").error.code != missing { return -18 }
    if application_fixture(r"structure Node<T> { next:Node<T>?, value:Guard<T> } [host_contract] micro f(x:Node<Good>):Good").type_applications.length() != 1 { return -19 }
    if application_fixture(r"structure Good2 {} imply Good2: Mark {} [host_contract] micro f(x:Guard<Good>, y:Guard<Good2>):Good").type_applications.length() != 2 { return -20 }
    let transitive: utf8 = r"trait Needs<X:Mark> {} structure Wrapper<U> {} imply Wrapper<U>: Needs<U> {} structure Bound<T: Needs<V>, V> {} "
    if application_fixture(transitive ++ r"[host_contract] micro f(x:Bound<Wrapper<Bad>,Bad>):Good").error.code != missing { return -21 }
    if application_fixture(transitive ++ r"[host_contract] micro f(x:Bound<Wrapper<Good>,Good>):Good").type_applications.length() != 2 { return -22 }
    if application_fixture(r"[host_contract] micro f(x:Guard<Good,Bad>):Good").error.code != "valkyrie.typecheck.invalid_type_application" { return -23 }
    if application_fixture(r"trait Recur<T:Recur<T>> {} imply Good:Recur<Good> {}").error.code != "valkyrie.typecheck.constraint_cycle" { return -24 }
    if application_fixture(r"trait A<T:B<T>> {} trait B<T:A<T>> {} imply Good:A<Good> {} imply Good:B<Good> {}").error.code != "valkyrie.typecheck.constraint_cycle" { return -25 }
    if application_fixture(r"type First = Second; type Second = First;").error.code != "valkyrie.bind.alias_cycle" { return -26 }
    let domain: ValkyrieSourceUnit = ValkyrieSourceUnit { package_name: "api", path: "types.v", source: r"namespace api; structure Value{} trait Mark{} structure Holder<T:Mark>{}" }
    let impl_unit: ValkyrieSourceUnit = ValkyrieSourceUnit { package_name: "extension", path: "impl.v", source: r"namespace extension; imply api.Value: api.Mark {}" }
    let app: ValkyrieSourceUnit = ValkyrieSourceUnit { package_name: "app", path: "main.v", source: r"namespace app; [host_contract] micro f(x:api.Holder<api.Value>):api.Value" }
    let use_api: ValkyriePackageEdge = ValkyriePackageEdge { from_id: "app", local_name: "api", to_id: "api" }
    let impl_api: ValkyriePackageEdge = ValkyriePackageEdge { from_id: "ext", local_name: "api", to_id: "api" }
    let use_impl: ValkyriePackageEdge = ValkyriePackageEdge { from_id: "app", local_name: "extension", to_id: "ext" }
    let units: [ValkyrieSourceUnit] = [app, domain, impl_unit]
    let ids: [utf8] = ["app", "api", "ext"]
    if valkyrie_run_frontend_with_graph(units, ids, [use_api, impl_api], false).error.code != missing { return -27 }
    let visible: ValkyrieCompileResult = valkyrie_run_frontend_with_graph(units, ids, [use_api, impl_api, use_impl], false)
    if !visible.success || visible.type_applications.length() != 1 { return -28 }
    if visible.type_applications⁅0⁆.proofs⁅0⁆.implementation.module_index != 2 { return -29 }
    let fields: ValkyrieSourceUnit = ValkyrieSourceUnit { package_name: "api", path: "fields.v", source: r"""namespace api;
structure Value{}
trait Mark{}
structure Guard<T:Mark> { value: T }
structure Holder<T> {
    field: Guard<T>
}
""" }
    let nested: [ValkyrieSourceUnit] = [app, fields, impl_unit]
    let hidden: ValkyrieCompileResult = valkyrie_run_frontend_with_graph(nested, ids, [use_api, impl_api], false)
    if hidden.error.code != missing || hidden.error.package_id != "api" || hidden.error.path != "fields.v" || hidden.error.line != 6 { return -38 }
    let imported: ValkyrieCompileResult = valkyrie_run_frontend_with_graph(nested, ids, [use_api, impl_api, use_impl], false)
    if !imported.success || imported.type_applications.length() != 1 { return -39 }
    if imported.type_applications⁅0⁆.scope != 0 || imported.type_applications⁅0⁆.proofs⁅0⁆.implementation.module_index != 2 { return -40 }
    let projection: utf8 = r"trait Read { type Value; } structure Box<T> {} structure Owner<A:Read> {} trait Write {type Payload;} imply Good:Read { type Value=Bad; } "
    let implementation: utf8 = r"imply Owner<X>:Write {type Payload=Box<X::Value>;} "
    let use_site: utf8 = r"structure Use<T:Write<Payload=Box<Bad>>> {} [host_contract] micro f(x:Use<Owner<Good>>):Good"
    if !application_fixture(projection ++ implementation ++ use_site).success { return -30 }
    if application_fixture(projection ++ r"imply Owner<X>:Write {type Payload=Box<X::Missing>;}").error.code != "valkyrie.typecheck.invalid_type_application" { return -31 }
    if application_fixture(projection ++ implementation ++ r"structure Use<T:Write<Payload=Box<Good>>> {} [host_contract] micro f(x:Use<Owner<Good>>):Good").error.code != missing { return -32 }
    if application_fixture(r"structure Pair<A,B> {} structure Broken<T> { pair:Pair<T,Absent> }").error.code != "valkyrie.typecheck.invalid_type_application" { return -33 }
    let signature: utf8 = r"structure Box<T> {} trait Read<A> { type Item; micro get<B>(self, a:Box<A>, b:Box<B>, c:Box<Self::Item>):Box<Item> }"
    if !application_fixture(signature).success { return -34 }
    if application_fixture(r"structure Box<T> {} trait Read { type Item; micro get(self):Box<Missing> }").error.code != "valkyrie.typecheck.invalid_type_application" { return -35 }
    if !application_fixture(r"structure Box<T> {} imply Good { [host_contract] micro make():Box<Self> }").success { return -36 }
    if application_fixture(r"imply Bad { [host_contract] micro make():Guard<Self> }").error.code != missing { return -37 }
    return 42
}

[test]
micro closed_type_applications_require_evidence() {
    if type_application_probe() != 42 { panic("invalid type application evidence") }
}
