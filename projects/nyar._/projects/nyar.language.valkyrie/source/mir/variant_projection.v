namespace nyar.language.valkyrie.mir;

using nyar.language.valkyrie.mir;
using nyar.language.valkyrie.type_table.{VariantFieldId};
using std.collection.{ArrayList, HashMap};
using std.types.{Option, Some, None};

private micro mir_variant_successors(terminator: MirTerminator) -> [MirBlockId] {
    match terminator {
        case CondBranch { condition, then_target, else_target }: return [then_target, else_target]
        case LiteralBranch { value, literal, then_target, else_target }: return [then_target, else_target]
        case Jump { target }: return [target]
        else: return []
    }
}

# Different blocks: a route from entry to the test that avoids the
# definition proves non-dominance. Mark visited before following loop edges.
private micro mir_variant_definition_dominates(function: MirFunction, positions: HashMap<u32, usize>,
    definition: MirBlockId, test: MirBlockId
) -> bool {
    let mut seen: HashMap<u32, bool> = HashMap::new(0)
    let mut work: ArrayList<MirBlockId> = ArrayList::new(0)
    work.push(function.entry_block.unwrap())
    let mut i: usize = 0
    while i < work.length() {
        let id: MirBlockId = work⁅i⁆
        i = i + 1
        if id.index == definition.index || seen.insert(id.index, true).is_some() { continue }
        if id.index == test.index { return false }
        let position: usize = match positions.get(id.index) {
            case Some(value): value
            case None: return false
        }
        let successors: [MirBlockId] = mir_variant_successors(function.blocks⁅position⁆.terminator)
        let mut j: usize = 0
        while j < successors.length() {
            work.push(successors⁅j⁆)
            j = j + 1
        }
    }
    return true
}

private micro mir_variant_edge_proves(function: MirFunction, positions: HashMap<u32, usize>,
    definitions: HashMap<u32, MirBlockId>, from: MirBlock, to: MirBlockId, receiver: u32, field: VariantFieldId
) -> bool {
    let test: u32 = match from.terminator {
        case CondBranch { condition, then_target, else_target }:
            if then_target.index != to.index { return false }
            condition
        else: return false
    }
    let mut receiver_seen: bool = false
    let mut i: usize = 0
    while i < from.instructions.length() {
        let instruction: MirInstruction = from.instructions⁅i⁆
        if instruction.result == test {
            match instruction.kind {
                case VariantTest { value, variant }:
                    if value != receiver || variant.declaration.value != field.declaration.value || variant.index != field.variant { return false }
                    if receiver_seen { return true }
                    match definitions.get(receiver) {
                        case Some(definition):
                            return definition.index != from.id.index && mir_variant_definition_dominates(function, positions, definition, from.id)
                        case None: return false
                    }
                else: return false
            }
        }
        if instruction.result == receiver { receiver_seen = true }
        i = i + 1
    }
    return false
}

micro mir_verify_variant_projections(function: MirFunction) -> MirVerifyFailure {
    let mut blocks: ArrayList<usize> = ArrayList::new(0)
    let mut b: usize = 0
    while b < function.blocks.length() {
        let block: MirBlock = function.blocks⁅b⁆
        let mut i: usize = 0
        while i < block.instructions.length() {
            match block.instructions⁅i⁆.kind {
                case VariantField { value, field }: blocks.push(b); break
                else: ()
            }
            i = i + 1
        }
        b = b + 1
    }
    if blocks.length() == 0 { return mir_verify_ok() }
    let mut positions: HashMap<u32, usize> = HashMap::new(function.blocks.length())
    let mut definitions: HashMap<u32, MirBlockId> = HashMap::new(function.value_count as usize)
    # Some(id) is a unique incoming edge, None is more than one.
    let mut incoming: HashMap<u32, Option<MirBlockId>> = HashMap::new(function.blocks.length())
    b = 0
    while b < function.blocks.length() {
        let block: MirBlock = function.blocks⁅b⁆
        if positions.insert(block.id.index, b).is_some() {
            return mir_verify_function_failure("valkyrie.mir.duplicate_block", function.symbol)
        }
        let successors: [MirBlockId] = mir_variant_successors(block.terminator)
        let mut i: usize = 0
        while i < successors.length() {
            let id: u32 = successors⁅i⁆.index
            if incoming.insert(id, Some(block.id)).is_some() { incoming.insert(id, None) }
            i = i + 1
        }
        i = 0
        while i < block.instructions.length() {
            definitions.insert(block.instructions⁅i⁆.result, block.id)
            i = i + 1
        }
        b = b + 1
    }
    let error: utf8 = "valkyrie.mir.unproven_variant_projection"
    b = 0
    while b < blocks.length() {
        let block: MirBlock = function.blocks⁅blocks⁅b⁆⁆
        if block.id.index == function.entry_block.unwrap().index { return mir_verify_function_failure(error, function.symbol) }
        let edge: Option<MirBlockId> = match incoming.get(block.id.index) {
            case Some(value): value
            case None: return mir_verify_function_failure(error, function.symbol)
        }
        if edge.is_none() { return mir_verify_function_failure(error, function.symbol) }
        let from: MirBlock = function.blocks⁅positions.get(edge.unwrap().index).unwrap()⁆
        let mut i: usize = 0
        while i < block.instructions.length() {
            let instruction: MirInstruction = block.instructions⁅i⁆
            match instruction.kind {
                case VariantField { value, field }:
                    if !mir_variant_edge_proves(function, positions, definitions, from, block.id, value, field) {
                        let mut failure: MirVerifyFailure = mir_verify_function_failure(error, function.symbol)
                        failure.span = instruction.span
                        return failure
                    }
                else: ()
            }
            i = i + 1
        }
        b = b + 1
    }
    return mir_verify_ok()
}
