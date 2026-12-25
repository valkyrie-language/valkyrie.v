namespace nyar.vm.clr;

using nyar.vm.clr;
using std.types.{Result, Fine, Fail, Option, Some, None};
using std.collection.{ArrayList};

# 装载上下文与模块生命周期。身份在上下文内分配；卸载后旧句柄/旧 token 既不能复活，
# 也不能指向重新装载的新实例。
enums ClrLifecycle {
    Active
    Unloaded
}

structure ClrModuleEntry {
    id: ClrModuleId
    generation: u64
    lifecycle: ClrLifecycle
    scope: ClrModuleScope
    table: ClrMemberTable
}

enums ClrContextError {
    ContextUnloaded
    ModuleUnknown
    ModuleUnloaded
    ValidationFailed
    StaleHandle
}

# 成员表与模块描述一致性：计数相符、行号按 1 起连续、token 表种类与成员种类相符。
# 校验在条目发布前完成；失败时不写入半成品模块。
micro clr_table_valid(description: ClrModuleDescription, table: ClrMemberTable) -> bool {
    if table.method_count() != description.method_count { return false }
    if table.type_count() != description.type_count { return false }
    if table.field_count() != description.field_count { return false }
    let methods: [ClrMethodDefRow] = table.methods
    let mut method_index: usize = 0
    while method_index < methods.length() {
        let row: ClrMethodDefRow = methods⁅method_index⁆
        match row.token.table {
            case MethodDef: ()
            else: return false
        }
        if row.token.row != (method_index + 1) as u32 { return false }
        method_index = method_index + 1
    }
    let types: [ClrTypeDefRow] = table.types
    let mut type_index: usize = 0
    while type_index < types.length() {
        let row: ClrTypeDefRow = types⁅type_index⁆
        match row.token.table {
            case TypeDef: ()
            else: return false
        }
        if row.token.row != (type_index + 1) as u32 { return false }
        type_index = type_index + 1
    }
    let fields: [ClrFieldRow] = table.fields
    let mut field_index: usize = 0
    while field_index < fields.length() {
        let row: ClrFieldRow = fields⁅field_index⁆
        match row.token.table {
            case Field: ()
            else: return false
        }
        if row.token.row != (field_index + 1) as u32 { return false }
        field_index = field_index + 1
    }
    return true
}

class ClrLoadRegistry {
    context: ClrLoadContextId
    generation: u64
    lifecycle: ClrLifecycle
    modules: ArrayList<ClrModuleEntry>
    next_module: u64
}

imply ClrLoadRegistry {
    micro new(context: ClrLoadContextId) -> Self {
        return ClrLoadRegistry {
            context: context,
            generation: 1,
            lifecycle: Active,
            modules: ArrayList::new(0),
            next_module: 0
        }
    }

    # 装载并校验：校验通过才发布模块条目；失败直接拒绝，不登记半成品。
    micro load_and_validate(mut self, description: ClrModuleDescription, table: ClrMemberTable) -> Result<ClrModuleScope, ClrContextError> {
        match self.lifecycle {
            case Unloaded: return Fail(ContextUnloaded)
            case Active: ()
        }
        if !clr_table_valid(description, table) { return Fail(ValidationFailed) }
        self.next_module = self.next_module + 1
        let module_id: ClrModuleId = ClrModuleId { value: self.next_module }
        let scope: ClrModuleScope = ClrModuleScope {
            context: self.context,
            module: module_id,
            method_count: description.method_count
        }
        let entry: ClrModuleEntry = ClrModuleEntry {
            id: module_id,
            generation: self.generation,
            lifecycle: Active,
            scope: scope,
            table: table
        }
        self.modules.push(entry)
        return Fine(scope)
    }

    # 句柄有效性：上下文活跃、模块未卸载、代次一致。任一不满足都返回 None。
    micro lookup(self, module: ClrModuleId) -> Option<ClrModuleEntry> {
        match self.lifecycle {
            case Unloaded: return None
            case Active: ()
        }
        let entries: [ClrModuleEntry] = self.modules.to_array()
        let mut index: usize = 0
        while index < entries.length() {
            let entry: ClrModuleEntry = entries⁅index⁆
            if entry.id.value == module.value {
                match entry.lifecycle {
                    case Unloaded: return None
                    case Active: ()
                }
                if entry.generation != self.generation { return None }
                return Some(entry)
            }
            index = index + 1
        }
        return None
    }

    micro scope_for(self, module: ClrModuleId) -> Option<ClrModuleScope> {
        match self.lookup(module) {
            case Some(entry): return Some(entry.scope)
            case None: return None
        }
    }

    # 卸载单个模块：旧句柄随后解析即被拒绝；不触碰其他模块。
    micro unload_module(mut self, module: ClrModuleId) -> Result<unit, ClrContextError> {
        match self.lifecycle {
            case Unloaded: return Fail(ContextUnloaded)
            case Active: ()
        }
        let entries: [ClrModuleEntry] = self.modules.to_array()
        let mut index: usize = 0
        let mut found: bool = false
        while index < entries.length() {
            if entries⁅index⁆.id.value == module.value {
                let mut stale: ClrModuleEntry = entries⁅index⁆
                stale.lifecycle = Unloaded
                self.modules.set_cardinal(index, stale)
                found = true
            }
            index = index + 1
        }
        if !found { return Fail(ModuleUnknown) }
        return Fine(())
    }

    # 卸载整段上下文：代次递增，全部模块标记卸载；旧句柄在新代次下一律失效。
    micro unload_context(mut self) -> unit {
        self.lifecycle = Unloaded
        self.generation = self.generation + 1
        let entries: [ClrModuleEntry] = self.modules.to_array()
        let mut index: usize = 0
        while index < entries.length() {
            let mut stale: ClrModuleEntry = entries⁅index⁆
            stale.lifecycle = Unloaded
            self.modules.set_cardinal(index, stale)
            index = index + 1
        }
    }

    micro is_active(self) -> bool {
        match self.lifecycle {
            case Active: true
            case Unloaded: false
        }
    }
}
