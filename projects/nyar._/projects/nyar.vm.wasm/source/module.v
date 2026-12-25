namespace nyar.vm.wasm;

using nyar.vm.wasm;
using std.types.{Result, Fine, Fail, Option, Some, None};

# 导入描述按类别分组。函数携带已解析的签名；表/内存/全局携带各自类型。
# 格式库负责把类型索引解析成这些描述；本包不回退到类型索引数字反查签名。
unite WasmImportType {
    ImportFunc { sig: WasmFuncType }
    ImportTable { table: WasmTableType }
    ImportMemory { memory: WasmMemoryType }
    ImportGlobal { global: WasmGlobalType }
}

structure WasmImport {
    module: utf8
    name: utf8
    descriptor: WasmImportType
}

structure WasmExport {
    name: utf8
    kind: WasmExternalKind
    index: u32
}

# 已解码的 Wasm 模块描述。索引空间按 Wasm 规范：导入项在前，本模块定义项在后。
# 本结构只承载描述与验证证据，不持有可执行代码体；代码体由执行边界之外的平台解释。
structure WasmModule {
    types: [WasmFuncType]
    imports: [WasmImport]
    functions: [u32]
    tables: [WasmTableType]
    memories: [WasmMemoryType]
    globals: [WasmGlobalType]
    exports: [WasmExport]
    start: Option<u32>
}

# 模块验证失败类别。携带定位信息，不用布尔值代替具体失败阶段。
unite WasmModuleError {
    TypeIndexOutOfRange { index: u32 }
    DuplicateImport { module: utf8, name: utf8 }
    DuplicateExport { name: utf8 }
    StartIndexOutOfRange { index: u32 }
    StartSignatureMismatch { index: u32 }
    LimitsInvalid { index: u32 }
    ExportIndexOutOfRange { name: utf8, index: u32 }
}

micro descriptor_is_func(descriptor: WasmImportType) -> bool {
    match descriptor {
        case ImportFunc { sig }: true
        else: false
    }
}

micro descriptor_is_table(descriptor: WasmImportType) -> bool {
    match descriptor {
        case ImportTable { table }: true
        else: false
    }
}

micro descriptor_is_memory(descriptor: WasmImportType) -> bool {
    match descriptor {
        case ImportMemory { memory }: true
        else: false
    }
}

micro descriptor_is_global(descriptor: WasmImportType) -> bool {
    match descriptor {
        case ImportGlobal { global }: true
        else: false
    }
}

# 导入描述携带的 limits；函数/全局描述没有 limits，返回 None。
micro descriptor_limits(descriptor: WasmImportType) -> Option<WasmLimits> {
    match descriptor {
        case ImportTable { table }: Some(table.limits)
        case ImportMemory { memory }: Some(memory.limits)
        case ImportFunc { sig }: None
        case ImportGlobal { global }: None
    }
}

micro imported_function_count(module: WasmModule) -> usize {
    let mut count: usize = 0
    let mut index: usize = 0
    while index < module.imports.length() {
        if descriptor_is_func(module.imports⁅index⁆.descriptor) { count = count + 1 }
        index = index + 1
    }
    return count
}

micro imported_table_count(module: WasmModule) -> usize {
    let mut count: usize = 0
    let mut index: usize = 0
    while index < module.imports.length() {
        if descriptor_is_table(module.imports⁅index⁆.descriptor) { count = count + 1 }
        index = index + 1
    }
    return count
}

micro imported_memory_count(module: WasmModule) -> usize {
    let mut count: usize = 0
    let mut index: usize = 0
    while index < module.imports.length() {
        if descriptor_is_memory(module.imports⁅index⁆.descriptor) { count = count + 1 }
        index = index + 1
    }
    return count
}

micro imported_global_count(module: WasmModule) -> usize {
    let mut count: usize = 0
    let mut index: usize = 0
    while index < module.imports.length() {
        if descriptor_is_global(module.imports⁅index⁆.descriptor) { count = count + 1 }
        index = index + 1
    }
    return count
}

micro imported_function_sig_of(descriptor: WasmImportType) -> Option<WasmFuncType> {
    match descriptor {
        case ImportFunc { sig }: Some(sig)
        else: None
    }
}

# 取函数索引空间中某槽位的导入函数签名；槽位不是函数导入或越界时返回 None。
micro imported_function_sig(module: WasmModule, slot: u32) -> Option<WasmFuncType> {
    let mut func_slot: u32 = 0
    let mut index: usize = 0
    while index < module.imports.length() {
        match imported_function_sig_of(module.imports⁅index⁆.descriptor) {
            case Some(sig):
                if func_slot == slot { return Some(sig) }
                func_slot = func_slot + 1
            case None: continue
        }
        index = index + 1
    }
    return None
}

# start 函数签名必须为空参数、空结果。按函数索引空间定位导入或定义函数后核对。
micro start_signature_empty(module: WasmModule, index: u32) -> bool {
    let imported: usize = imported_function_count(module)
    if (index as usize) < imported {
        match imported_function_sig(module, index) {
            case Some(sig):
                return sig.parameters.length() == 0 && sig.results.length() == 0
            case None: return false
        }
    }
    let defined: usize = (index as usize) - imported
    if defined >= module.functions.length() { return false }
    let type_index: u32 = module.functions⁅defined⁆
    if (type_index as usize) >= module.types.length() { return false }
    let sig: WasmFuncType = module.types⁅type_index as usize⁆
    return sig.parameters.length() == 0 && sig.results.length() == 0
}

micro validate_module(module: WasmModule) -> Result<WasmModule, WasmModuleError> {
    # 定义函数的类型索引必须落在类型节范围内。
    let mut func_index: usize = 0
    while func_index < module.functions.length() {
        let type_index: u32 = module.functions⁅func_index⁆
        if (type_index as usize) >= module.types.length() {
            return Fail(TypeIndexOutOfRange { index: type_index })
        }
        func_index = func_index + 1
    }

    # 导入项的 limits 自身必须合法（min <= max）。
    let mut import_index: usize = 0
    while import_index < module.imports.length() {
        let limits: Option<WasmLimits> = descriptor_limits(module.imports⁅import_index⁆.descriptor)
        if limits.is_some() && !wasm_limits_valid(limits.unwrap()) {
            return Fail(LimitsInvalid { index: import_index as u32 })
        }
        import_index = import_index + 1
    }

    # 定义表与内存的 limits 自身必须合法。
    let mut table_index: usize = 0
    while table_index < module.tables.length() {
        if !wasm_limits_valid(module.tables⁅table_index⁆.limits) {
            return Fail(LimitsInvalid { index: table_index as u32 })
        }
        table_index = table_index + 1
    }
    let mut memory_index: usize = 0
    while memory_index < module.memories.length() {
        if !wasm_limits_valid(module.memories⁅memory_index⁆.limits) {
            return Fail(LimitsInvalid { index: memory_index as u32 })
        }
        memory_index = memory_index + 1
    }

    # 导入名在同一模块命名空间内唯一。
    let mut left: usize = 0
    while left < module.imports.length() {
        let request: WasmImport = module.imports⁅left⁆
        let mut right: usize = left + 1
        while right < module.imports.length() {
            let other: WasmImport = module.imports⁅right⁆
            if request.module == other.module && request.name == other.name {
                return Fail(DuplicateImport { module: request.module, name: request.name })
            }
            right = right + 1
        }
        left = left + 1
    }

    # 导出名唯一。
    let mut export_left: usize = 0
    while export_left < module.exports.length() {
        let name: utf8 = module.exports⁅export_left⁆.name
        let mut export_right: usize = export_left + 1
        while export_right < module.exports.length() {
            if name == module.exports⁅export_right⁆.name {
                return Fail(DuplicateExport { name: name })
            }
            export_right = export_right + 1
        }
        export_left = export_left + 1
    }

    # start 索引落在函数索引空间内，且签名为空参数、空结果。
    if module.start.is_some() {
        let index: u32 = module.start.unwrap()
        let total_functions: usize = imported_function_count(module) + module.functions.length()
        if (index as usize) >= total_functions {
            return Fail(StartIndexOutOfRange { index: index })
        }
        if !start_signature_empty(module, index) {
            return Fail(StartSignatureMismatch { index: index })
        }
    }

    # 导出索引必须落在对应类别的索引空间内。
    let total_functions: usize = imported_function_count(module) + module.functions.length()
    let total_tables: usize = imported_table_count(module) + module.tables.length()
    let total_memories: usize = imported_memory_count(module) + module.memories.length()
    let total_globals: usize = imported_global_count(module) + module.globals.length()
    let mut export_index: usize = 0
    while export_index < module.exports.length() {
        let export_entry: WasmExport = module.exports⁅export_index⁆
        let in_range: bool = match export_entry.kind {
            case Function: (export_entry.index as usize) < total_functions
            case Table: (export_entry.index as usize) < total_tables
            case Memory: (export_entry.index as usize) < total_memories
            case Global: (export_entry.index as usize) < total_globals
        }
        if !in_range {
            return Fail(ExportIndexOutOfRange { name: export_entry.name, index: export_entry.index })
        }
        export_index = export_index + 1
    }

    return Fine(module)
}
