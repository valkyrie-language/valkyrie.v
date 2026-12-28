namespace nyar.language.valkyrie.mir;

using nyar.language.valkyrie.mir;
using nyar.language.valkyrie.type_table;
using std.collection.{ArrayList, HashMap};
using std.types.{Result, Fine, Fail, Option, Some, None};

# A frame proof is an optional placement optimization. A callee may keep
# an argument in a longer lived object, so no object passed to a call gets
# a frame address without a separate proof for that callee.
micro mir_scoped_objects(function: MirFunction, table: TypeTable) -> Result<MirFrameObjects, utf8> {
    match mir_frame_objects(function, table) {
        case Fine(proof):
            if proof.calls.is_empty() { return Fine(proof) }
            return Fine(MirFrameObjects {constructors: [], parameters: proof.parameters, calls: proof.calls})
        case Fail(_): ()
    }
    if !function.implementation.has_body() || function.entry_block.is_none() { return Fail("reference requires a source body") }
    let mut parameters: ArrayList<usize> = ArrayList::new(0)
    let mut slots: HashMap<usize, bool> = HashMap::new(0)
    let mut values: HashMap<u32, bool> = HashMap::new(0)
    let mut references: HashMap<u32, TypeId> = HashMap::new(0)
    let mut calls: HashMap<u32, [MirFrameArgument]> = HashMap::new(0)
    let mut i: usize = 0
    while i < function.params.length() {
        let param: MirParam = function.params⁅i⁆
        if type_table_is_class(table, param.ty) {
            if !type_table_is_closed(table, param.ty) { return Fail("open reference parameter") }
            parameters.push(i)
            if !param.is_mutable { slots.insert(param.local.index, true) }
        }
        i = i + 1
    }
    # MIR availability already proves initialization and dominance. Compute
    # a conservative union of read-only origins independently of block order,
    # including aliases introduced by later iterations of a loop.
    let mut changed: bool = true
    let mut b: usize = 0
    while changed {
        let count: usize = values.length() + slots.length()
        b = 0
        while b < function.blocks.length() {
            let block: MirBlock = function.blocks⁅b⁆
            i = 0
            while i < block.instructions.length() {
                let op: MirInstruction = block.instructions⁅i⁆
                i = i + 1
                if type_table_is_class(table, op.ty) {
                    if !type_table_is_closed(table, op.ty) { return Fail("open reference value") }
                    references.insert(op.result, op.ty)
                }
                # Scalar results carry data, never a borrow of the source.
                # In particular, allocating by a computed length does not
                # make the fresh allocation an alias of the measured object.
                else if type_table_is_integer(table, op.ty) || type_table_is_bool(table, op.ty)
                    || type_table_is_float(table, op.ty) || type_table_is_char(table, op.ty)
                    || type_table_is_unit(table, op.ty) { continue }
                match op.kind {
                    case LoadLocal { local, ty }:
                        if slots.contains_key(local.index) { values.insert(op.result, true) }
                    case StoreLocal { local, value, ty }:
                        if values.contains_key(value) {
                            slots.insert(local.index, true)
                            values.insert(op.result, true)
                        }
                    case LoadCapture { field }:
                        if !function.captures⁅field.index⁆.shared { values.insert(op.result, true) }
                    # Until a callee proves freshness or a narrower origin, a
                    # returned reference may alias any of its arguments. Track
                    # containers too: a projection alone grants no authority.
                    case InvokeDirect { declaration, arguments }:
                        if mir_read_only_origin(values, arguments) { values.insert(op.result, true) }
                    case InvokeValue { callee, arguments }:
                        if values.contains_key(callee) || mir_read_only_origin(values, arguments) { values.insert(op.result, true) }
                    case StructNew { declaration, field_ids, field_values }:
                        if mir_read_only_origin(values, field_values) { values.insert(op.result, true) }
                    case VariantConstruct { variant, field_ids, field_values }:
                        if mir_read_only_origin(values, field_values) { values.insert(op.result, true) }
                    case TupleLiteral { elements }:
                        if mir_read_only_origin(values, elements) { values.insert(op.result, true) }
                    case TupleField { object, index }:
                        if values.contains_key(object) { values.insert(op.result, true) }
                    case VariantField { value, field }:
                        if values.contains_key(value) { values.insert(op.result, true) }
                    case FieldGet { object, field }:
                        if values.contains_key(object) { values.insert(op.result, true) }
                    case FieldReplace { object, field, value }:
                        if values.contains_key(object) || values.contains_key(value) { values.insert(op.result, true) }
                    case FieldSet { object, field, value }:
                        if values.contains_key(value) { values.insert(op.result, true) }
                    else: ()
                }
            }
            b = b + 1
        }
        changed = count != values.length() + slots.length()
    }
    b = 0
    while b < function.blocks.length() {
        let block: MirBlock = function.blocks⁅b⁆
        i = 0
        while i < block.instructions.length() {
            let op: MirInstruction = block.instructions⁅i⁆
            match op.kind {
                case FieldSet { object, field, value }:
                    if values.contains_key(object) { return Fail("read-only class alias") }
                case Closure { declaration, captures }:
                    let mut j: usize = 0
                    while j < captures.length() {
                        let capture: MirCapture = captures⁅j⁆
                        if capture.shared && slots.contains_key(capture.source.index) { return Fail("read-only class capture") }
                        j = j + 1
                    }
                case InvokeDirect { declaration, arguments }:
                    mir_record_loans(function, block, i, op.result, arguments, references, values, calls)
                case InvokeValue { callee, arguments }:
                    mir_record_loans(function, block, i, op.result, arguments, references, values, calls)
                else: ()
            }
            i = i + 1
        }
        b = b + 1
    }
    return Fine(MirFrameObjects {constructors: [], parameters: parameters.to_array(), calls: calls})
}

private micro mir_read_only_origin(values: HashMap<u32, bool>, operands: [u32]) -> bool {
    let mut i: usize = 0
    while i < operands.length() {
        if values.contains_key(operands⁅i⁆) { return true }
        i = i + 1
    }
    return false
}

private micro mir_record_loans(function: MirFunction, block: MirBlock, i: usize, result: u32, arguments: [u32],
    references: HashMap<u32, TypeId>, values: HashMap<u32, bool>, mut calls: HashMap<u32, [MirFrameArgument]>) -> unit {
    let mut loans: ArrayList<MirFrameArgument> = ArrayList::new(0)
    let mut j: usize = 0
    while j < arguments.length() {
        let value: u32 = arguments⁅j⁆
        match references.get(value) {
            case Some(ty):
                let writable: bool = !values.contains_key(value) && mir_writable_receiver(function, block, i, value)
                loans.push(MirFrameArgument {position: j, ty: ty, writable: writable})
            case None: ()
        }
        j = j + 1
    }
    if loans.length() != 0 { calls.insert(result, loans.to_array()) }
}

# A function address carries requirements. Only the invoking instruction has
# actual arguments, with permissions derived from that caller's SSA values.
micro mir_indirect_positions(table: TypeTable, signature: TypeRecord, loans: [MirFrameArgument]) -> Result<[usize], utf8> {
    let mut positions: ArrayList<usize> = ArrayList::new(loans.length())
    let mut slot: usize = 0
    let mut next: usize = 0
    while slot + 1 < signature.child_ids.length() {
        let required: bool = next < signature.writable_params.length() && signature.writable_params⁅next⁆ as usize == slot
        if required { next = next + 1 }
        let ty: TypeId = TypeId {value: signature.child_ids⁅slot⁆}
        if type_table_is_class(table, ty) {
            if positions.length() >= loans.length() { return Fail("missing indirect reference loan") }
            let loan: MirFrameArgument = loans⁅positions.length()⁆
            if loan.position != slot || loan.ty.value != ty.value { return Fail("invalid indirect reference loan") }
            if required && !loan.writable { return Fail("mutable callback requires a writable argument") }
            positions.push(slot)
        }
        slot = slot + 1
    }
    if positions.length() != loans.length() || next != signature.writable_params.length() { return Fail("invalid indirect permissions") }
    return Fine(positions.to_array())
}

# Only run after slot, capture, signature and availability checks. Avoid a
# second flow analysis for functions without writable indirect arguments.
micro mir_verify_callback_permissions(function: MirFunction, table: TypeTable, types: [Option<TypeId>]) -> MirVerifyFailure {
    let proof: MirFrameObjects = match mir_scoped_objects(function, table) {
        case Fine(value): value
        case Fail(_): return mir_verify_function_failure("valkyrie.mir.callback_permission", function.symbol)
    }
    let mut b: usize = 0
    while b < function.blocks.length() {
        let block: MirBlock = function.blocks⁅b⁆
        let mut i: usize = 0
        while i < block.instructions.length() {
            let instruction: MirInstruction = block.instructions⁅i⁆
            match instruction.kind {
                case InvokeValue { callee, arguments }:
                    let signature: TypeRecord = table.records⁅types⁅callee as usize⁆.unwrap().value as usize⁆
                    let loans: [MirFrameArgument] = match proof.calls.get(instruction.result) {
                        case Some(found): found
                        case None: []
                    }
                    match mir_indirect_positions(table, signature, loans) {
                        case Fine(_): ()
                        case Fail(_): return mir_instruction_failure("valkyrie.mir.callback_permission", function.symbol, instruction)
                    }
                    let mut p: usize = 0
                    while p < signature.writable_params.length() {
                        let slot: usize = signature.writable_params⁅p⁆ as usize
                        if !mir_writable_receiver(function, block, i, arguments⁅slot⁆) {
                            return mir_instruction_failure("valkyrie.mir.callback_permission", function.symbol, instruction)
                        }
                        p = p + 1
                    }
                else: ()
            }
            i = i + 1
        }
        b = b + 1
    }
    return mir_verify_ok()
}
