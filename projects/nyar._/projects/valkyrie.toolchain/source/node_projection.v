namespace valkyrie.toolchain;

using valkyrie.toolchain;
using nyar;
using nyar.language.valkyrie;
using nyar.language.valkyrie.mir;
using nyar.language.valkyrie.hir.{DeclarationId};
using nyar.language.valkyrie.type_table;
using nyar.emitter.native.x64.program;
using nyar.emitter.native.host.node;
using std.types.{Result, Fine, Fail, Option, Some, None};
using std.collection.{ArrayList, HashMap};

# One entry per declaration in this verified module set. An ambiguous body is
# rejected only if reachable; an unreferenced declaration creates no target.
class NodeBodyBinding {
    module_index: usize
    function_index: usize
    external_import: Option<Win64Import>
    ambiguous: bool
    target: Option<X64FunctionId>
}

structure NodeBody {
    module_index: usize
    function_index: usize
    target: X64FunctionId
}

structure NodeProviderEdge {
    contract: MirFunction
    implementation: DeclarationId
    representations: [ProviderParameterRepresentation]
}

private micro node_provider_edges(modules: [MirModule], plan: ProviderPlan) -> Result<HashMap<u64, NodeProviderEdge>, utf8> {
    let mut edges: HashMap<u64, NodeProviderEdge> = HashMap::new(0)
    let mut locations: HashMap<usize, ExternalLocation> = HashMap::new(0)
    let mut i: usize = 0
    while i < plan.reachable.length() {
        let site: ExternalLocation = plan.reachable⁅i⁆
        let item: MirFunction = modules⁅site.module_index⁆.functions⁅site.function_index⁆
        if item.implementation.is_contract() { locations.insert(item.declaration.index, site) }
        i = i + 1
    }
    i = 0
    while i < plan.bindings.length() {
        let item: ProviderBinding = plan.bindings⁅i⁆
        i = i + 1
        if item.representations.length() == 0 { continue }
        let site: ExternalLocation = match locations.get(item.contract_id.index) {
            case Some(value): value
            case None: return Fail("missing representation contract")
        }
        let contract: MirFunction = modules⁅site.module_index⁆.functions⁅site.function_index⁆
        edges.insert(item.contract_id.index as u64, NodeProviderEdge {contract: contract,
            implementation: item.implementation_id, representations: item.representations})
    }
    return Fine(edges)
}

micro node_i64_carrier(table: TypeTable, ty: TypeId) -> bool {
    match x64_word_domain(table, ty) {
        case Fine(domain): return domain.signed && domain.width == 64
        case Fail(_): return false
    }
}

micro node_parameters(table: TypeTable, function: MirFunction) -> Result<[NodeParameter], utf8> {
    let mut parameters: ArrayList<NodeParameter> = ArrayList::new(function.params.length())
    let mut p: usize = 0
    while p < function.params.length() {
        let ty: TypeId = function.params⁅p⁆.ty
        if node_i64_carrier(table, ty) {
            parameters.push(SignedBigInt)
        }
        else if node_utf8_span(table, ty) {
            parameters.push(BorrowedUtf8)
        }
        else { return Fail("unsupported parameter layout: " ++ function.symbol) }
        p = p + 1
    }
    return Fine(parameters.to_array())
}

micro index_node_bodies(modules: [MirModule], owners: [utf8], linked: Win64Link) -> Result<HashMap<u64, NodeBodyBinding>, utf8> {
    if modules.length() != owners.length() { return Fail("missing module ownership") }
    let plan: ProviderPlan = linked.providers
    let mut bodies: HashMap<u64, NodeBodyBinding> = HashMap::new(0)
    let mut m: usize = 0
    while m < modules.length() {
        let functions: [MirFunction] = modules⁅m⁆.functions
        let mut f: usize = 0
        while f < functions.length() {
            let candidate: MirFunction = functions⁅f⁆
            let planned: Option<Win64Import> = linked.imports.get(candidate.declaration.index)
            match planned {
                case Some(entry):
                    if !win64_matches_binding(entry, modules⁅m⁆.type_table, candidate) {
                        return Fail("external binding changed after link")
                    }
                    match entry.static_body {
                        case Some(body):
                            if body.file.package_id != owners⁅m⁆ { return Fail("static definition changed owner") }
                        case None: ()
                    }
                case None: ()
            }
            if candidate.entry_block.is_some() || planned.is_some() {
                let key: u64 = candidate.declaration.index as u64
                match bodies.get(key) {
                    case Some(existing):
                        let mut entry: NodeBodyBinding = existing
                        entry.ambiguous = true
                    case None:
                        let previous: Option<NodeBodyBinding> = bodies.insert(key, NodeBodyBinding {
                            module_index: m, function_index: f, external_import: planned, ambiguous: false, target: None
                        })
                }
            }
            f = f + 1
        }
        m = m + 1
    }
    # The contract and its implementation share one reservation, even if the
    # implementation is also reached by a direct source call or function value.
    let mut i: usize = 0
    while i < plan.bindings.length() {
        let relation: ProviderBinding = plan.bindings⁅i⁆
        let body: NodeBodyBinding = match bodies.get(relation.implementation_id.index as u64) {
            case Some(found): found
            case None: return Fail("missing linked implementation")
        }
        if bodies.insert(relation.contract_id.index as u64, body).is_some() { return Fail("conflicting linked implementation") }
        i = i + 1
    }
    return Fine(bodies)
}

# Reserve a target identity before projecting the body so recursive calls share it.
micro demand_node_body(mut builder: X64ModuleBuilder, modules: [MirModule], bodies: HashMap<u64, NodeBodyBinding>, mut pending: ArrayList<NodeBody>, records: NodeRecordLayouts, declaration: DeclarationId) -> Result<X64FunctionId, utf8> {
    let mut binding: NodeBodyBinding = match bodies.get(declaration.index as u64) {
        case Some(entry): entry
        case None: return Fail("missing closed body or target provider")
    }
    if binding.ambiguous { return Fail("ambiguous callable instance") }
    match binding.target {
        case Some(assigned): return Fine(assigned)
        case None: ()
    }
    let function: MirFunction = modules⁅binding.module_index⁆.functions⁅binding.function_index⁆
    if function.implementation.c_import().is_some() { return Fail("C import requires a direct bound call") }
    let table: TypeTable = modules⁅binding.module_index⁆.type_table
    let returns: Option<X64Scalar> = match node_return_carrier(records, table, function.return_type) {
        case Fine(value): value
        case Fail(error): return Fail(error ++ ": " ++ function.symbol)
    }
    if function.captures.length() != 0 { return Fail("unsupported closure environment: " ++ function.symbol) }
    # Internal calls use the projected machine signature. Only the host export
    # boundary converts values to Node parameters.
    let mut parameters: ArrayList<X64Scalar> = ArrayList::new(function.params.length())
    let mut i: usize = 0
    while i < function.params.length() {
        let width: usize = match node_value_width(records, table, function.params⁅i⁆.ty) {
            case Fine(value): value
            case Fail(error): return Fail(error)
        }
        let mut word: usize = 0
        while word < width {
            parameters.push(I64)
            word = word + 1
        }
        i = i + 1
    }
    let target: X64FunctionId = builder.declare_function(X64Signature { parameters: parameters.to_array(), returns: returns })
    binding.target = Some(target)
    pending.push(NodeBody { module_index: binding.module_index, function_index: binding.function_index, target: target })
    return Fine(target)
}

structure NodeProjection {
    program: X64Module
    projected: [NodeBody]
    bindings: HashMap<u64, NodeBodyBinding>
    provider_edges: HashMap<u64, NodeProviderEdge>
    records: NodeRecordLayouts
    exports: [NodeExport]
    roots: [DeclarationId]
}

micro project_node_module(mut builder: X64ModuleBuilder, checked: ValkyrieVerifiedModules, linked: Win64Link, representations: NodeTypeHosts, root: utf8, library: utf8) -> Result<NodeProjection, utf8> {
    let plan: ProviderPlan = linked.providers
    if !win64_node_environment(plan.environment) { return Fail("wrong Node environment") }
    let modules: [MirModule] = checked.mir_modules
    let edges: HashMap<u64, NodeProviderEdge> = match node_provider_edges(modules, plan) {
        case Fine(entries): entries
        case Fail(reason): return Fail(reason)
    }
    let bodies: HashMap<u64, NodeBodyBinding> = match index_node_bodies(modules, checked.module_package_ids, linked) {
        case Fine(entries): entries
        case Fail(reason): return Fail(reason)
    }
    let records: NodeRecordLayouts = match node_record_bindings(modules, representations) {
        case Fine(value): value
        case Fail(error): return Fail(error)
    }
    let mut pending: ArrayList<NodeBody> = ArrayList::new(0)
    let mut exports: ArrayList<NodeExport> = ArrayList::new(0)
    let mut roots: ArrayList<DeclarationId> = ArrayList::new(0)
    let mut m: usize = 0
    while m < modules.length() {
        if checked.module_package_ids⁅m⁆ == root {
            let functions: [MirFunction] = modules⁅m⁆.functions
            let mut i: usize = 0
            while i < functions.length() {
                let function: MirFunction = functions⁅i⁆
                if checked.is_root(function.declaration) {
                    if !node_i64_carrier(modules⁅m⁆.type_table, function.return_type) { return Fail("unsupported Node export result") }
                    let target: X64FunctionId = match demand_node_body(builder, modules, bodies, pending, records, function.declaration) {
                        case Fine(value): value
                        case Fail(error): return Fail(error)
                    }
                    let parameters: [NodeParameter] = match node_parameters(modules⁅m⁆.type_table, function) {
                        case Fine(value): value
                        case Fail(error): return Fail(error)
                    }
                    exports.push(NodeExport { name: node_host_public_name(function.name, CamelCase), function: target, parameters: parameters })
                    roots.push(function.declaration)
                }
                i = i + 1
            }
        }
        m = m + 1
    }
    if exports.length() != checked.roots.length() { return Fail("entry has no materialized body") }
    let mut next: usize = 0
    while next < pending.length() {
        let item: NodeBody = pending⁅next⁆
        match project_node_body(builder, modules, bodies, pending, item, records, edges) {
            case Fail(error): return Fail(error)
            case Fine(_): ()
        }
        next = next + 1
    }
    let surface: [NodeExport] = exports.to_array()
    match node_wrap_exports(builder, surface, library) {
        case Fail(error): return Fail(error)
        case Fine(_): ()
    }
    match builder.finish() {
        case Fail(error): return Fail(error)
        case Fine(program): return Fine(NodeProjection { program: program, projected: pending.to_array(), bindings: bodies,
            provider_edges: edges, records: records, exports: surface, roots: roots.to_array() })
    }
}
