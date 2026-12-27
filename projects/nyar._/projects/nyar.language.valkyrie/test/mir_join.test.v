namespace nyar.language.valkyrie.test;

using nyar.language.valkyrie.test.{operator_fixture};
using nyar.language.valkyrie.{ValkyrieCompileResult};
using nyar.language.valkyrie.mir;

# No result may be loaded from an unwritten temporary on a path which has
# already returned. Each continuing branch contributes one stored value.
micro check_join_shape(function: MirFunction, returns: usize, writes: usize, reads: usize) -> bool {
    let mut block_index: usize = 0
    let mut exits: usize = 0
    let mut stores: usize = 0
    let mut loads: usize = 0
    let mut values: usize = 0
    while block_index < function.blocks.length() {
        let block: MirBlock = function.blocks⁅block_index⁆
        match block.terminator {
            case Return { value }: exits = exits + 1
            else: ()
        }
        let mut i: usize = 0
        while i < block.instructions.length() {
            match block.instructions⁅i⁆.kind {
                case StoreLocal { local, value, ty }: stores = stores + 1
                case LoadLocal { local, ty }: if local.index >= function.params.length() { loads = loads + 1 }
                else: ()
            }
            i = i + 1
        }
        values = values + block.instructions.length()
        block_index = block_index + 1
    }
    return values == function.value_count as usize && exits == returns && stores == writes && loads == reads
}

micro mir_join_probe() -> i64 {
    let checked: ValkyrieCompileResult = operator_fixture(r"""namespace sample;
micro terminal(a: i64) -> i64 { match a { case 1: return 2 else: return 3 } }
micro nested(a: i64) -> i64 { match a { case 1: return 2 else: match a { case 4: return 5 else: return 6 } } }
micro branch(flag: bool) -> i64 { if flag { return 2 } else { return 3 } }
micro left(a: i64) -> i64 { match a { case 1: return 2 else: 3 } }
micro right(a: i64) -> i64 { match a { case 1: 2 else: return 3 } }
micro both(a: i64) -> i64 { match a { case 1: 2 else: 3 } }
""")
    if !checked.success { return -1 }
    let functions: [MirFunction] = checked.mir_modules⁅0⁆.functions
    let mut seen: usize = 0
    let mut i: usize = 0
    while i < functions.length() {
        let item: MirFunction = functions⁅i⁆
        if item.name == "terminal" || item.name == "branch" {
            if !check_join_shape(item, 2, 0, 0) { return -2 }
            seen = seen + 1
        }
        else if item.name == "nested" {
            if !check_join_shape(item, 3, 0, 0) { return -3 }
            seen = seen + 1
        }
        else if item.name == "left" || item.name == "right" {
            if !check_join_shape(item, 2, 1, 1) { return -4 }
            seen = seen + 1
        }
        else if item.name == "both" {
            if !check_join_shape(item, 1, 2, 1) { return -5 }
            seen = seen + 1
        }
        i = i + 1
    }
    if seen != 6 { return -6 }
    return 42
}

[test]
micro `only fallthrough arms contribute a value to a branch join`() {
    if mir_join_probe() != 42 { panic("invalid branch join") }
}
