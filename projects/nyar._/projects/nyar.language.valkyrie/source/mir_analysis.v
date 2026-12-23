namespace nyar.language.valkyrie;

using nyar.language.valkyrie;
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