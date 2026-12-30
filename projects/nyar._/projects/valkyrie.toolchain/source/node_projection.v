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
using std.io;

# One entry per declaration in this verified module set. An ambiguous body is
# rejected only if reachable; an unreferenced declaration creates no target.
class NodeBodyBinding {
    module_index: usize
    function_index: usize
    external_import: Option<Win64Import>
    ambiguous: bool
    target: Option<X64FunctionId>
    frame_proof: Option<MirFrameObjects>
}

structure NodeBody {
    module_index: usize
    function_index: usize
    target: X64FunctionId
    return_transport: X64InternalReturn
    frame: MirFrameObjects
}

structure NodeProviderEdge {
    contract: MirFunction
    implementation: DeclarationId
    representations: [ProviderSlotRepresentation]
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
        let site: ExternalLocation = match locations.get(item.contract_id.index) {
            case Some(value): value
            case None: return Fail("missing linked contract")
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
        if node_borrowed_value(table, function.params⁅p⁆) { return Fail("host export cannot borrow a value position") }
        if node_i64_carrier(table, ty) {
            parameters.push(SignedBigInt)
        }
        else if node_utf8_span(table, ty) || node_text_binding(table, ty).is_some() {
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
                            module_index: m, function_index: f, external_import: planned, ambiguous: false, target: None, frame_proof: None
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

private micro node_verify_frame_call(declaration: DeclarationId, function: MirFunction, frame: MirFrameObjects,
    loans: [MirFrameArgument], records: NodeRecordLayouts, table: TypeTable, selected: Option<NodeProviderEdge>
) -> Result<bool, utf8> {
    if frame.parameters.length() != loans.length() { return Fail("missing source reference loans") }
    if loans.length() != 0 && declaration.index != function.declaration.index {
        if selected.is_none() { return Fail("reference requires a linked source call") }
        let edge: NodeProviderEdge = selected.unwrap()
        if declaration.index != edge.contract.declaration.index || edge.implementation.index != function.declaration.index
            || !edge.contract.implementation.is_contract() || !function.implementation.has_body()
            || edge.contract.params.length() != function.params.length() || function.captures.length() != 0 {
            return Fail("invalid source reference binding")
        }
        let mut p: usize = 0
        while p < loans.length() {
            let slot: usize = loans⁅p⁆.position
            if slot >= function.params.length() { return Fail("missing reference parameter") }
            let required: MirParam = edge.contract.params⁅slot⁆
            let offered: MirParam = function.params⁅slot⁆
            if required.ty.value != offered.ty.value || required.is_mutable != offered.is_mutable
                || required.is_self != offered.is_self { return Fail("incompatible source reference binding") }
            p = p + 1
        }
    }
    let mut i: usize = 0
    while i < loans.length() {
        let loan: MirFrameArgument = loans⁅i⁆
        if loan.position != frame.parameters⁅i⁆ || loan.position >= function.params.length() {
            return Fail("unproven frame argument position")
        }
        let parameter: MirParam = function.params⁅loan.position⁆
        if loan.ty.value != parameter.ty.value { return Fail("different frame reference type") }
        if parameter.is_mutable && !loan.writable { return Fail("mutable frame parameter requires a writable argument") }
        let owner: TypeDeclId = table.records⁅loan.ty.value as usize⁆.declaration
        match node_class_layout(records, table, loan.ty, owner) {
            case Fine(_): ()
            case Fail(error): return Fail(error)
        }
        i = i + 1
    }
    return Fine(true)
}

# Reserve a target identity before projecting the body so recursive calls share it.
# Validate each reference edge even when a prior edge reserved the same target.
micro demand_node_body(mut builder: X64ModuleBuilder, modules: [MirModule], bodies: HashMap<u64, NodeBodyBinding>, mut pending: ArrayList<NodeBody>, records: NodeRecordLayouts, declaration: DeclarationId, loans: [MirFrameArgument]) -> Result<X64FunctionId, utf8> {
    return demand_node_target(builder, modules, bodies, pending, records, declaration, Some(loans), None)
}

micro demand_node_target(mut builder: X64ModuleBuilder, modules: [MirModule], bodies: HashMap<u64, NodeBodyBinding>,
    mut pending: ArrayList<NodeBody>, records: NodeRecordLayouts, declaration: DeclarationId,
    actual: Option<[MirFrameArgument]>, selected: Option<NodeProviderEdge>
) -> Result<X64FunctionId, utf8> {
    let mut binding: NodeBodyBinding = match bodies.get(declaration.index as u64) {
        case Some(entry): entry
        case None: return Fail("missing closed body or target provider")
    }
    if binding.ambiguous { return Fail("ambiguous callable instance") }
    let function: MirFunction = modules⁅binding.module_index⁆.functions⁅binding.function_index⁆
    if function.implementation.c_import().is_some() { return Fail("C import requires a direct bound call") }
    let table: TypeTable = modules⁅binding.module_index⁆.type_table
    let frame: MirFrameObjects = match binding.frame_proof {
        case Some(found): found
        case None:
            match mir_scoped_objects(function, table) {
                case Fine(found): found
                case Fail(error): return Fail(error ++ ": " ++ function.symbol)
            }
    }
    match actual {
        case Some(loans):
            match node_verify_frame_call(declaration, function, frame, loans, records, table, selected) {
                case Fine(_): ()
                case Fail(error): return Fail(error ++ ": " ++ function.symbol)
            }
        case None:
            # MIR has already matched the closure signature and captures. The
            # linked implementation must preserve every reference requirement.
            if declaration.index != function.declaration.index {
                if selected.is_none() { return Fail("missing callback provider") }
                let edge: NodeProviderEdge = selected.unwrap()
                if edge.contract.declaration.index != declaration.index || edge.implementation.index != function.declaration.index
                    || !function.implementation.has_body() || function.captures.length() != 0
                    || edge.contract.params.length() != function.params.length() { return Fail("invalid callback provider") }
                let mut p: usize = 0
                while p < function.params.length() {
                    let required: MirParam = edge.contract.params⁅p⁆
                    let offered: MirParam = function.params⁅p⁆
                    if required.is_mutable != offered.is_mutable || required.is_self != offered.is_self
                        || (required.ty.value != offered.ty.value && (type_table_is_class(table, required.ty) || type_table_is_class(table, offered.ty))) {
                        return Fail("incompatible callback permission")
                    }
                    p = p + 1
                }
            }
    }
    match binding.target {
        case Some(assigned): return Fine(assigned)
        case None: ()
    }
    let transport: X64InternalReturn = match node_return_transport(records, table, function.return_type) {
        case Fine(value): value
        case Fail(error): return Fail(error ++ ": " ++ function.symbol)
    }
    # Internal calls use the projected machine signature. Only the host export
    # boundary converts values to Node parameters.
    let mut parameters: ArrayList<X64Scalar> = ArrayList::new(function.params.length())
    if transport.result_parameter_count() != 0 { parameters.push(I64) }
    parameters.push(I64) # Synchronous host context
    parameters.push(I64) # Closure environment, null for direct calls
    let mut i: usize = 0
    while i < function.params.length() {
        if node_borrowed_value(table, function.params⁅i⁆) {
            parameters.push(I64)
            i = i + 1
            continue
        }
        let width: usize = match node_parameter_width(records, table, function.params⁅i⁆.ty, frame.parameters, i) {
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
    let target: X64FunctionId = builder.declare_function(X64Signature { parameters: parameters.to_array(), returns: transport.register_result() })
    binding.target = Some(target)
    binding.frame_proof = Some(frame)
    pending.push(NodeBody { module_index: binding.module_index, function_index: binding.function_index,
        target: target, return_transport: transport, frame: frame })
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

micro project_node_module(mut builder: X64ModuleBuilder, checked: ValkyrieVerifiedModules, linked: Win64Link, records: NodeRecordLayouts, root: utf8, library: utf8, trace: bool) -> Result<NodeProjection, utf8> {
    let plan: ProviderPlan = linked.providers
    if !win64_node_environment(plan.environment) { return Fail("wrong Node environment") }
    let modules: [MirModule] = checked.mir_modules
    let indexing_started: i64 = node_build_stage_begin(trace, "projection_index")
    let edges: HashMap<u64, NodeProviderEdge> = match node_provider_edges(modules, plan) {
        case Fine(entries): entries
        case Fail(reason): return Fail(reason)
    }
    let bodies: HashMap<u64, NodeBodyBinding> = match index_node_bodies(modules, checked.module_package_ids, linked) {
        case Fine(entries): entries
        case Fail(reason): return Fail(reason)
    }
    let mut pending: ArrayList<NodeBody> = ArrayList::new(0)
    node_build_stage_end(trace, "projection_index", indexing_started)
    let exports_started: i64 = node_build_stage_begin(trace, "projection_exports")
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
                    if function.captures.length() != 0 { return Fail("captured export has no environment") }
                    if !node_i64_carrier(modules⁅m⁆.type_table, function.return_type) { return Fail("unsupported Node export result") }
                    let target: X64FunctionId = match node_export_target(builder, modules, bodies, pending, records, modules⁅m⁆.type_table, function, library) {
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
    node_build_stage_end(trace, "projection_exports", exports_started)
    let bodies_started: i64 = node_build_stage_begin(trace, "projection_bodies")
    let mut last_trace: i64 = bodies_started
    let mut next: usize = 0
    while next < pending.length() {
        let item: NodeBody = pending⁅next⁆
        if trace {
            let now: i64 = std.io.monotonic()
            if now - last_trace >= 1000 {
                valkyrie_stage_trace("valkyrie.stage node.projection_bodies.progress processed={next} queued={pending.length() - next}")
                last_trace = now
            }
        }
        match project_node_body(builder, modules, bodies, pending, item, records, edges, library) {
            case Fail(error): return Fail(error)
            case Fine(_): ()
        }
        next = next + 1
    }
    node_build_stage_end(trace, "projection_bodies", bodies_started)
    let wrapping_started: i64 = node_build_stage_begin(trace, "projection_wrappers")
    let surface: [NodeExport] = exports.to_array()
    match node_wrap_exports(builder, surface, library, true) {
        case Fail(error): return Fail(error)
        case Fine(_): ()
    }
    node_build_stage_end(trace, "projection_wrappers", wrapping_started)
    let finish_started: i64 = node_build_stage_begin(trace, "projection_finish")
    match builder.finish() {
        case Fail(error): return Fail(error)
        case Fine(program):
            node_build_stage_end(trace, "projection_finish", finish_started)
            return Fine(NodeProjection { program: program, projected: pending.to_array(), bindings: bodies,
                provider_edges: edges, records: records, exports: surface, roots: roots.to_array() })
    }
}
