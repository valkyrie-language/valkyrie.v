namespace nyar.language.valkyrie.mir;

using nyar.language.valkyrie.mir;
using nyar.language.valkyrie.type_table.{TypeId};
using std.collection.{ArrayList, HashMap};
using std.types.{Some, None};

private structure MirDefinitionSite {
    block_position: usize
    instruction: usize
}

private structure MirAvailability {
    entry: usize
    incoming: [ArrayList<usize>]
    reachable: HashMap<usize, bool>
    definitions: HashMap<u32, MirDefinitionSite>
    writes: [HashMap<usize, bool>]
    slot_types: HashMap<usize, TypeId>
}

micro mir_successor_blocks(terminator: MirTerminator) -> [MirBlockId] {
    match terminator {
        case CondBranch { condition, then_target, else_target }: return [then_target, else_target]
        case LiteralBranch { value, literal, then_target, else_target }: return [then_target, else_target]
        case Jump { target }: return [target]
        else: return []
    }
}

# Walk backward from the use, stopping at blocks that supply the fact.
# A path reaching entry without a supplier proves unavailability.
private micro mir_entry_without(state: MirAvailability, start: usize, providers: HashMap<usize, bool>) -> bool {
    let mut work: ArrayList<usize> = ArrayList::new(1)
    let mut seen: HashMap<usize, bool> = HashMap::new(0)
    seen.insert(start, true)
    work.push(start)
    let mut i: usize = 0
    while i < work.length() {
        let b: usize = work⁅i⁆
        if !providers.contains_key(b) {
            if b == state.entry { return true }
            let edges: ArrayList<usize> = state.incoming⁅b⁆
            let mut j: usize = 0
            while j < edges.length() {
                let source: usize = edges⁅j⁆
                if state.reachable.contains_key(source) && !seen.insert(source, true).is_some() { work.push(source) }
                j = j + 1
            }
        }
        i = i + 1
    }
    return false
}

private micro mir_available_value(state: MirAvailability, block: usize, index: usize, value: u32) -> bool {
    let definition: MirDefinitionSite = match state.definitions.get(value) {
        case Some(found): found
        case None: return false
    }
    let origin: usize = definition.block_position
    if origin == block { return definition.instruction < index }
    if !state.reachable.contains_key(origin) { return false }
    if origin == state.entry { return true }
    let mut providers: HashMap<usize, bool> = HashMap::new(1)
    providers.insert(origin, true)
    return !mir_entry_without(state, block, providers)
}

private micro mir_available_values(state: MirAvailability, block: usize, index: usize, values: [u32]) -> bool {
    let mut i: usize = 0
    while i < values.length() {
        if !mir_available_value(state, block, index, values⁅i⁆) { return false }
        i = i + 1
    }
    return true
}

private micro mir_instruction_values_available(state: MirAvailability, block: usize, index: usize, kind: MirInstructionKind) -> bool {
    match kind {
        case InvokeDirect { declaration, arguments }: return mir_available_values(state, block, index, arguments)
        case MessageReference { key, arguments }: return mir_available_values(state, block, index, arguments)
        case InvokeValue { callee, arguments }: return mir_available_value(state, block, index, callee) && mir_available_values(state, block, index, arguments)
        case FieldGet { object, field }: return mir_available_value(state, block, index, object)
        case TupleField { object, index: field }: return mir_available_value(state, block, index, object)
        case FieldReplace { object, field, value }: return mir_available_value(state, block, index, object) && mir_available_value(state, block, index, value)
        case FieldSet { object, field, value }: return mir_available_value(state, block, index, object) && mir_available_value(state, block, index, value)
        case PointerLoad { pointer }: return mir_available_value(state, block, index, pointer)
        case PointerStore { pointer, value }: return mir_available_value(state, block, index, pointer) && mir_available_value(state, block, index, value)
        case StructNew { declaration, field_ids, field_values }: return mir_available_values(state, block, index, field_values)
        case ArrayLiteral { elements }: return mir_available_values(state, block, index, elements)
        case TupleLiteral { elements }: return mir_available_values(state, block, index, elements)
        case StoreCapture { field, value }: return mir_available_value(state, block, index, value)
        case VariantConstruct { variant, field_ids, field_values }: return mir_available_values(state, block, index, field_values)
        case VariantTest { value, variant }: return mir_available_value(state, block, index, value)
        case VariantField { value, field }: return mir_available_value(state, block, index, value)
        case Cast { value, ty }: return mir_available_value(state, block, index, value)
        case StoreLocal { local, value, ty }: return mir_available_value(state, block, index, value)
        case ConstInt { value }: return true
        case ConstFloat { value }: return true
        case ConstString { value }: return true
        case ConstChar { value }: return true
        case ConstBool { value }: return true
        case ConstUnit: return true
        case ConstNull: return true
        case ConstNullDataPointer: return true
        case Closure { declaration, captures }: return true
        case LoadCapture { field }: return true
        case EnumVariant { variant }: return true
        case LoadFlag { member }: return true
        case LoadLocal { local, ty }: return true
        case Nop: return true
        else: return false
    }
}

private micro mir_terminator_value_available(state: MirAvailability, block: usize, index: usize, term: MirTerminator) -> bool {
    match term {
        case Raise { value }: return mir_available_value(state, block, index, value)
        case Return { value }: return mir_available_value(state, block, index, value)
        case CondBranch { condition, then_target, else_target }: return mir_available_value(state, block, index, condition)
        case LiteralBranch { value, literal, then_target, else_target }: return mir_available_value(state, block, index, value)
        else: return true
    }
}

private micro mir_slot_initialized(state: MirAvailability, block: usize, slot: usize, local: HashMap<usize, bool>) -> bool {
    if local.contains_key(slot) { return true }
    if block == state.entry { return false }
    if state.writes⁅state.entry⁆.contains_key(slot) { return true }
    let mut providers: HashMap<usize, bool> = HashMap::new(0)
    let mut b: usize = 0
    while b < state.writes.length() {
        if state.writes⁅b⁆.contains_key(slot) { providers.insert(b, true) }
        b = b + 1
    }
    # Start at each incoming edge: a write later in this block counts only
    # after a completed loop iteration, never on the initial visit.
    let paths: ArrayList<usize> = state.incoming⁅block⁆
    let mut i: usize = 0
    while i < paths.length() {
        let from: usize = paths⁅i⁆
        if state.reachable.contains_key(from) && mir_entry_without(state, from, providers) { return false }
        i = i + 1
    }
    return true
}

micro mir_verify_availability(function: MirFunction) -> MirVerifyFailure {
    if !function.implementation.has_body() { return mir_verify_ok() }
    let mut positions: HashMap<u32, usize> = HashMap::new(function.blocks.length())
    let mut incoming: ArrayList<ArrayList<usize>> = ArrayList::new(function.blocks.length())
    let mut outgoing: ArrayList<[MirBlockId]> = ArrayList::new(function.blocks.length())
    let mut writes: ArrayList<HashMap<usize, bool>> = ArrayList::new(function.blocks.length())
    let mut types: HashMap<usize, TypeId> = HashMap::new(function.params.length())
    let mut definitions: HashMap<u32, MirDefinitionSite> = HashMap::new(function.value_count as usize)
    let mut p: usize = 0
    while p < function.params.length() {
        let param: MirParam = function.params⁅p⁆
        types.insert(param.local.index, param.ty)
        p = p + 1
    }
    p = 0
    while p < function.captures.length() {
        let capture: MirCapture = function.captures⁅p⁆
        types.insert(capture.local.index, capture.ty)
        p = p + 1
    }
    let mut b: usize = 0
    while b < function.blocks.length() {
        let body: MirBlock = function.blocks⁅b⁆
        if positions.insert(body.id.index, b).is_some() { return mir_verify_function_failure("valkyrie.mir.duplicate_block", function.symbol) }
        incoming.push(ArrayList::new(0))
        outgoing.push(mir_successor_blocks(body.terminator))
        let mut assigned: HashMap<usize, bool> = HashMap::new(0)
        if body.id.index == function.entry_block.unwrap().index {
            p = 0
            while p < function.params.length() {
                assigned.insert(function.params⁅p⁆.local.index, true)
                p = p + 1
            }
            p = 0
            while p < function.captures.length() {
                assigned.insert(function.captures⁅p⁆.local.index, true)
                p = p + 1
            }
        }
        let mut i: usize = 0
        while i < body.instructions.length() {
            let op: MirInstruction = body.instructions⁅i⁆
            definitions.insert(op.result, MirDefinitionSite {block_position: b, instruction: i})
            match op.kind {
                case StoreLocal { local, value, ty }:
                    match types.insert(local.index, ty) {
                        case Some(previous):
                            if previous.value != ty.value { return mir_instruction_failure("valkyrie.mir.local_type_mismatch", function.symbol, op) }
                        case None: ()
                    }
                    assigned.insert(local.index, true)
                else: ()
            }
            i = i + 1
        }
        writes.push(assigned)
        b = b + 1
    }
    b = 0
    while b < outgoing.length() {
        let edges: [MirBlockId] = outgoing⁅b⁆
        let mut i: usize = 0
        while i < edges.length() {
            match positions.get(edges⁅i⁆.index) {
                case Some(position): incoming⁅position⁆.push(b)
                case None: return mir_verify_function_failure("valkyrie.mir.jump_target_missing", function.symbol)
            }
            i = i + 1
        }
        b = b + 1
    }
    let entry: usize = positions.get(function.entry_block.unwrap().index).unwrap()
    let mut work: ArrayList<usize> = ArrayList::new(1)
    let mut reachable: HashMap<usize, bool> = HashMap::new(0)
    reachable.insert(entry, true)
    work.push(entry)
    b = 0
    while b < work.length() {
        let edges: [MirBlockId] = outgoing⁅work⁅b⁆⁆
        let mut i: usize = 0
        while i < edges.length() {
            let next: usize = positions.get(edges⁅i⁆.index).unwrap()
            if !reachable.insert(next, true).is_some() { work.push(next) }
            i = i + 1
        }
        b = b + 1
    }
    let state: MirAvailability = MirAvailability {entry: entry, incoming: incoming.to_array(), reachable: reachable,
        definitions: definitions, writes: writes.to_array(), slot_types: types}
    b = 0
    while b < work.length() {
        let position: usize = work⁅b⁆
        let block: MirBlock = function.blocks⁅position⁆
        let failure: MirVerifyFailure = mir_verify_available_block(function, block, position, state)
        if failure.code.length() != 0 { return failure }
        b = b + 1
    }
    return mir_verify_ok()
}

private micro mir_verify_available_block(function: MirFunction, block: MirBlock, position: usize, state: MirAvailability) -> MirVerifyFailure {
    let mut local: HashMap<usize, bool> = HashMap::new(0)
    if position == state.entry {
        let mut p: usize = 0
        while p < function.params.length() {
            local.insert(function.params⁅p⁆.local.index, true)
            p = p + 1
        }
        p = 0
        while p < function.captures.length() {
            local.insert(function.captures⁅p⁆.local.index, true)
            p = p + 1
        }
    }
    let mut i: usize = 0
    while i < block.instructions.length() {
        let op: MirInstruction = block.instructions⁅i⁆
        if !mir_instruction_values_available(state, position, i, op.kind) { return mir_instruction_failure("valkyrie.mir.value_not_available", function.symbol, op) }
        match op.kind {
            case LoadLocal { local: slot, ty }:
                if !mir_slot_initialized(state, position, slot.index, local) { return mir_instruction_failure("valkyrie.mir.local_not_initialized", function.symbol, op) }
                match state.slot_types.get(slot.index) {
                    case Some(bound):
                        if bound.value != ty.value { return mir_instruction_failure("valkyrie.mir.local_type_mismatch", function.symbol, op) }
                    case None: return mir_instruction_failure("valkyrie.mir.local_not_initialized", function.symbol, op)
                }
                local.insert(slot.index, true)
            case StoreLocal { local: slot, value, ty }: local.insert(slot.index, true)
            case Closure { declaration, captures }:
                let mut c: usize = 0
                while c < captures.length() {
                    let captured: MirCapture = captures⁅c⁆
                    if !mir_slot_initialized(state, position, captured.source.index, local) { return mir_instruction_failure("valkyrie.mir.local_not_initialized", function.symbol, op) }
                    match state.slot_types.get(captured.source.index) {
                        case Some(bound):
                            if bound.value != captured.ty.value { return mir_instruction_failure("valkyrie.mir.local_type_mismatch", function.symbol, op) }
                        case None: return mir_instruction_failure("valkyrie.mir.local_not_initialized", function.symbol, op)
                    }
                    c = c + 1
                }
            else: ()
        }
        i = i + 1
    }
    if !mir_terminator_value_available(state, position, i, block.terminator) {
        let mut failure: MirVerifyFailure = mir_verify_function_failure("valkyrie.mir.value_not_available", function.symbol)
        failure.span = block.span
        return failure
    }
    return mir_verify_ok()
}
