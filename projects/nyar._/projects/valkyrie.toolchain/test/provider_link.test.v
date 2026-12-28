namespace valkyrie.toolchain.test;

using nyar;
using nyar.language.valkyrie;
using nyar.language.valkyrie.hir.{SourceBody, ContractSource, DeclarationId, LocalId};
using nyar.language.valkyrie.mir;
using nyar.language.valkyrie.type_table;
using valkyrie.toolchain;
using std.types.{Some, None, Fine, Fail, Option, Result};

micro provider_type(kind: TypeKind, owner: u32, children: [u32]) -> TypeRecord {
    return TypeRecord {
        kind: kind, declaration: TypeDeclId { value: owner }, child_ids: children,
        writable_params: [], tuple_labels: [], mutable: false, parameter_index: 0, binder_kind: TypeDeclaration,
        binder_id: 0, unknown_token: 0, display: "same"
    }
}

# Every declaration deliberately shares its spelling with the contracts.
micro provider_function(id: DeclarationId, input: TypeId, output: TypeId, body: Option<MirInstructionKind>) -> MirFunction {
    let local: LocalId = LocalId { owner: id, index: 0 }
    let empty: utf8 = ""
    let mut item: MirFunction = MirFunction {
        implementation: if body.is_some() { SourceBody } else { ContractSource }, declaration: id, symbol: "same", name: "same",
        package_name: "sample", namespace_name: "sample", local_count: 1, writable_locals: [], captures: [],
        params: [MirParam { local: local, ty: input, is_mutable: false, is_self: false }],
        return_type: output, entry_block: None, value_count: 0, is_exported: false, export_case: empty, blocks: []
    }
    match body {
        case None: return item
        case Some(instruction):
            let entry: MirBlockId = MirBlockId { index: 0 }
            let origin: ValkyrieCompileError = empty_compile_error()
            item.entry_block = Some(entry)
            item.value_count = 2
            item.blocks = [MirBlock { id: entry, label: "entry", span: origin.span, terminator: Return { value: 1 }, instructions: [
                MirInstruction { result: 0, ty: input, kind: LoadLocal { local: local, ty: input }, span: origin.span },
                MirInstruction { result: 1, ty: output, kind: instruction, span: origin.span }
            ] }]
    }
    return item
}

micro provider_identity(id: DeclarationId, ty: TypeId) -> MirFunction {
    let body: MirInstructionKind = LoadLocal { local: LocalId { owner: id, index: 0 }, ty: ty }
    return provider_function(id, ty, ty, Some(body))
}

micro provider_candidate(contract: DeclarationId, implementation: DeclarationId, requirements: [ProviderRequirement]) -> ValkyrieProviderCandidate {
    return ValkyrieProviderCandidate {
        representations: [],
        contract_id: contract, implementation_id: implementation, instances: None, origin: empty_compile_error().span,
        conditions: ProviderConditions { valid: true, requirements: requirements }
    }
}

micro provider_rejected(result: Result<ProviderPlan, ProviderFailure>, contract: DeclarationId, code: utf8, positions: [usize], caller: Option<DeclarationId>) -> bool {
    match result {
        case Fine(_): return false
        case Fail(error):
            if error.contract_id.index != contract.index || error.code != code || error.candidates.length() != positions.length() { return false }
            match caller {
                case None: if error.origin.is_some() { return false }
                case Some(expected):
                    let site: ProviderUse = match error.origin {
                        case Some(found): found
                        case None: return false
                    }
                    if site.caller.index != expected.index || site.instruction.result != 1 { return false }
                    match site.instruction.kind {
                        case InvokeDirect { declaration, arguments }: if declaration.index != contract.index { return false }
                        case Closure { declaration, captures }: if declaration.index != contract.index { return false }
                        else: return false
                    }
            }
            let mut i: usize = 0
            while i < positions.length() {
                if error.candidates⁅i⁆ != positions⁅i⁆ { return false }
                i = i + 1
            }
            return true
    }
}

micro provider_bound(plan: ProviderPlan, contract: DeclarationId, implementation: DeclarationId, position: usize) -> bool {
    let mut i: usize = 0
    while i < plan.bindings.length() {
        let binding: ProviderBinding = plan.bindings⁅i⁆
        if binding.contract_id.index == contract.index && binding.implementation_id.index == implementation.index && binding.candidate == position { return true }
        i = i + 1
    }
    return false
}

micro provider_link_probe() -> i64 {
    let mut table: TypeTable = type_table_new()
    let a: TypeId = type_table_intern(table, provider_type(Nominal, 0, []))
    let b: TypeId = type_table_intern(table, provider_type(Nominal, 1, []))
    let signature: [u32] = [a.value, a.value]
    let callback: TypeId = type_table_intern(table, provider_type(TypeKind::Function, 0, signature))
    let direct: DeclarationId = DeclarationId { index: 19 }
    let address: DeclarationId = DeclarationId { index: 42 }
    let first: DeclarationId = DeclarationId { index: 71 }
    let second: DeclarationId = DeclarationId { index: 13 }
    let plain: DeclarationId = DeclarationId { index: 3 }
    let bridge: DeclarationId = DeclarationId { index: 81 }
    let other_input: DeclarationId = DeclarationId { index: 29 }
    let other_output: DeclarationId = DeclarationId { index: 37 }
    let invoke: MirInstructionKind = InvokeDirect { declaration: first, arguments: [0] }
    let closure: MirInstructionKind = Closure { declaration: first, captures: [] }
    let next: MirInstructionKind = InvokeDirect { declaration: second, arguments: [0] }
    let mut module: MirModule = mir_empty_module("sample", "sample")
    module.type_table = table
    module.functions = [
        provider_function(direct, a, a, Some(invoke)), provider_function(address, a, callback, Some(closure)),
        provider_function(first, a, a, None), provider_identity(plain, a), provider_function(second, a, a, None),
        provider_function(bridge, a, a, Some(next)), provider_function(other_input, b, a, None),
        provider_function(other_output, a, b, None)
    ]
    let index: MirCallableIndex = mir_index_callables([module]).unwrap()
    let mut i: usize = 0
    while i < module.functions.length() {
        if mir_verify_function(module.functions⁅i⁆, table, index).code != "" { return -1 }
        i = i + 1
    }
    let mut checked: ValkyrieVerifiedModules = ValkyrieVerifiedModules {
        origins: empty_declaration_origins(),
        type_hosts: empty_type_host_declarations(),
        roots: [plain], module_package_ids: ["sample"], mir_modules: [module], instances: [], type_applications: [], provider_candidates: []
    }
    let target: CanonicalTarget = CanonicalTarget {
        architecture: "x86_64", vendor: "pc", system: "windows", abi: Some("msvc"), family: "native"
    }
    let mut env: ProviderEnvironment = ProviderEnvironment { target: target, host: NodeApi, features: ["io"] }
    let missing: utf8 = "valkyrie.target.missing_provider"
    let invalid: utf8 = "valkyrie.target.invalid_provider_condition"
    let leaf: ValkyrieProviderCandidate = provider_candidate(first, plain, [])
    let chain: ValkyrieProviderCandidate = provider_candidate(first, bridge, [])
    let tail: ValkyrieProviderCandidate = provider_candidate(second, plain, [])
    if link_node_providers(checked, env).unwrap().bindings.length() != 0 { return -2 }
    checked.roots = [direct]
    if !provider_rejected(link_node_providers(checked, env), first, missing, [], Some(direct)) { return -3 }
    checked.roots = [address]
    if !provider_rejected(link_node_providers(checked, env), first, missing, [], Some(address)) { return -4 }
    checked.provider_candidates = [leaf]
    let by_address: ProviderPlan = link_node_providers(checked, env).unwrap()
    if by_address.bindings.length() != 1 || !provider_bound(by_address, first, plain, 0) { return -5 }
    checked.roots = [direct, address]
    checked.provider_candidates = [leaf, leaf]
    let repeated: ProviderPlan = link_node_providers(checked, env).unwrap()
    if repeated.bindings.length() != 1 || !provider_bound(repeated, first, plain, 0) { return -6 }
    checked.roots = [direct]
    checked.provider_candidates = [tail, leaf, leaf, chain]
    if !provider_rejected(link_node_providers(checked, env), first, "valkyrie.target.ambiguous_provider", [1, 3], Some(direct)) { return -7 }
    let signature_error: utf8 = "valkyrie.target.invalid_provider_signature"
    checked.roots = [other_input]
    checked.provider_candidates = [tail, provider_candidate(other_input, plain, [])]
    if !provider_rejected(link_node_providers(checked, env), other_input, signature_error, [1], None) { return -8 }
    checked.roots = [other_output]
    checked.provider_candidates = [tail, provider_candidate(other_output, plain, [])]
    if !provider_rejected(link_node_providers(checked, env), other_output, signature_error, [1], None) { return -18 }
    checked.roots = [direct]
    checked.provider_candidates = [provider_candidate(first, DeclarationId { index: 900 }, [])]
    if !provider_rejected(link_node_providers(checked, env), first, "valkyrie.target.missing_provider_body", [0], Some(direct)) { return -9 }
    checked.provider_candidates = [chain]
    if !provider_rejected(link_node_providers(checked, env), second, missing, [], Some(bridge)) { return -10 }
    checked.provider_candidates = [tail, chain]
    let linked: ProviderPlan = link_node_providers(checked, env).unwrap()
    if linked.bindings.length() != 2 || !provider_bound(linked, first, bridge, 1) || !provider_bound(linked, second, plain, 0) { return -11 }

    let system: ProviderRequirement = TargetEquals { field: TargetSystem, value: "windows" }
    let vendor: ProviderRequirement = TargetEquals { field: TargetVendor, value: "pc" }
    let feature: ProviderRequirement = FeatureEnabled { feature: "io" }
    let other_system: ProviderRequirement = TargetEquals { field: TargetSystem, value: "linux" }
    let other_vendor: ProviderRequirement = TargetEquals { field: TargetVendor, value: "unknown" }
    let node: ProviderRequirement = HostEquals {contract: "node-api"}
    checked.provider_candidates = [provider_candidate(first, plain, [system, node])]
    if !provider_bound(link_node_providers(checked, env).unwrap(), first, plain, 0) { return -41 }
    env.host = NoHostContract
    if !provider_rejected(link_node_providers(checked, env), first, missing, [], Some(direct)) { return -42 }
    env.host = NodeApi
    let invalid_host: ProviderRequirement = HostEquals {contract: "unknown-host"}
    checked.provider_candidates = [provider_candidate(first, plain, [other_system, invalid_host])]
    if !provider_rejected(link_node_providers(checked, env), first, invalid, [0], Some(direct)) { return -43 }
    let gated: ValkyrieProviderCandidate = provider_candidate(first, plain, [system, vendor, feature])
    checked.provider_candidates = [provider_candidate(first, bridge, [other_system, vendor, feature]),
        provider_candidate(first, bridge, [system, other_vendor, feature]), gated]
    let filtered: ProviderPlan = link_node_providers(checked, env).unwrap()
    if filtered.bindings.length() != 1 || !provider_bound(filtered, first, plain, 2) { return -12 }
    env.features = ["other"]
    if !provider_rejected(link_node_providers(checked, env), first, missing, [], Some(direct)) { return -13 }
    env.features = ["other", "io"]
    if !provider_bound(link_node_providers(checked, env).unwrap(), first, plain, 2) { return -14 }
    let unknown: ProviderRequirement = TargetEquals { field: TargetSystem, value: "not-a-system" }
    checked.provider_candidates = [leaf, provider_candidate(first, bridge, [other_vendor, unknown])]
    if !provider_rejected(link_node_providers(checked, env), first, invalid, [1], Some(direct)) { return -15 }
    let mut malformed: ValkyrieProviderCandidate = provider_candidate(second, plain, [])
    malformed.conditions = ProviderConditions { valid: false, requirements: [] }
    checked.provider_candidates = [leaf, malformed]
    if !provider_bound(link_node_providers(checked, env).unwrap(), first, plain, 0) { return -16 }
    checked.provider_candidates = [chain, malformed]
    if !provider_rejected(link_node_providers(checked, env), second, invalid, [1], Some(bridge)) { return -17 }
    let invalid_family: ProviderRequirement = TargetEquals { field: TargetFamily, value: "not-a-family" }
    checked.provider_candidates = [provider_candidate(first, plain, [invalid_family])]
    if !provider_rejected(link_node_providers(checked, env), first, invalid, [0], Some(direct)) { return -19 }
    checked.provider_candidates = [chain, provider_candidate(second, bridge, [])]
    let recursive: ProviderPlan = link_node_providers(checked, env).unwrap()
    if recursive.bindings.length() != 2 || !provider_bound(recursive, first, bridge, 0) || !provider_bound(recursive, second, bridge, 1) { return -20 }
    let mut generic: ValkyrieProviderCandidate = leaf
    let source: ItemInstanceId = ItemInstanceId { index: 0 }
    let native: ItemInstanceId = ItemInstanceId { index: 1 }
    generic.instances = Some(ProviderInstances { contract: source, implementation: native })
    let proof: ValkyrieConstraintEvidence = ValkyrieConstraintEvidence {
        parameter_index: 0, trait_declaration: TypeDeclId { value: 3 },
        implementation: ValkyrieTraitImplIndexEntry { module_index: 1, impl_index: 3 }
    }
    let mut required: SpecializationInstanceKey = SpecializationInstanceKey {
        declaration: DeclarationId { index: 100 }, receiver_type: Some(a), argument_types: [a], evidence: [proof]
    }
    let mut offered: SpecializationInstanceKey = SpecializationInstanceKey {
        declaration: DeclarationId { index: 101 }, receiver_type: Some(a), argument_types: [a], evidence: []
    }
    let mut records: [ValkyrieSpecializationRecord] = [
        ValkyrieSpecializationRecord { instance: source, key: required, body: first },
        ValkyrieSpecializationRecord { instance: native, key: offered, body: plain }
    ]
    checked.instances = records
    checked.provider_candidates = [generic]
    if !provider_bound(link_node_providers(checked, env).unwrap(), first, plain, 0) { return -21 }
    let mismatch: utf8 = "valkyrie.target.invalid_provider_instance"
    checked.provider_candidates = [leaf]
    if !provider_rejected(link_node_providers(checked, env), first, mismatch, [0], Some(direct)) { return -22 }
    checked.provider_candidates = [generic]
    offered.argument_types = [b]
    records⁅1⁆ = ValkyrieSpecializationRecord { instance: native, key: offered, body: plain }
    if !provider_rejected(link_node_providers(checked, env), first, mismatch, [0], Some(direct)) { return -23 }
    offered.argument_types = [a]
    offered.receiver_type = Some(b)
    records⁅1⁆ = ValkyrieSpecializationRecord { instance: native, key: offered, body: plain }
    if !provider_rejected(link_node_providers(checked, env), first, mismatch, [0], Some(direct)) { return -24 }
    offered.receiver_type = Some(a)
    let mut wrong: ValkyrieConstraintEvidence = proof
    wrong.implementation = ValkyrieTraitImplIndexEntry { module_index: 2, impl_index: 3 }
    offered.evidence = [wrong]
    records⁅1⁆ = ValkyrieSpecializationRecord { instance: native, key: offered, body: plain }
    if !provider_rejected(link_node_providers(checked, env), first, mismatch, [0], Some(direct)) { return -25 }
    offered.evidence = [proof]
    offered.argument_types = [TypeId { value: 999 }]
    required.argument_types = [TypeId { value: 999 }]
    records⁅0⁆ = ValkyrieSpecializationRecord { instance: source, key: required, body: first }
    records⁅1⁆ = ValkyrieSpecializationRecord { instance: native, key: offered, body: plain }
    if !provider_rejected(link_node_providers(checked, env), first, mismatch, [0], Some(direct)) { return -26 }
    checked.roots = [address]
    if !provider_rejected(link_node_providers(checked, env), first, mismatch, [0], Some(address)) { return -27 }
    return 42
}

[test]
micro `reachable provider selection respects declaration identity and target conditions`() {
    let result: i64 = provider_link_probe()
    if result != 42 { panic("provider link failed: {result}") }
}
