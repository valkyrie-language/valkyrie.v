namespace valkyrie.toolchain;

using valkyrie.toolchain;
using nyar;
using nyar.language.valkyrie;
using nyar.language.valkyrie.hir.{DeclarationId};
using nyar.language.valkyrie.mir;
using std.collection.{ArrayList, HashMap};
using std.types.{Result, Fine, Fail, Option, Some, None};

# The checked input and this environment belong to one link. No answer is
# cached on a language declaration or shared across different targets.
structure ProviderEnvironment {
    target: CanonicalTarget
    host: TargetHostContract
    features: [utf8]
}

structure ProviderBinding {
    contract_id: DeclarationId
    implementation_id: DeclarationId
    candidate: usize
}

structure ExternalUse {
    demand: ProviderDemand
    location: ExternalLocation
}

structure ProviderPlan {
    environment: ProviderEnvironment
    bindings: [ProviderBinding]
    external_uses: [ExternalUse]
    reachable: [ExternalLocation]
}

structure ProviderUse {
    caller: DeclarationId
    instruction: MirInstruction
}

structure ProviderDemand {
    id: DeclarationId
    origin: Option<ProviderUse>
}

structure ProviderFailure {
    origin: Option<ProviderUse>
    code: utf8
    contract_id: DeclarationId
    candidates: [usize]
}

unite ProviderResolution {
    NoCandidate
    [constructor] Selected { binding: ProviderBinding }
    [constructor] Ambiguous { candidates: [usize] }
}

# Query through SessionReads so the absence of a feature or target is also
# an input. No target specified means the body cannot be ruled out by it.
micro provider_body_required(mut reads: SessionReads, conditions: ProviderConditions) -> bool {
    if !conditions.valid { return false }
    let mut features: ArrayList<utf8> = ArrayList::new(0)
    let mut target: Option<CanonicalTarget> = None
    let mut i: usize = 0
    while i < conditions.requirements.length() {
        match conditions.requirements⁅i⁆ {
            case FeatureEnabled { feature }:
                match reads.option("feature." ++ feature) {
                    case Some(setting): if setting == "true" { features.push(feature) }
                    case None: ()
                }
            case TargetEquals { field, value }:
                if target.is_none() {
                    match reads.option("target") {
                        case Some(platform):
                            target = parse_target(platform)
                            if target.is_none() { return false }
                        case None: return true
                    }
                }
        }
        i = i + 1
    }
    match provider_conditions_match(conditions, target, features.to_array()) {
        case Some(active): return active
        case None: return false
    }
}

micro provider_conditions_match(conditions: ProviderConditions, platform: Option<CanonicalTarget>, features: [utf8]) -> Option<bool> {
    if !conditions.valid { return None }
    let mut active: bool = true
    let mut i: usize = 0
    while i < conditions.requirements.length() {
        match conditions.requirements⁅i⁆ {
            case FeatureEnabled { feature }:
                if feature.length() == 0 { return None }
                if !target_known(features, feature) { active = false }
            case TargetEquals { field, value }:
                if platform.is_none() { return None }
                match target_field_matches(platform.unwrap(), field, value) {
                    case Some(matches): if !matches { active = false }
                    case None: return None
                }
        }
        i = i + 1
    }
    return Some(active)
}

# Receiver spelling does not affect the explicit parameter list of the
# implementation. Mutability, type identity and the result must all agree.
micro provider_signature(contract: MirFunction, body: MirFunction) -> bool {
    if body.implementation.is_contract() || !mir_valid_callable_source(body)
        || body.captures.length() != 0 || contract.captures.length() != 0
        || body.params.length() != contract.params.length()
        || body.return_type.value != contract.return_type.value { return false }
    let mut i: usize = 0
    while i < body.params.length() {
        let required: MirParam = contract.params⁅i⁆
        let offered: MirParam = body.params⁅i⁆
        if required.ty.value != offered.ty.value || required.is_mutable != offered.is_mutable { return false }
        i = i + 1
    }
    return true
}

structure ExternalLocation {
    module_index: usize
    function_index: usize
}

structure ProviderIndex {
    instances: CallableInstances
    locations: HashMap<usize, ExternalLocation>
    functions: HashMap<usize, MirFunction>
    candidates: HashMap<usize, ArrayList<usize>>
}

micro index_provider_inputs(checked: ValkyrieVerifiedModules) -> Result<ProviderIndex, ProviderFailure> {
    let mut locations: HashMap<usize, ExternalLocation> = HashMap::new(0)
    let mut functions: HashMap<usize, MirFunction> = HashMap::new(0)
    let mut candidates: HashMap<usize, ArrayList<usize>> = HashMap::new(0)
    let mut m: usize = 0
    while m < checked.mir_modules.length() {
        let items: [MirFunction] = checked.mir_modules⁅m⁆.functions
        let mut f: usize = 0
        while f < items.length() {
            let item: MirFunction = items⁅f⁆
            locations.insert(item.declaration.index, ExternalLocation { module_index: m, function_index: f })
            if functions.insert(item.declaration.index, item).is_some() {
                return Fail(ProviderFailure { origin: None, code: "valkyrie.mir.duplicate_callable", contract_id: item.declaration, candidates: [] })
            }
            f = f + 1
        }
        m = m + 1
    }
    let mut i: usize = 0
    while i < checked.provider_candidates.length() {
        let key: usize = checked.provider_candidates⁅i⁆.contract_id.index
        match candidates.get(key) {
            case Some(bucket): bucket.push(i)
            case None:
                let mut fresh: ArrayList<usize> = ArrayList::new(1)
                fresh.push(i)
                let previous: Option<ArrayList<usize>> = candidates.insert(key, fresh)
        }
        i = i + 1
    }
    let instances: CallableInstances = index_callable_instances(checked.instances, checked.mir_modules)
    return Fine(ProviderIndex { locations: locations, functions: functions, candidates: candidates, instances: instances })
}

micro resolve_provider(index: ProviderIndex, candidates: [ValkyrieProviderCandidate], contract: MirFunction,
    environment: ProviderEnvironment) -> Result<ProviderResolution, ProviderFailure> {
    let id: DeclarationId = contract.declaration
    let bucket: ArrayList<usize> = match index.candidates.get(id.index) {
        case Some(entries): entries
        case None: return Fine(NoCandidate)
    }
    let mut distinct: HashMap<usize, usize> = HashMap::new(0)
    let mut active: ArrayList<usize> = ArrayList::new(0)
    let mut i: usize = 0
    while i < bucket.length() {
        let position: usize = bucket⁅i⁆
        let item: ValkyrieProviderCandidate = candidates⁅position⁆
        i = i + 1
        match provider_conditions_match(item.conditions, Some(environment.target), environment.features) {
            case None: return Fail(ProviderFailure { origin: None, code: "valkyrie.target.invalid_provider_condition", contract_id: id, candidates: [position] })
            case Some(applies): if !applies { continue }
        }
        let implementation: usize = item.implementation_id.index
        let body: MirFunction = match index.functions.get(implementation) {
            case Some(found): found
            case None: return Fail(ProviderFailure { origin: None, code: "valkyrie.target.missing_provider_body", contract_id: id, candidates: [position] })
        }
        if !index.instances.supports_provider(item) {
            return Fail(ProviderFailure { origin: None, code: "valkyrie.target.invalid_provider_instance", contract_id: id, candidates: [position] })
        }
        if !provider_signature(contract, body) {
            return Fail(ProviderFailure { origin: None, code: "valkyrie.target.invalid_provider_signature", contract_id: id, candidates: [position] })
        }
        if distinct.insert(implementation, position).is_none() { active.push(position) }
    }
    if active.length() == 0 { return Fine(NoCandidate) }
    if active.length() > 1 { return Fine(Ambiguous { candidates: active.to_array() }) }
    let selected: usize = active⁅0⁆
    return Fine(Selected { binding: ProviderBinding {
        contract_id: id, implementation_id: candidates⁅selected⁆.implementation_id, candidate: selected
    } })
}

micro link_node_providers(checked: ValkyrieVerifiedModules, environment: ProviderEnvironment) -> Result<ProviderPlan, ProviderFailure> {
    let index: ProviderIndex = match index_provider_inputs(checked) {
        case Fine(built): built
        case Fail(error): return Fail(error)
    }
    let mut seen: HashMap<usize, bool> = HashMap::new(0)
    let mut selected: HashMap<usize, DeclarationId> = HashMap::new(0)
    let mut external_uses: ArrayList<ExternalUse> = ArrayList::new(0)
    let mut reachable: ArrayList<ExternalLocation> = ArrayList::new(0)
    let mut pending: ArrayList<ProviderDemand> = ArrayList::new(checked.roots.length())
    let mut bindings: ArrayList<ProviderBinding> = ArrayList::new(0)
    let mut root: usize = 0
    while root < checked.roots.length() {
        pending.push(ProviderDemand { id: checked.roots⁅root⁆, origin: None })
        root = root + 1
    }
    let mut cursor: usize = 0
    while cursor < pending.length() {
        let demand: ProviderDemand = pending⁅cursor⁆
        let id: DeclarationId = demand.id
        cursor = cursor + 1
        let item: MirFunction = match index.functions.get(id.index) {
            case Some(found): found
            case None: return Fail(ProviderFailure { origin: demand.origin, code: "valkyrie.target.missing_callable", contract_id: id, candidates: [] })
        }
        # Preserve later address demands even after a direct call to the same id.
        let location: ExternalLocation = index.locations.get(id.index).unwrap()
        if item.implementation.c_import().is_some() {
            external_uses.push(ExternalUse { demand: demand, location: location })
            if seen.insert(id.index, true).is_none() { reachable.push(location) }
            continue
        }
        if seen.insert(id.index, true).is_some() {
            match selected.get(id.index) {
                case Some(provider): pending.push(ProviderDemand { id: provider, origin: demand.origin })
                case None: ()
            }
            continue
        }
        reachable.push(location)
        if item.implementation.is_contract() {
            let resolution: ProviderResolution = match resolve_provider(index, checked.provider_candidates, item, environment) {
                case Fine(result): result
                case Fail(error): return Fail(ProviderFailure {
                    origin: demand.origin, code: error.code, contract_id: error.contract_id, candidates: error.candidates
                })
            }
            match resolution {
                case NoCandidate: return Fail(ProviderFailure { origin: demand.origin, code: "valkyrie.target.missing_provider", contract_id: id, candidates: [] })
                case Ambiguous { candidates }: return Fail(ProviderFailure { origin: demand.origin, code: "valkyrie.target.ambiguous_provider", contract_id: id, candidates: candidates })
                case Selected { binding }:
                    bindings.push(binding)
                    let prior: Option<DeclarationId> = selected.insert(id.index, binding.implementation_id)
                    pending.push(ProviderDemand { id: binding.implementation_id, origin: demand.origin })
            }
            continue
        }
        let mut b: usize = 0
        while b < item.blocks.length() {
            let block: MirBlock = item.blocks⁅b⁆
            let mut i: usize = 0
            while i < block.instructions.length() {
                let instruction: MirInstruction = block.instructions⁅i⁆
                let dependency: Option<DeclarationId> = match instruction.kind {
                    case InvokeDirect { declaration, arguments }: Some(declaration)
                    case Closure { declaration, captures }: Some(declaration)
                    else: None
                }
                if dependency.is_some() {
                    pending.push(ProviderDemand { id: dependency.unwrap(), origin: Some(ProviderUse { caller: id, instruction: instruction }) })
                }
                i = i + 1
            }
            b = b + 1
        }
    }
    return Fine(ProviderPlan { environment: environment, bindings: bindings.to_array(),
        external_uses: external_uses.to_array(), reachable: reachable.to_array() })
}
