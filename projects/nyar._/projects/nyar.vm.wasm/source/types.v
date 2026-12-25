namespace nyar.vm.wasm;

using nyar.vm.wasm;

# Wasm 核心值类型闭集。类型身份由变体本身携带，不按名称拼写反查；
# 本包只消费格式库解码后的类型描述，不定义源语言类型，也不解析字节格式。
enums WasmValueType {
    I32
    I64
    F32
    F64
    FuncRef
    ExternRef
}

# 外部对象类别：导入/导出按类别归入各自的索引空间。
enums WasmExternalKind {
    Function
    Table
    Memory
    Global
}

# 函数类型：参数与结果按顺序成对比较；空参数、空结果是 start 函数的签名要求。
structure WasmFuncType {
    parameters: [WasmValueType]
    results: [WasmValueType]
}

# 全局类型：值类型与可变性都参与等价判定；可变导入不能绑定只读提供方。
structure WasmGlobalType {
    value_type: WasmValueType
    mutable: bool
}

# 表类型：元素引用类型与 limits。limits 的子类型匹配走 wasm_limits_match。
structure WasmTableType {
    element_type: WasmValueType
    limits: WasmLimits
}

# 线性内存类型：只承载 limits；地址宽度、shared 由实例化器按宿主特性另行核对。
structure WasmMemoryType {
    limits: WasmLimits
}

# 两个值类型是否同一变体。枚举不做 infix == 比较，逐变体配对。
micro wasm_value_type_equal(left: WasmValueType, right: WasmValueType) -> bool {
    match left {
        case I32:
            match right {
                case I32: return true
                else: return false
            }
        case I64:
            match right {
                case I64: return true
                else: return false
            }
        case F32:
            match right {
                case F32: return true
                else: return false
            }
        case F64:
            match right {
                case F64: return true
                else: return false
            }
        case FuncRef:
            match right {
                case FuncRef: return true
                else: return false
            }
        case ExternRef:
            match right {
                case ExternRef: return true
                else: return false
            }
    }
    return false
}

# 函数类型结构等价：参数个数、结果个数与逐个类型都相同。导入匹配按结构等价，不看签名名称。
micro wasm_func_type_equivalent(left: WasmFuncType, right: WasmFuncType) -> bool {
    if left.parameters.length() != right.parameters.length() { return false }
    if left.results.length() != right.results.length() { return false }
    let mut index: usize = 0
    while index < left.parameters.length() {
        if !wasm_value_type_equal(left.parameters⁅index⁆, right.parameters⁅index⁆) { return false }
        index = index + 1
    }
    index = 0
    while index < left.results.length() {
        if !wasm_value_type_equal(left.results⁅index⁆, right.results⁅index⁆) { return false }
        index = index + 1
    }
    return true
}

# 全局类型等价：值类型与可变性一致。
micro wasm_global_type_equal(left: WasmGlobalType, right: WasmGlobalType) -> bool {
    if left.mutable != right.mutable { return false }
    return wasm_value_type_equal(left.value_type, right.value_type)
}
