namespace nyar.language.valkyrie.test;

using nyar.language.valkyrie;
using nyar.language.valkyrie.mir;

micro contract_evidence_fixture(requirement: utf8) -> ValkyrieCompileResult {
    let app: ValkyrieSourceUnit = ValkyrieSourceUnit { package_name: "sample", path: "source/main.v", source: r"""namespace sample;
structure Left {}
structure Right {}
structure Value {}
trait Pair { type First; type Second; }
trait Tag<P> {}
imply Value: Pair { type First = Left; type Second = Right; }
imply Value: Tag<Left> {}
[host_contract] micro take<T: Tag<Left>>(value:T):T where T: Pair<First=Left,Second=Right>;
[host_provider(sample::take)] micro provide<U>(value:U):U where U: """ ++ requirement ++ r""" { return value }
micro use(value:Value):Value { return take(value) }
""" }
    return valkyrie_run_frontend([app])
}

micro contract_evidence_probe() -> i64 {
    let reordered: ValkyrieCompileResult = contract_evidence_fixture("Pair<Second=Right,First=Left> & Tag<Left>")
    if !reordered.success || reordered.provider_candidates.length() != 1 { return -1 }
    let relation: ValkyrieProviderCandidate = reordered.provider_candidates⁅0⁆
    if relation.instances.is_none() || reordered.instances.length() != 2 { return -5 }
    let pair: ProviderInstances = relation.instances.unwrap()
    let contract: ValkyrieSpecializationRecord = reordered.instances⁅pair.contract.index⁆
    let provider: ValkyrieSpecializationRecord = reordered.instances⁅pair.implementation.index⁆
    if contract.body.index != relation.contract_id.index || provider.body.index != relation.implementation_id.index { return -6 }
    let index: CallableInstances = index_callable_instances(reordered.instances, reordered.mir_modules)
    if !index.supports_provider(relation) { return -7 }
    if contract.key.evidence.length() != 2 || provider.key.evidence.length() != 2 { return -8 }
    if contract.key.evidence⁅0⁆.implementation.impl_index != provider.key.evidence⁅1⁆.implementation.impl_index { return -9 }
    let mut found: usize = 0
    let mut m: usize = 0
    while m < reordered.mir_modules.length() {
        let functions: [MirFunction] = reordered.mir_modules⁅m⁆.functions
        let mut f: usize = 0
        while f < functions.length() {
            let item: MirFunction = functions⁅f⁆
            if item.declaration.index == contract.body.index || item.declaration.index == provider.body.index {
                if item.params⁅0⁆.ty.value != contract.key.argument_types⁅0⁆.value || item.return_type.value != provider.key.argument_types⁅0⁆.value { return -10 }
                found = found + 1
            }
            f = f + 1
        }
        m = m + 1
    }
    if found != 2 { return -11 }
    if contract_evidence_fixture("Tag<Right>").error.code != "valkyrie.typecheck.provider_signature" { return -2 }
    if contract_evidence_fixture("Pair<Second=Left,First=Right>").error.code != "valkyrie.typecheck.provider_signature" { return -3 }
    if contract_evidence_fixture("Pair<First=Left,First=Left>").error.code != "valkyrie.typecheck.provider_signature" { return -4 }
    return 42
}

[test]
micro provider_arguments_must_be_justified_by_the_contract() {
    if contract_evidence_probe() != 42 { panic("invalid provider evidence") }
}
