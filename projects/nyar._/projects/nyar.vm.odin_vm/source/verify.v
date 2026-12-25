namespace nyar.vm.odin_vm;

using nyar.vm.odin_vm;
using std.types.{Result, Fine, Fail, Option, Some, None};

# 函数描述由格式库解码后交给验证器；本包不解析 .odin 字节，也不推断 opcode 语义。
# arity 为声明参数个数，locals 为局部槽位总数（含参数），root_slots 为作为活跃根发布的局部槽位下标。
# raise_edge 是异常边目标函数下标；None 表示该函数没有向外抛出的受控边。
structure OdinFunctionDescriptor {
    index: u32
    arity: u32
    locals: u32
    root_slots: [u32]
    entry: bool
    raise_edge: Option<u32>
}

structure OdinModuleDescription {
    functions: [OdinFunctionDescriptor]
    entries: [OdinFunctionIndex]
    imports: [OdinImport]
    globals: u32
}

# 验证产物：只有携带本结构的模块能进入绑定与映像准备阶段；后续阶段不能收到未验证描述。
structure OdinVerifiedModule {
    description: OdinModuleDescription
}

enums OdinVerifyError {
    DuplicateFunctionIndex
    FunctionIndexOutOfRange
    ArityExceedsLocals
    RootSlotOutOfRange
    EntryNotMarked
    DuplicateEntry
    RaiseEdgeUnresolved
}

# 按局部函数号取描述；越界返回 None，调用方不能把表外下标当成第 0 个函数。
micro odin_function_at(description: OdinModuleDescription, index: u32) -> Option<OdinFunctionDescriptor> {
    if index >= description.functions.length() as u32 { return None }
    return Some(description.functions⁅index as usize⁆)
}

micro odin_function_unique(description: OdinModuleDescription, index: u32, before: usize) -> bool {
    let mut cursor: usize = 0
    while cursor < before {
        if description.functions⁅cursor⁆.index == index { return false }
        cursor = cursor + 1
    }
    return true
}

# 验证函数表：下标唯一且在表内、参数不超过局部槽位、根描述落在局部槽位内、
# 异常边可解析、入口标志与入口表一致。任一检查失败即拒绝，不产生验证产物。
micro odin_verify(description: OdinModuleDescription) -> Result<OdinVerifiedModule, OdinVerifyError> {
    let mut func_cursor: usize = 0
    while func_cursor < description.functions.length() {
        let func: OdinFunctionDescriptor = description.functions⁅func_cursor⁆
        if func.index >= description.functions.length() as u32 {
            return Fail(FunctionIndexOutOfRange)
        }
        if !odin_function_unique(description, func.index, func_cursor) {
            return Fail(DuplicateFunctionIndex)
        }
        if func.arity > func.locals {
            return Fail(ArityExceedsLocals)
        }
        let mut root_cursor: usize = 0
        while root_cursor < func.root_slots.length() {
            let root: u32 = func.root_slots⁅root_cursor⁆
            if root >= func.locals { return Fail(RootSlotOutOfRange) }
            root_cursor = root_cursor + 1
        }
        match func.raise_edge {
            case Some(target):
                if target >= description.functions.length() as u32 { return Fail(RaiseEdgeUnresolved) }
            case None: ()
        }
        func_cursor = func_cursor + 1
    }

    let mut entry_cursor: usize = 0
    while entry_cursor < description.entries.length() {
        let entry: OdinFunctionIndex = description.entries⁅entry_cursor⁆
        let target: OdinFunctionDescriptor = match odin_function_at(description, entry.value) {
            case Some(found): found
            case None: return Fail(FunctionIndexOutOfRange)
        }
        if !target.entry { return Fail(EntryNotMarked) }
        let mut prior: usize = 0
        while prior < entry_cursor {
            if description.entries⁅prior⁆.value == entry.value { return Fail(DuplicateEntry) }
            prior = prior + 1
        }
        entry_cursor = entry_cursor + 1
    }

    return Fine(OdinVerifiedModule { description: description })
}
