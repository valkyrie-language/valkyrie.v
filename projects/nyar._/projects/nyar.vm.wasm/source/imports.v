namespace nyar.vm.wasm;

using nyar.vm.wasm;
using std.types.{Result, Fine, Fail, Option, Some, None};
using std.collection.{ArrayList};

# 宿主提供方给出的导入能力。module/name 是查找输入，描述是提供方实际类型；
# 匹配只在描述层进行，不运行任何宿主回调或模块 start 代码。
structure WasmHostImport {
    module: utf8
    name: utf8
    descriptor: WasmImportType
}

# 已绑定的导入：保留请求侧与提供侧两侧描述，实例化按槽位引用，不在热路径重新按名查找。
structure WasmBoundImport {
    request: WasmImport
    provider: WasmHostImport
}

# 导入匹配失败分类。缺导入、类别不符、签名/类型/limits/可变性不符分别归到各自类别。
unite WasmImportMatchError {
    MissingImport { module: utf8, name: utf8 }
    KindMismatch { module: utf8, name: utf8 }
    FunctionTypeMismatch { module: utf8, name: utf8 }
    LimitsMismatch { module: utf8, name: utf8 }
    GlobalTypeMismatch { module: utf8, name: utf8 }
    TableElementTypeMismatch { module: utf8, name: utf8 }
    MutabilityMismatch { module: utf8, name: utf8 }
}

# 单条描述配对：先核对类别，再按类别做结构等价或 limits 子类型匹配。
micro match_descriptors(request: WasmImport, provider: WasmHostImport) -> Result<unit, WasmImportMatchError> {
    match request.descriptor {
        case ImportFunc { sig: required_sig }:
            match provider.descriptor {
                case ImportFunc { sig: provided_sig }:
                    if wasm_func_type_equivalent(required_sig, provided_sig) {
                        return Fine(unit)
                    }
                    return Fail(FunctionTypeMismatch { module: request.module, name: request.name })
                else:
                    return Fail(KindMismatch { module: request.module, name: request.name })
            }
        case ImportMemory { memory: required_memory }:
            match provider.descriptor {
                case ImportMemory { memory: provided_memory }:
                    if wasm_limits_match(required_memory.limits, provided_memory.limits) {
                        return Fine(unit)
                    }
                    return Fail(LimitsMismatch { module: request.module, name: request.name })
                else:
                    return Fail(KindMismatch { module: request.module, name: request.name })
            }
        case ImportTable { table: required_table }:
            match provider.descriptor {
                case ImportTable { table: provided_table }:
                    if !wasm_value_type_equal(required_table.element_type, provided_table.element_type) {
                        return Fail(TableElementTypeMismatch { module: request.module, name: request.name })
                    }
                    if !wasm_limits_match(required_table.limits, provided_table.limits) {
                        return Fail(LimitsMismatch { module: request.module, name: request.name })
                    }
                    return Fine(unit)
                else:
                    return Fail(KindMismatch { module: request.module, name: request.name })
            }
        case ImportGlobal { global: required_global }:
            match provider.descriptor {
                case ImportGlobal { global: provided_global }:
                    if required_global.mutable != provided_global.mutable {
                        return Fail(MutabilityMismatch { module: request.module, name: request.name })
                    }
                    if !wasm_value_type_equal(required_global.value_type, provided_global.value_type) {
                        return Fail(GlobalTypeMismatch { module: request.module, name: request.name })
                    }
                    return Fine(unit)
                else:
                    return Fail(KindMismatch { module: request.module, name: request.name })
            }
    }
}

# 按 (module, name) 在提供方表中定位；名称只是查找键，命中后才做类型核对。
micro find_provider(providers: [WasmHostImport], module: utf8, name: utf8) -> Option<WasmHostImport> {
    let mut index: usize = 0
    while index < providers.length() {
        let candidate: WasmHostImport = providers⁅index⁆
        if candidate.module == module && candidate.name == name {
            return Some(candidate)
        }
        index = index + 1
    }
    return None
}

# 全量导入匹配：任一导入缺失或不符即在 start 之前失败；成功才产出绑定表。
# 本函数不触碰实例资源、不调用 start 或宿主回调，失败路径上没有任何 guest 代码执行。
micro wasm_match_imports(requests: [WasmImport], providers: [WasmHostImport]) -> Result<[WasmBoundImport], WasmImportMatchError> {
    let mut bound: ArrayList<WasmBoundImport> = ArrayList::new(requests.length())
    let mut index: usize = 0
    while index < requests.length() {
        let request: WasmImport = requests⁅index⁆
        match find_provider(providers, request.module, request.name) {
            case None:
                return Fail(MissingImport { module: request.module, name: request.name })
            case Some(provider):
                match match_descriptors(request, provider) {
                    case Fine(unit):
                        bound.push(WasmBoundImport { request: request, provider: provider })
                    case Fail(error):
                        return Fail(error)
                }
        }
        index = index + 1
    }
    return Fine(bound.to_array())
}
