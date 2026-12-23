namespace nyar.language.valkyrie;

using nyar.language.valkyrie;
using nyar.language.valkyrie.hir;
using nyar.language.valkyrie.mir;

using std.collection.{ArrayList};

# 语言 MIR 分析：局部名、局部类型与 SSA 值类型的语言侧事实。
# 目标 lowering 只消费这些结果，不再自行遍历 MIR 推导语言语义。

micro valkyrie_mir_push_unique_text(items: [utf8], value: utf8) -> [utf8] {
    let mut list: ArrayList<utf8> = ArrayList::new(items.length() + 1)
    let mut index: usize = 0
    while index < items.length() {
        list.push(items⁅index⁆)
        index = index + 1
    }
    list.push(value)
    return list.to_array()
}

micro valkyrie_mir_local_index(locals: [utf8], name: utf8) -> i32 {
    let mut index: usize = 0
    while index < locals.length() {
        if locals⁅index⁆ == name {
            return index as i32
        }
        index = index + 1
    }
    return -1
}

micro valkyrie_collect_mir_locals(function: MirFunction) -> [utf8] {
    let mut locals: [utf8] = []
    let mut param_index: usize = 0
    while param_index < function.params.length() {
        let name: utf8 = function.params⁅param_index⁆.name
        if valkyrie_mir_local_index(locals, name) < 0 {
            locals = valkyrie_mir_push_unique_text(locals, name)
        }
        param_index = param_index + 1
    }
    let mut block_index: usize = 0
    while block_index < function.blocks.length() {
        let block: MirBlock = function.blocks⁅block_index⁆
        let mut instruction_index: usize = 0
        while instruction_index < block.instructions.length() {
            match block.instructions⁅instruction_index⁆.kind {
                case LoadLocal { name, ty }:
                    if valkyrie_mir_local_index(locals, name) < 0 {
                        locals = valkyrie_mir_push_unique_text(locals, name)
                    }
                case StoreLocal { name, value, ty }:
                    if valkyrie_mir_local_index(locals, name) < 0 {
                        locals = valkyrie_mir_push_unique_text(locals, name)
                    }
                else:
                    ()
            }
            instruction_index = instruction_index + 1
        }
        block_index = block_index + 1
    }
    return locals
}

micro valkyrie_collect_mir_local_types(function: MirFunction, locals: [utf8]) -> [utf8] {
    let mut types: ArrayList<utf8> = ArrayList::new(locals.length())
    let mut fill: usize = 0
    while fill < locals.length() {
        types.push("")
        fill = fill + 1
    }
    let mut array: [utf8] = types.to_array()
    let mut param_index: usize = 0
    while param_index < function.params.length() {
        let name: utf8 = function.params⁅param_index⁆.name
        let index: i32 = valkyrie_mir_local_index(locals, name)
        if index >= 0 && array⁅index as usize⁆.length() == 0 {
            array⁅index as usize⁆ = function.params⁅param_index⁆.ty
        }
        param_index = param_index + 1
    }
    let mut block_index: usize = 0
    while block_index < function.blocks.length() {
        let block: MirBlock = function.blocks⁅block_index⁆
        let mut instruction_index: usize = 0
        while instruction_index < block.instructions.length() {
            match block.instructions⁅instruction_index⁆.kind {
                case LoadLocal { name, ty }:
                    let index: i32 = valkyrie_mir_local_index(locals, name)
                    if index >= 0 && array⁅index as usize⁆.length() == 0 {
                        array⁅index as usize⁆ = ty
                    }
                case StoreLocal { name, value, ty }:
                    let index: i32 = valkyrie_mir_local_index(locals, name)
                    if index >= 0 && array⁅index as usize⁆.length() == 0 {
                        array⁅index as usize⁆ = ty
                    }
                else:
                    ()
            }
            instruction_index = instruction_index + 1
        }
        block_index = block_index + 1
    }
    return array
}

micro valkyrie_collect_mir_value_types(function: MirFunction) -> [utf8] {
    let mut types: ArrayList<utf8> = ArrayList::new(function.value_count as usize)
    let mut fill_index: usize = 0
    while fill_index < function.value_count as usize {
        types.push("i64")
        fill_index = fill_index + 1
    }
    let mut block_index: usize = 0
    while block_index < function.blocks.length() {
        let block: MirBlock = function.blocks⁅block_index⁆
        let mut instruction_index: usize = 0
        while instruction_index < block.instructions.length() {
            let instruction: MirInstruction = block.instructions⁅instruction_index⁆
            if instruction.result < function.value_count {
                types⁅instruction.result as usize⁆ = instruction.ty
            }
            instruction_index = instruction_index + 1
        }
        block_index = block_index + 1
    }
    return types.to_array()
}

micro valkyrie_function_index_by_declaration(functions: [MirFunction], declaration: i32) -> i32 {
    if declaration < 0 {
        return -1
    }
    let mut index: usize = 0
    while index < functions.length() {
        if functions⁅index⁆.declaration == declaration {
            return index as i32
        }
        index = index + 1
    }
    return -1
}

micro valkyrie_module_has_exports(module: MirModule) -> bool {
    let mut index: usize = 0
    while index < module.functions.length() {
        if module.functions⁅index⁆.is_exported {
            return true
        }
        index = index + 1
    }
    return false
}

micro valkyrie_reachable_has(reachable: [i32], function_index: i32) -> bool {
    let mut index: usize = 0
    while index < reachable.length() {
        if reachable⁅index⁆ == function_index {
            return true
        }
        index = index + 1
    }
    return false
}

micro valkyrie_reachable_push(reachable: [i32], function_index: i32) -> [i32] {
    let mut next: ArrayList<i32> = ArrayList::new(reachable.length() + 1)
    let mut index: usize = 0
    while index < reachable.length() {
        next.push(reachable⁅index⁆)
        index = index + 1
    }
    next.push(function_index)
    return next.to_array()
}

# 从所有导出函数出发收集可达函数下标集合（module.functions 下标），
# 去重与裁剪按下标比较，不再保存或按符号文本查找。
micro valkyrie_module_reachable(module: MirModule) -> [i32] {
    let mut reachable: [i32] = []
    let mut index: usize = 0
    while index < module.functions.length() {
        let function: MirFunction = module.functions⁅index⁆
        if function.is_exported && !valkyrie_reachable_has(reachable, index as i32) {
            reachable = valkyrie_reachable_push(reachable, index as i32)
        }
        index = index + 1
    }
    let mut cursor: usize = 0
    while cursor < reachable.length() {
        let function_index: i32 = reachable⁅cursor⁆
        if function_index >= 0 && (function_index as usize) < module.functions.length() {
            let function: MirFunction = module.functions⁅function_index as usize⁆
            let mut block_index: usize = 0
            while block_index < function.blocks.length() {
                let block: MirBlock = function.blocks⁅block_index⁆
                let mut instruction_index: usize = 0
                while instruction_index < block.instructions.length() {
                    match block.instructions⁅instruction_index⁆.kind {
                        case Call { declaration, arguments, provider }:
                            # 机器算子由结构化操作编码，不是同名函数引用；可达图不按文本引入函数。
                            match provider {
                                case NoProvider:
                                    let callee_index: i32 = valkyrie_function_index_by_declaration(module.functions, declaration)
                                    if callee_index >= 0 && !valkyrie_reachable_has(reachable, callee_index) {
                                        reachable = valkyrie_reachable_push(reachable, callee_index)
                                    }
                                else:
                                    ()
                            }
                        case Closure { declaration }:
                            let closure_index: i32 = valkyrie_function_index_by_declaration(module.functions, declaration)
                            if closure_index >= 0 && !valkyrie_reachable_has(reachable, closure_index) {
                                reachable = valkyrie_reachable_push(reachable, closure_index)
                            }
                        else:
                            ()
                    }
                    instruction_index = instruction_index + 1
                }
                block_index = block_index + 1
            }
        }
        cursor = cursor + 1
    }
    return reachable
}

