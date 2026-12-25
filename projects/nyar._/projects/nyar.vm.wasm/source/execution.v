namespace nyar.vm.wasm;

using nyar.vm.wasm;
using std.types.{Result, Fine, Fail, Option, Some, None};
using std.collection.{ArrayList};

# Wasm 操作数。引用类值以结构化句柄/槽位表示；裸偏移和地址不是 GC 根，
# 增长内存或调整表后必须重新取得视图，不能沿用调用前缓存。
unite WasmValue {
    I32 { value: i32 }
    I64 { value: i64 }
    F32 { value: f32 }
    F64 { value: f64 }
    FuncRef { function: Option<u32> }
    ExternRef { handle: u64 }
}

# guest 可见的陷阱通道。trap 不是正常返回，也不能被当作成功结果；
# 引擎自身故障（验证失败、绑定失败等）走 nyar.vm 故障通道，与本通道分离。
unite WasmTrap {
    MemoryOutOfBounds
    TableOutOfBounds
    NullTableEntry
    Unreachable
    DivideByZero
    IntegerOverflow
    IndirectCallTypeMismatch
    InvalidConversion
    StackExhausted
    ArgumentMismatch
    IdentityMismatch
}

# 操作数栈。深度上限由调用方按帧预算给出；超限记 StackExhausted，不静默压栈。
class WasmOperandStack {
    values: ArrayList<WasmValue>
    max_depth: usize
}

micro wasm_operand_stack(max_depth: usize) -> WasmOperandStack {
    return WasmOperandStack {
        values: ArrayList::new(0),
        max_depth: max_depth
    }
}

imply WasmOperandStack {
    micro push(mut self, value: WasmValue) -> Result<unit, WasmTrap> {
        if self.values.length() >= self.max_depth { return Fail(StackExhausted) }
        self.values.push(value)
        return Fine(unit)
    }

    micro pop(mut self) -> Option<WasmValue> {
        return self.values.pop()
    }

    micro length(self) -> usize {
        return self.values.length()
    }
}

# 调用帧：记录目标函数索引、参数个数与局部个数；帧本身不持有操作数栈。
structure WasmFrame {
    function_index: u32
    parameter_count: u32
    local_count: u32
}

micro wasm_value_type_of(value: WasmValue) -> WasmValueType {
    match value {
        case I32 { value }: I32
        case I64 { value }: I64
        case F32 { value }: F32
        case F64 { value }: F64
        case FuncRef { function }: FuncRef
        case ExternRef { handle }: ExternRef
    }
}

# 全局默认值：数值零初始化，引用空值。初始表达式求值由实例化阶段在边界外完成。
micro wasm_default_value(value_type: WasmValueType) -> WasmValue {
    match value_type {
        case I32: return I32 { value: 0 }
        case I64: return I64 { value: 0 }
        case F32: return F32 { value: 0 as f32 }
        case F64: return F64 { value: 0 as f64 }
        case FuncRef: return FuncRef { function: None }
        case ExternRef: return ExternRef { handle: 0 }
    }
}

# 线性内存访问范围检查：复用先比较再减法的范围判定，越界记 MemoryOutOfBounds。
micro wasm_memory_check(memory: WasmMemoryInstance, offset: u64, count: u64) -> Result<unit, WasmTrap> {
    if wasm_memory_range(memory.size, offset, count) { return Fine(unit) }
    return Fail(MemoryOutOfBounds)
}

# 表项读取：先判索引范围，再判空引用；条目内容是函数索引，不是裸地址。
micro wasm_table_entry(table: WasmTableInstance, index: u32) -> Result<Option<u32>, WasmTrap> {
    if (index as usize) >= table.size as usize { return Fail(TableOutOfBounds) }
    return Fine(table.entries⁅index as usize⁆)
}

# 间接调用签名核对：空表项记 NullTableEntry；解析不出签名或结构不等价记 IndirectCallTypeMismatch。
micro wasm_indirect_call_check(entry: Option<u32>, expected: WasmFuncType, actual: Option<WasmFuncType>) -> Result<u32, WasmTrap> {
    match entry {
        case None: return Fail(NullTableEntry)
        case Some(function):
            match actual {
                case None: return Fail(IndirectCallTypeMismatch)
                case Some(actual_sig):
                    if !wasm_func_type_equivalent(expected, actual_sig) {
                        return Fail(IndirectCallTypeMismatch)
                    }
                    return Fine(function)
            }
    }
}

# 导出函数句柄：绑定实例身份与目标函数索引；调用前必须核对实例身份与参数类型。
structure WasmExportedFunction {
    instance: WasmInstanceId
    func_index: u32
    sig: WasmFuncType
}

# 导出调用边界检查：实例身份不符、参数个数不符或参数类型不符均为 trap，不进入函数体。
# 实际执行由平台在边界外完成；本函数只授予调用资格并产出帧描述。
micro wasm_invoke_check(instance: WasmInstance, exported: WasmExportedFunction, args: [WasmValue]) -> Result<WasmFrame, WasmTrap> {
    if instance.id.value != exported.instance.value { return Fail(IdentityMismatch) }
    if args.length() != exported.sig.parameters.length() { return Fail(ArgumentMismatch) }
    let mut index: usize = 0
    while index < args.length() {
        let argument: WasmValue = args⁅index⁆
        if !wasm_value_type_equal(wasm_value_type_of(argument), exported.sig.parameters⁅index⁆) {
            return Fail(ArgumentMismatch)
        }
        index = index + 1
    }
    return Fine(WasmFrame {
        function_index: exported.func_index,
        parameter_count: args.length() as u32,
        local_count: 0
    })
}
