namespace nyar.language.valkyrie;

using nyar.language.valkyrie;
using nyar.language.valkyrie.hir;
using nyar.language.valkyrie.mir;
using nyar.language.valkyrie.type_table;

using std.collection.{ArrayList};
using std.types.{Option, Some, None};

micro valkyrie_collect_mir_value_types(function: MirFunction) -> [TypeId] {
    let mut types: ArrayList<TypeId> = ArrayList::new(function.value_count as usize)
    let mut fill_index: usize = 0
    while fill_index < function.value_count as usize {
        types.push(function.return_type)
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

# Mark each function as it enters the queue. Call edges use the declaration
# index shared with emission; neither graph walk depends on display names.
private micro valkyrie_enqueue_declaration(
    by_declaration: ArrayList<i32>,
    declaration: DeclarationId,
    mut reachable: ArrayList<bool>,
    mut pending: ArrayList<usize>
) -> unit {
    if declaration.index >= by_declaration.length() {
        return
    }
    let slot: i32 = by_declaration⁅declaration.index⁆
    if slot < 0 || reachable⁅slot as usize⁆ {
        return
    }
    reachable⁅slot as usize⁆ = true
    pending.push(slot as usize)
}

micro valkyrie_module_reachable(module: MirModule, by_declaration: ArrayList<i32>) -> [bool] {
    let count: usize = module.functions.length()
    let mut reachable: ArrayList<bool> = ArrayList::new(count)
    let mut pending: ArrayList<usize> = ArrayList::new(count)
    let mut index: usize = 0
    while index < count {
        let exported: bool = module.functions⁅index⁆.is_exported
        reachable.push(exported)
        if exported {
            pending.push(index)
        }
        index = index + 1
    }
    let mut cursor: usize = 0
    while cursor < pending.length() {
        let function: MirFunction = module.functions⁅pending⁅cursor⁆⁆
        let mut block_index: usize = 0
        while block_index < function.blocks.length() {
            let block: MirBlock = function.blocks⁅block_index⁆
            let mut instruction_index: usize = 0
            while instruction_index < block.instructions.length() {
                match block.instructions⁅instruction_index⁆.kind {
                    case InvokeDirect { declaration, arguments }:
                        valkyrie_enqueue_declaration(by_declaration, declaration, reachable, pending)
                    case Closure { declaration, captures }:
                        valkyrie_enqueue_declaration(by_declaration, declaration, reachable, pending)
                    else: ()
                }
                instruction_index = instruction_index + 1
            }
            block_index = block_index + 1
        }
        cursor = cursor + 1
    }
    return reachable.to_array()
}
