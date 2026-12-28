namespace valkyrie.toolchain;

using valkyrie.toolchain;
using nyar;
using nyar.language.valkyrie;
using nyar.language.valkyrie.hir.{DeclarationId};
using nyar.language.valkyrie.mir;
using nyar.language.valkyrie.type_table;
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
    representations: [ProviderSlotRepresentation]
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
    let mut host: Option<TargetHostContract> = None
    let mut i: usize = 0
    while i < conditions.requirements.length() {
        match conditions.requirements⁅i⁆ {
            case HostEquals { contract }:
                match reads.option("host_abi") {
                    case Some(value):
                        host = target_host_contract(value)
                        if host.is_none() { return false }
                    case None: ()
                }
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
    match provider_conditions_match(conditions, target, host, features.to_array()) {
        case Some(active): return active
        case None: return false
    }
}

micro provider_conditions_match(conditions: ProviderConditions, platform: Option<CanonicalTarget>, host: Option<TargetHostContract>, features: [utf8]) -> Option<bool> {
    if !conditions.valid { return None }
    let mut active: bool = true
    let mut i: usize = 0
    while i < conditions.requirements.length() {
        match conditions.requirements⁅i⁆ {
            case HostEquals { contract }:
                if contract.length() == 0 || target_host_contract(contract).is_none() { return None }
                if host.is_some() && contract != target_host_contract_text(host.unwrap()) { active = false }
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
# implementation. Only checked provider edges may have different slot types.
micro provider_signature(contract: MirFunction, body: MirFunction, table: TypeTable,
    witnesses: [ProviderSlotRepresentation], types: TypeHostDeclarations) -> bool {
    if body.implementation.is_contract() || !mir_valid_callable_source(body)
        || body.captures.length() != 0 || contract.captures.length() != 0
        || body.params.length() != contract.params.length() { return false }
    let mut i: usize = 0
    let mut w: usize = 0
    while i <= body.params.length() {
        let result_slot: bool = i == body.params.length()
        let required: TypeId = if result_slot { contract.return_type } else { contract.params⁅i⁆.ty }
        let offered: TypeId = if result_slot { body.return_type } else { body.params⁅i⁆.ty }
        if !result_slot && contract.params⁅i⁆.is_mutable != body.params⁅i⁆.is_mutable { return false }
        if required.value != offered.value {
            if w >= witnesses.length() || witnesses⁅w⁆.position != i || !body.implementation.has_body() { return false }
            if !result_slot && (contract.params⁅i⁆.is_mutable || contract.params⁅i⁆.is_self || body.params⁅i⁆.is_self) { return false }
            if witnesses⁅w⁆.type_candidate >= types.candidates.length() { return false }
            let relation: TypeHostCandidate = types.candidates⁅witnesses⁅w⁆.type_candidate⁆
            if !type_table_kind_is_nominal(table, required) || !type_table_kind_is_nominal(table, offered)
                || !type_table_is_closed(table, required) || !type_table_is_closed(table, offered) { return false }
            let language: TypeRecord = table.records⁅required.value as usize⁆
            let representation: TypeRecord = table.records⁅offered.value as usize⁆
            if !relation.matches_types(language, representation) { return false }
            w = w + 1
        }
        i = i + 1
    }
    return w == witnesses.length()
}

private micro provider_representation_applies(mut link: TypeHostLink, declarations: TypeHostDeclarations,
    table: TypeTable, contract: MirFunction, witnesses: [ProviderSlotRepresentation]) -> Result<bool, utf8> {
    let mut i: usize = 0
    while i < witnesses.length() {
        let witness: ProviderSlotRepresentation = witnesses⁅i⁆
        if witness.position > contract.params.length() || witness.type_candidate >= declarations.candidates.length() {
            return Fail("valkyrie.target.invalid_provider_signature")
        }
        let relation: TypeHostCandidate = declarations.candidates⁅witness.type_candidate⁆
        let ty: TypeId = if witness.position == contract.params.length() { contract.return_type } else { contract.params⁅witness.position⁆.ty }
        if !type_table_kind_is_nominal(table, ty) { return Fail("valkyrie.target.invalid_provider_signature") }
        let record: TypeRecord = table.records⁅ty.value as usize⁆
        if record.child_ids.length() != relation.parameter_positions.length() || record.declaration.value != relation.contract.value {
            return Fail("valkyrie.target.invalid_provider_signature")
        }
        let choice: TypeHostChoice = match link.resolve(table, ty) {
            case Fine(value): value
            case Fail(error): return Fail(error.code)
        }
        match choice {
            case ProvidedRepresentation { candidate }:
                if candidate.implementation.value != relation.implementation.value { return Fine(false) }
            case DeclaredDefault: return Fine(false)
            else: return Fail("valkyrie.target.invalid_provider_signature")
        }
        i = i + 1
    }
    return Fine(true)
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

micro resolve_provider(index: ProviderIndex, checked: ValkyrieVerifiedModules, contract: MirFunction,
    table: TypeTable, mut type_link: TypeHostLink) -> Result<ProviderResolution, ProviderFailure> {
    let id: DeclarationId = contract.declaration
    let environment: ProviderEnvironment = type_link.environment
    let candidates: [ValkyrieProviderCandidate] = checked.provider_candidates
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
        match provider_conditions_match(item.conditions, Some(environment.target), Some(environment.host), environment.features) {
            case None: return Fail(ProviderFailure { origin: None, code: "valkyrie.target.invalid_provider_condition", contract_id: id, candidates: [position] })
            case Some(applies): if !applies { continue }
        }
        match provider_representation_applies(type_link, checked.type_hosts, table, contract, item.representations) {
            case Fine(applies): if !applies { continue }
            case Fail(code): return Fail(ProviderFailure { origin: None, code: code, contract_id: id, candidates: [position] })
        }
        let implementation: usize = item.implementation_id.index
        let body: MirFunction = match index.functions.get(implementation) {
            case Some(found): found
            case None: return Fail(ProviderFailure { origin: None, code: "valkyrie.target.missing_provider_body", contract_id: id, candidates: [position] })
        }
        if !index.instances.supports_provider(item) {
            return Fail(ProviderFailure { origin: None, code: "valkyrie.target.invalid_provider_instance", contract_id: id, candidates: [position] })
        }
        if !provider_signature(contract, body, table, item.representations, checked.type_hosts) {
            return Fail(ProviderFailure { origin: None, code: "valkyrie.target.invalid_provider_signature", contract_id: id, candidates: [position] })
        }
        if distinct.insert(implementation, position).is_none() { active.push(position) }
    }
    if active.length() == 0 { return Fine(NoCandidate) }
    if active.length() > 1 { return Fine(Ambiguous { candidates: active.to_array() }) }
    let selected: usize = active⁅0⁆
    return Fine(Selected { binding: ProviderBinding {
        contract_id: id, implementation_id: candidates⁅selected⁆.implementation_id, candidate: selected,
        representations: candidates⁅selected⁆.representations
    } })
}

micro link_node_providers(checked: ValkyrieVerifiedModules, environment: ProviderEnvironment) -> Result<ProviderPlan, ProviderFailure> {
    let mut link: TypeHostLink = TypeHostLink::new(checked.type_hosts, environment)
    return link_node_providers_using(checked, link)
}

micro link_node_providers_using(checked: ValkyrieVerifiedModules, mut type_link: TypeHostLink) -> Result<ProviderPlan, ProviderFailure> {
    let environment: ProviderEnvironment = type_link.environment
    let index: ProviderIndex = match index_provider_inputs(checked) {
        case Fine(built): built
        case Fail(error): return Fail(error)
    }
    let mut seen: HashMap<usize, bool> = HashMap::new(0)
    let mut selected: HashMap<usize, ProviderBinding> = HashMap::new(0)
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
                case Some(binding):
                    match check_provider_use(binding, demand) {
                        case Fine(_): pending.push(ProviderDemand { id: binding.implementation_id, origin: demand.origin })
                        case Fail(error): return Fail(error)
                    }
                case None: ()
            }
            continue
        }
        reachable.push(location)
        if item.implementation.is_contract() {
            let table: TypeTable = checked.mir_modules⁅location.module_index⁆.type_table
            let resolution: ProviderResolution = match resolve_provider(index, checked, item, table, type_link) {
                case Fine(result): result
                case Fail(error): return Fail(ProviderFailure {
                    origin: demand.origin, code: error.code, contract_id: error.contract_id, candidates: error.candidates
                })
            }
            match resolution {
                case NoCandidate: return Fail(ProviderFailure { origin: demand.origin, code: "valkyrie.target.missing_provider", contract_id: id, candidates: [] })
                case Ambiguous { candidates }: return Fail(ProviderFailure { origin: demand.origin, code: "valkyrie.target.ambiguous_provider", contract_id: id, candidates: candidates })
                case Selected { binding }:
                    match check_provider_use(binding, demand) {
                        case Fine(_): ()
                        case Fail(error): return Fail(error)
                    }
                    bindings.push(binding)
                    selected.insert(id.index, binding)
                    pending.push(ProviderDemand { id: binding.implementation_id, origin: demand.origin })
            }
            continue
        }
        let conversions: [DeclarationId] = node_text_dependencies(checked.mir_modules⁅location.module_index⁆.type_table, item, checked.is_root(id))
        let mut conversion: usize = 0
        while conversion < conversions.length() {
            pending.push(ProviderDemand {id: conversions⁅conversion⁆, origin: None})
            conversion = conversion + 1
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

private micro check_provider_use(binding: ProviderBinding, demand: ProviderDemand) -> Result<bool, ProviderFailure> {
    if binding.representations.length() == 0 { return Fine(true) }
    match demand.origin {
        case Some(site):
            match site.instruction.kind {
                case InvokeDirect { declaration, arguments }: return Fine(true)
                else: ()
            }
        case None: ()
    }
    let candidates: [usize] = [binding.candidate]
    return Fail(ProviderFailure { origin: demand.origin, code: "valkyrie.target.unsupported_provider_representation_use",
        contract_id: demand.id, candidates: candidates })
}
