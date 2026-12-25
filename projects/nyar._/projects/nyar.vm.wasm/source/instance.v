namespace nyar.vm.wasm;

using nyar.vm.wasm;
using nyar.vm.{VmLoadStage, VmLoadError};
using std.types.{Result, Fine, Fail, Option, None};
using std.collection.{ArrayList};

# 实例身份与代次：身份在 store 内单调分配，不复用已卸载实例的编号；
# 同一模块的两个实例也不能互换。代次区分同一身份被重新发布后的不同生命周期。
structure WasmInstanceId { value: u64 }
structure WasmInstanceGeneration { value: u64 }

# 已分配的线性内存实例。size 为当前字节数；裸偏移不是 GC 根，增长后须重新取视图。
structure WasmMemoryInstance {
    limits: WasmLimits
    size: u64
}

# 已分配的表实例。entries 为函数索引空槽；表调整后须重新取条目视图。
structure WasmTableInstance {
    element_type: WasmValueType
    limits: WasmLimits
    size: u32
    entries: ArrayList<Option<u32>>
}

# 已分配的全局实例。值类型与可变性来自模块描述；初始值由实例化阶段填入。
structure WasmGlobalInstance {
    global_type: WasmGlobalType
    value: WasmValue
}

# 实例化失败类别。start 陷阱记为 StartTrap；未完成 start 或已失败的实例禁止发布。
unite WasmInstantiationError {
    AllocationFailed { reason: utf8 }
    StartTrap { trap: WasmTrap }
    RejectUnpublishedInstance
    InstanceAlreadyPublished
}

# 实例化中途态：持有已分配资源，但尚未发布。start 失败时清理这些资源，
# 不保留半初始化状态，也不自动重试；只有 start 成功后才进入发布步骤。
class WasmProvisional {
    module: WasmModule
    memories: ArrayList<WasmMemoryInstance>
    tables: ArrayList<WasmTableInstance>
    globals: ArrayList<WasmGlobalInstance>
    bound: [WasmBoundImport]
    started: bool
    failed: bool
    published: bool
}

# 已发布实例：对外可调用。资源快照固化在实例内；后续增长/调整由实例自身状态承载。
structure WasmInstance {
    id: WasmInstanceId
    generation: WasmInstanceGeneration
    module: WasmModule
    memories: [WasmMemoryInstance]
    tables: [WasmTableInstance]
    globals: [WasmGlobalInstance]
    bound: [WasmBoundImport]
}

# 实例身份与代次的分配者。编号只增不减，保证已发布实例身份不被后续实例复用。
class WasmStore {
    next_instance: u64
    next_generation: u64
    published: ArrayList<WasmInstance>
}

micro wasm_store() -> WasmStore {
    return WasmStore {
        next_instance: 0,
        next_generation: 0,
        published: ArrayList::new(0)
    }
}

# 开始实例化：按模块定义项分配内存、表、全局。导入资源由绑定表提供，不在此重复分配。
# limits 合法性已由模块验证把关；这里只在分配时做最小尺寸与表槽位边界检查。
micro wasm_begin_instantiation(module: WasmModule, bound: [WasmBoundImport]) -> Result<WasmProvisional, WasmInstantiationError> {
    let mut memories: ArrayList<WasmMemoryInstance> = ArrayList::new(module.memories.length())
    let mut tables: ArrayList<WasmTableInstance> = ArrayList::new(module.tables.length())
    let mut globals: ArrayList<WasmGlobalInstance> = ArrayList::new(module.globals.length())

    let mut memory_index: usize = 0
    while memory_index < module.memories.length() {
        let limits: WasmLimits = module.memories⁅memory_index⁆.limits
        if !wasm_limits_valid(limits) {
            return Fail(AllocationFailed { reason: "memory limits invalid" })
        }
        memories.push(WasmMemoryInstance { limits: limits, size: limits.minimum })
        memory_index = memory_index + 1
    }

    let mut table_index: usize = 0
    while table_index < module.tables.length() {
        let limits: WasmLimits = module.tables⁅table_index⁆.limits
        if !wasm_limits_valid(limits) {
            return Fail(AllocationFailed { reason: "table limits invalid" })
        }
        if limits.minimum > 4294967295 as u64 {
            return Fail(AllocationFailed { reason: "table minimum exceeds u32 slots" })
        }
        let mut entries: ArrayList<Option<u32>> = ArrayList::new(limits.minimum as usize)
        let mut slot: u64 = 0
        while slot < limits.minimum {
            entries.push(None)
            slot = slot + 1
        }
        tables.push(WasmTableInstance {
            element_type: module.tables⁅table_index⁆.element_type,
            limits: limits,
            size: limits.minimum as u32,
            entries: entries
        })
        table_index = table_index + 1
    }

    let mut global_index: usize = 0
    while global_index < module.globals.length() {
        let global_type: WasmGlobalType = module.globals⁅global_index⁆
        globals.push(WasmGlobalInstance {
            global_type: global_type,
            value: wasm_default_value(global_type.value_type)
        })
        global_index = global_index + 1
    }

    return Fine(WasmProvisional {
        module: module,
        memories: memories,
        tables: tables,
        globals: globals,
        bound: bound,
        started: false,
        failed: false,
        published: false
    })
}

# 运行 start 函数。runner 是平台注入的执行闭包；本包不在此解释指令。
# start 抛陷阱：标记失败、清理已分配资源，返回 StartTrap，绝不发布半初始化实例。
# start 已完成或已发布的中途态不允许重复进入。
micro wasm_run_start(prov: mut WasmProvisional, runner: micro(WasmProvisional) -> Result<unit, WasmTrap>) -> Result<unit, WasmInstantiationError> {
    if prov.published { return Fail(InstanceAlreadyPublished) }
    if prov.started { return Fail(InstanceAlreadyPublished) }
    match runner(prov) {
        case Fail(trap):
            prov.failed = true
            prov.memories.clear()
            prov.tables.clear()
            prov.globals.clear()
            return Fail(StartTrap { trap: trap })
        case Fine(unit):
            prov.started = true
            return Fine(unit)
    }
}

# 发布实例：仅当 start 成功且未发布过时，分配身份与代次并固化资源快照。
# 失败或未运行 start 的中途态一律拒绝；发布后中途态不能再次发布。
micro wasm_publish(store: mut WasmStore, prov: mut WasmProvisional) -> Result<WasmInstance, WasmInstantiationError> {
    if prov.published { return Fail(InstanceAlreadyPublished) }
    if prov.failed || !prov.started { return Fail(RejectUnpublishedInstance) }

    let instance: WasmInstance = WasmInstance {
        id: WasmInstanceId { value: store.next_instance },
        generation: WasmInstanceGeneration { value: store.next_generation },
        module: prov.module,
        memories: prov.memories.to_array(),
        tables: prov.tables.to_array(),
        globals: prov.globals.to_array(),
        bound: prov.bound
    }
    store.next_instance = store.next_instance + 1
    store.next_generation = store.next_generation + 1
    store.published.push(instance)
    prov.published = true
    return Fine(instance)
}

# 实例化失败归入 nyar.vm 装载协议的 Instantiate 阶段；引擎故障不混入 guest trap 通道。
micro wasm_instantiation_fault(error: WasmInstantiationError) -> VmLoadError<WasmInstantiationError> {
    return VmLoadError { stage: Instantiate, cause: error }
}
