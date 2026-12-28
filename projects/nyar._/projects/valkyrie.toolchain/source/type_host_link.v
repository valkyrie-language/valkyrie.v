namespace valkyrie.toolchain;

using valkyrie.toolchain;
using nyar.language.valkyrie;
using nyar.language.valkyrie.mir;
using nyar.language.valkyrie.type_table;
using std.collection.{ArrayList, HashMap};
using std.types.{Result, Fine, Fail, Option, Some, None};

unite TypeHostChoice {
    OrdinaryRepresentation
    DeclaredDefault
    [constructor] ProvidedRepresentation { candidate: TypeHostCandidate }
}

micro resolve_node_type_host(mut link: TypeHostLink, table: TypeTable, ty: TypeId) -> Result<TypeHostChoice, TypeHostFailure> {
    match link.resolve(table, ty) {
        case Fail(error): return Fail(error)
        case Fine(choice):
            match choice {
                case ProvidedRepresentation { candidate }:
                    let contract: TypeHostContract = link.contracts.get(candidate.contract.value as u64).unwrap()
                    if contract.is_class || candidate.opaque {
                        let related: [DeclarationSite] = [candidate.origin]
                        return Fail(TypeHostFailure {code: "valkyrie.target.unsupported_type_provider",
                            contract: contract.origin, candidates: related})
                    }
                else: ()
            }
            return Fine(choice)
    }
}

private micro check_node_type_host(mut link: TypeHostLink, mut seen: HashMap<u64, bool>, table: TypeTable, ty: TypeId) -> Result<bool, TypeHostFailure> {
    if seen.insert(ty.value as u64, true).is_some() { return Fine(true) }
    match resolve_node_type_host(link, table, ty) {
        case Fine(_): ()
        case Fail(error): return Fail(error)
    }
    # Tuples embed their components. References, data pointers and function values
    # do not embed the representation they refer to. Calls and loads demand it.
    let record: TypeRecord = table.records⁅ty.value as usize⁆
    match record.kind {
        case Tuple:
            let mut i: usize = 0
            while i < record.child_ids.length() {
                match check_node_type_host(link, seen, table, TypeId {value: record.child_ids⁅i⁆}) {
                    case Fine(_): ()
                    case Fail(error): return Fail(error)
                }
                i = i + 1
            }
        else: ()
    }
    return Fine(true)
}

structure NodeTypeHosts {
    bindings: HashMap<u64, TypeHostChoice>
    contracts: HashMap<u64, TypeHostContract>
}

# For each parameter of the providing declaration, use the corresponding
# argument of the language contract. No new language equality is implied.
micro provider_representation_arguments(candidate: TypeHostCandidate, arguments: [u32]) -> Option<[u32]> {
    if candidate.parameter_positions.length() != arguments.length() { return None }
    let mut mapped: ArrayList<u32> = ArrayList::new(arguments.length())
    let mut i: usize = 0
    while i < candidate.parameter_positions.length() {
        let position: usize = candidate.parameter_positions⁅i⁆
        if position >= arguments.length() { return None }
        mapped.push(arguments⁅position⁆)
        i = i + 1
    }
    return Some(mapped.to_array())
}

micro empty_node_type_hosts() -> NodeTypeHosts {
    return NodeTypeHosts {bindings: HashMap::new(0), contracts: HashMap::new(0)}
}

# Freeze choices from the original reachable graph, before optimization.
micro link_node_type_hosts(input: ValkyrieVerifiedModules, plan: ProviderPlan, mut link: TypeHostLink) -> Result<NodeTypeHosts, TypeHostFailure> {
    if input.type_hosts.contracts.length() == 0 { return Fine(empty_node_type_hosts()) }
    let mut seen: HashMap<u64, bool> = HashMap::new(0)
    let mut i: usize = 0
    while i < plan.reachable.length() {
        let site: ExternalLocation = plan.reachable⁅i⁆
        let file: MirModule = input.mir_modules⁅site.module_index⁆
        let body: MirFunction = file.functions⁅site.function_index⁆
        match check_node_type_host(link, seen, file.type_table, body.return_type) {
            case Fine(_): ()
            case Fail(error): return Fail(error)
        }
        let mut j: usize = 0
        while j < body.params.length() {
            match check_node_type_host(link, seen, file.type_table, body.params⁅j⁆.ty) {
                case Fine(_): ()
                case Fail(error): return Fail(error)
            }
            j = j + 1
        }
        j = 0
        let mut values: HashMap<u64, TypeId> = HashMap::new(body.value_count as usize)
        while j < body.blocks.length() {
            let block: MirBlock = body.blocks⁅j⁆
            let mut k: usize = 0
            while k < block.instructions.length() {
                let instruction: MirInstruction = block.instructions⁅k⁆
                values.insert(instruction.result as u64, instruction.ty)
                k = k + 1
            }
            j = j + 1
        }
        j = 0
        while j < body.blocks.length() {
            let block: MirBlock = body.blocks⁅j⁆
            let mut k: usize = 0
            while k < block.instructions.length() {
                let instruction: MirInstruction = block.instructions⁅k⁆
                match check_node_type_host(link, seen, file.type_table, instruction.ty) {
                    case Fine(_): ()
                    case Fail(error): return Fail(error)
                }
                let fallback_owner: Option<TypeId> = match instruction.kind {
                    case StructNew { declaration, field_ids, field_values }: Some(instruction.ty)
                    case FieldGet { object, field }: values.get(object as u64)
                    case FieldReplace { object, field, value }: Some(instruction.ty)
                    case FieldSet { object, field, value }: values.get(object as u64)
                    else: None
                }
                match fallback_owner {
                    case Some(ty):
                        match link.resolve(file.type_table, ty) {
                            case Fail(error): return Fail(error)
                            case Fine(choice):
                                match choice {
                                    case ProvidedRepresentation { candidate }:
                                        let contract: TypeHostContract = link.contracts.get(candidate.contract.value as u64).unwrap()
                                        let related: [DeclarationSite] = [candidate.origin]
                                        return Fail(TypeHostFailure {code: "valkyrie.target.unavailable_fallback_member",
                                            contract: contract.origin, candidates: related})
                                    else: ()
                                }
                        }
                    case None: ()
                }
                k = k + 1
            }
            j = j + 1
        }
        i = i + 1
    }
    return Fine(NodeTypeHosts {bindings: link.resolved, contracts: link.contracts})
}

structure TypeHostFailure {
    code: utf8
    contract: DeclarationSite
    candidates: [DeclarationSite]
}

# This query belongs to a single verified type table and implementation
# environment. The candidate index by declaration never supplies a layout.
class TypeHostLink {
    environment: ProviderEnvironment
    contracts: HashMap<u64, TypeHostContract>
    candidates: HashMap<u64, ArrayList<TypeHostCandidate>>
    resolved: HashMap<u64, TypeHostChoice>
}

imply TypeHostLink {
    micro new(declarations: TypeHostDeclarations, environment: ProviderEnvironment) -> Self {
        let mut contracts: HashMap<u64, TypeHostContract> = HashMap::new(declarations.contracts.length())
        let mut candidates: HashMap<u64, ArrayList<TypeHostCandidate>> = HashMap::new(declarations.contracts.length())
        let mut i: usize = 0
        while i < declarations.contracts.length() {
            let item: TypeHostContract = declarations.contracts⁅i⁆
            contracts.insert(item.declaration.value as u64, item)
            i = i + 1
        }
        i = 0
        while i < declarations.candidates.length() {
            let item: TypeHostCandidate = declarations.candidates⁅i⁆
            let key: u64 = item.contract.value as u64
            match candidates.get(key) {
                case Some(entries): entries.push(item)
                case None:
                    let mut entries: ArrayList<TypeHostCandidate> = ArrayList::new(1)
                    entries.push(item)
                    candidates.insert(key, entries)
            }
            i = i + 1
        }
        return TypeHostLink { environment: environment, contracts: contracts, candidates: candidates, resolved: HashMap::new(0) }
    }

    # Input is a type demanded by target projection, in its verified table.
    # Indirection does not demand a pointee layout. Callers demand one at access.
    micro resolve(mut self, table: TypeTable, ty: TypeId) -> Result<TypeHostChoice, TypeHostFailure> {
        if self.contracts.length() == 0 || !type_table_kind_is_nominal(table, ty) { return Fine(OrdinaryRepresentation) }
        let record: TypeRecord = table.records⁅ty.value as usize⁆
        let key: u64 = record.declaration.value as u64
        let contract: TypeHostContract = match self.contracts.get(key) {
            case Some(item): item
            case None: return Fine(OrdinaryRepresentation)
        }
        match self.resolved.get(ty.value as u64) {
            case Some(choice): return Fine(choice)
            case None: ()
        }
        if record.child_ids.length() != contract.arity || !type_table_is_closed(table, ty) {
            return Fail(TypeHostFailure {code: "valkyrie.target.open_type_representation", contract: contract.origin, candidates: []})
        }
        let mut choice: TypeHostChoice = DeclaredDefault
        let mut selected: ArrayList<DeclarationSite> = ArrayList::new(0)
        let mut identities: HashMap<u64, bool> = HashMap::new(0)
        let environment: ProviderEnvironment = self.environment
        match provider_conditions_match(contract.conditions, Some(environment.target), Some(environment.host), environment.features) {
            case None: return Fail(TypeHostFailure {code: "valkyrie.target.invalid_type_provider_condition", contract: contract.origin, candidates: []})
            case Some(applies):
                if !applies { return Fail(TypeHostFailure {code: "valkyrie.target.inactive_type_contract", contract: contract.origin, candidates: []}) }
        }
        match self.candidates.get(key) {
            case Some(entries):
                let mut i: usize = 0
                while i < entries.length() {
                    let item: TypeHostCandidate = entries⁅i⁆
                    i = i + 1
                    match provider_conditions_match(item.conditions, Some(environment.target), Some(environment.host), environment.features) {
                        case None:
                            let related: [DeclarationSite] = [item.origin]
                            return Fail(TypeHostFailure {code: "valkyrie.target.invalid_type_provider_condition", contract: contract.origin, candidates: related})
                        case Some(applies): if !applies { continue }
                    }
                    if identities.insert(item.implementation.value as u64, true).is_none() {
                        choice = ProvidedRepresentation { candidate: item }
                        selected.push(item.origin)
                    }
                }
            case None: ()
        }
        if selected.length() > 1 {
            return Fail(TypeHostFailure {code: "valkyrie.target.ambiguous_type_provider", contract: contract.origin, candidates: selected.to_array()})
        }
        if selected.length() == 0 && !contract.has_default {
            return Fail(TypeHostFailure {code: "valkyrie.target.missing_type_provider", contract: contract.origin, candidates: []})
        }
        self.resolved.insert(ty.value as u64, choice)
        return Fine(choice)
    }
}
