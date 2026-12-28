namespace valkyrie.toolchain;

using valkyrie.toolchain;
using nyar;
using std.text.{encode_char_as_utf8};
using nyar.analysis.integer.{IntegerDomain};
using nyar.language.valkyrie.hir.{DeclarationId, ForeignCImport};
using nyar.language.valkyrie.mir;
using nyar.language.valkyrie.type_table;
using nyar.emitter.native.host.node.{node_valid_c_string};
using nyar.emitter.native.x64.program.{X64ModuleBuilder};
using std.collection.{ArrayList, HashMap};
using std.types.{Result, Fine, Fail, Option, Some, None};

unite Win64CScalar {
    CBoolean
    [constructor] CInteger { domain: IntegerDomain }
    [constructor] CDataPointer { ty: TypeId }
    # Only admissible on a verified in-module leaf, never a DLL parameter.
    StaticBorrow
}

structure Win64Import {
    static_body: Option<Win64StaticBody>
    declaration: DeclarationId
    source: ForeignCImport
    library: utf8
    parameter_types: [TypeId]
    return_type: TypeId
    parameters: [Win64CScalar]
    result: Win64CScalar
}

structure Win64Link {
    providers: ProviderPlan
    imports: HashMap<usize, Win64Import>
}

# PE module names fold ASCII only. The exported symbol remains byte exact.
micro win64_library_name(name: utf8) -> utf8 {
    let mut result: utf8 = ""
    let mut i: usize = 0
    while i < name.length() {
        result = result ++ encode_char_as_utf8(name⁅i⁆.to_ascii_lowercase())
        i = i + 1
    }
    return result
}

micro win64_c_scalar(table: TypeTable, ty: TypeId) -> Option<Win64CScalar> {
    if node_data_pointer(table, ty, false).is_some() { return Some(CDataPointer { ty: ty }) }
    if !type_table_is_closed(table, ty) || type_table_child_count(table, ty) != 0 { return None }
    if x64_word_boolean(table, ty) { return Some(CBoolean) }
    match x64_word_domain(table, ty) {
        case Fine(domain):
            if domain.width == 32 || domain.width == 64 { return Some(CInteger { domain: domain }) }
        case Fail(_): ()
    }
    return None
}

micro win64_prototype(table: TypeTable, function: MirFunction, foreign: ForeignCImport) -> Option<Win64Import> {
    if !node_valid_c_string(foreign.library) || !node_valid_c_string(foreign.symbol)
        || function.entry_block.is_some() || function.blocks.length() != 0 || function.captures.length() != 0 { return None }
    let result: Win64CScalar = match win64_c_scalar(table, function.return_type) {
        case Some(value): value
        case None: return None
    }
    let mut types: ArrayList<TypeId> = ArrayList::new(function.params.length())
    let mut parameters: ArrayList<Win64CScalar> = ArrayList::new(function.params.length())
    let mut i: usize = 0
    while i < function.params.length() {
        let param: MirParam = function.params⁅i⁆
        if param.is_self || param.is_mutable { return None }
        types.push(param.ty)
        match win64_c_scalar(table, param.ty) {
            case Some(value): parameters.push(value)
            case None:
                if !win64_library_name(foreign.library).ends_with(".lib") || !type_table_is_class(table, param.ty)
                    || !type_table_is_closed(table, param.ty) { return None }
                parameters.push(StaticBorrow)
        }
        i = i + 1
    }
    return Some(Win64Import { static_body: None, declaration: function.declaration, source: foreign, library: win64_library_name(foreign.library),
        parameter_types: types.to_array(), return_type: function.return_type,
        parameters: parameters.to_array(), result: result })
}

micro win64_same_scalar(a: Win64CScalar, b: Win64CScalar) -> bool {
    match a {
        case StaticBorrow:
            match b {
                case StaticBorrow: return true
                else: return false
            }
        case CBoolean:
            match b {
                case CBoolean: return true
                else: return false
            }
        case CInteger { domain: left }:
            match b {
                case CInteger { domain: right }: return left.width == right.width && left.signed == right.signed
                else: return false
            }
        case CDataPointer { ty: left }:
            match b {
                # All linked MIR modules share the final closed type table.
                case CDataPointer { ty: right }: return left.value == right.value
                else: return false
            }
    }
}

micro win64_same_prototype(a: Win64Import, b: Win64Import) -> bool {
    if !win64_same_scalar(a.result, b.result) || a.parameters.length() != b.parameters.length() { return false }
    let mut i: usize = 0
    while i < a.parameters.length() {
        if !win64_same_scalar(a.parameters⁅i⁆, b.parameters⁅i⁆) { return false }
        i = i + 1
    }
    return true
}

micro win64_reference_pair(entry: Win64Import) -> bool {
    if entry.parameters.length() != 2 || entry.parameter_types.length() != 2
        || entry.parameter_types⁅0⁆.value != entry.parameter_types⁅1⁆.value { return false }
    match entry.result { case CBoolean: () else: return false }
    match entry.parameters⁅0⁆ { case StaticBorrow: () else: return false }
    match entry.parameters⁅1⁆ { case StaticBorrow: return true else: return false }
}

# Equal ABI permits slot sharing but cannot substitute another source signature.
micro win64_matches_binding(entry: Win64Import, table: TypeTable, function: MirFunction) -> bool {
    if entry.library.ends_with(".lib") != entry.static_body.is_some() { return false }
    if entry.declaration.index != function.declaration.index || entry.return_type.value != function.return_type.value
        || entry.parameter_types.length() != function.params.length() { return false }
    let mut i: usize = 0
    while i < function.params.length() {
        if entry.parameter_types⁅i⁆.value != function.params⁅i⁆.ty.value { return false }
        i = i + 1
    }
    match function.implementation.c_import() {
        case None: return false
        case Some(foreign):
            if entry.source.library != foreign.library || entry.source.symbol != foreign.symbol { return false }
            match win64_prototype(table, function, foreign) {
                case Some(actual): return actual.library == entry.library && win64_same_prototype(actual, entry)
                case None: return false
            }
    }
}

micro win64_import_error(demand: ProviderDemand, code: utf8) -> ProviderFailure {
    return ProviderFailure { origin: demand.origin, code: code, contract_id: demand.id, candidates: [] }
}

micro win64_node_platform() -> utf8 {
    return "x86_64-pc-windows-msvc"
}

micro win64_node_environment(environment: ProviderEnvironment) -> bool {
    match environment.host {
        case NoHostContract: return false
        case NodeApi: ()
    }
    match parse_target_resolution(win64_node_platform()) {
        case Resolved { target }: return canonical_target_equals(target, environment.target)
        else: return false
    }
}

# Only project the external frontier of the original graph. Nominal ids stay
# distinct even when two declarations can use the same PE import slot.
micro link_win64_imports(modules: [MirModule], owners: [utf8], plan: ProviderPlan, mut builder: X64ModuleBuilder,
    members: [Win64ArchiveMember], layouts: Win64StaticLayouts) -> Result<Win64Link, ProviderFailure> {
    let mut imports: HashMap<usize, Win64Import> = HashMap::new(0)
    let mut symbols: HashMap<utf8, ArrayList<Win64Import>> = HashMap::new(0)
    if plan.external_uses.length() != 0 && !win64_node_environment(plan.environment) {
        return Fail(win64_import_error(plan.external_uses⁅0⁆.demand, "valkyrie.target.invalid_import_environment"))
    }
    let mut i: usize = 0
    while i < plan.external_uses.length() {
        let reference: ExternalUse = plan.external_uses⁅i⁆
        let demand: ProviderDemand = reference.demand
        i = i + 1
        let invalid: utf8 = "valkyrie.target.invalid_c_import"
        let indirect: utf8 = "valkyrie.target.unsupported_c_address"
        match demand.origin {
            case Some(site):
                match site.instruction.kind {
                    case InvokeDirect { declaration, arguments }: ()
                    else: return Fail(win64_import_error(demand, indirect))
                }
            case None: return Fail(win64_import_error(demand, indirect))
        }
        let key: usize = demand.id.index
        if imports.get(key).is_some() { continue }
        if reference.location.module_index >= modules.length() { return Fail(win64_import_error(demand, invalid)) }
        let owner: MirModule = modules⁅reference.location.module_index⁆
        if reference.location.function_index >= owner.functions.length() { return Fail(win64_import_error(demand, invalid)) }
        let item: MirFunction = owner.functions⁅reference.location.function_index⁆
        if item.declaration.index != key || item.implementation.c_import().is_none() { return Fail(win64_import_error(demand, invalid)) }
        let table: TypeTable = owner.type_table
        let mut entry: Win64Import = match win64_prototype(table, item, item.implementation.c_import().unwrap()) {
            case Some(found): found
            case None: return Fail(win64_import_error(demand, invalid))
        }
        if entry.library.ends_with(".lib") {
            if owners.length() != modules.length() { return Fail(win64_import_error(demand, invalid)) }
            let package_id: utf8 = owners⁅reference.location.module_index⁆
            match bind_win64_static(builder, members, package_id, entry, table, layouts) {
                case Fine(body): entry.static_body = Some(body)
                case Fail(code): return Fail(win64_import_error(demand, code))
            }
            imports.insert(key, entry)
            continue
        }
        match symbols.get(entry.source.symbol) {
            case Some(bucket):
                let mut j: usize = 0
                while j < bucket.length() {
                    let prior: Win64Import = bucket⁅j⁆
                    if prior.library == entry.library {
                        if !win64_same_prototype(prior, entry) {
                            return Fail(win64_import_error(demand, "valkyrie.target.conflicting_c_prototype"))
                        }
                        break
                    }
                    j = j + 1
                }
                if j == bucket.length() { bucket.push(entry) }
            case None:
                let mut fresh: ArrayList<Win64Import> = ArrayList::new(1)
                fresh.push(entry)
                let previous: Option<ArrayList<Win64Import>> = symbols.insert(entry.source.symbol, fresh)
        }
        let replaced: Option<Win64Import> = imports.insert(key, entry)
    }
    return Fine(Win64Link { providers: plan, imports: imports })
}
