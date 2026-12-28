namespace nyar.language.valkyrie.mir;

using nyar.language.valkyrie.mir;
using nyar.language.valkyrie.type_table;
using std.collection.{ArrayList, HashMap};
using std.types.{Result, Fine, Fail, Option, Some, None};

structure MirFrameObjects {
    constructors: [u32]
    parameters: [usize]
    calls: HashMap<u32, [MirFrameArgument]>
}

structure MirFrameArgument {
    position: usize
    ty: TypeId
    writable: bool
}

private structure MirFrameSlot {
    ty: TypeId
    read_only: bool
}

private structure MirFrameProof {
    constructors: ArrayList<u32>
    parameters: [usize]
    calls: HashMap<u32, [MirFrameArgument]>
    locals: HashMap<u64, MirFrameSlot>
}

# Constructors and reference-slot writes are limited to a non-reentered
# entry. Other blocks may reload those initialized slots, but only use
# reference values defined earlier in their own block.
micro mir_frame_objects(function: MirFunction, table: TypeTable) -> Result<MirFrameObjects, utf8> {
    if type_table_is_class(table, function.return_type) { return Fail("class result needs a lifetime beyond the frame") }
    let mut incoming: ArrayList<usize> = ArrayList::new(0)
    let mut locals: HashMap<u64, MirFrameSlot> = HashMap::new(0)
    let mut i: usize = 0
    while i < function.params.length() {
        let param: MirParam = function.params⁅i⁆
        if type_table_is_class(table, param.ty) {
            if !type_table_is_closed(table, param.ty) || !function.implementation.has_body() || function.captures.length() != 0 {
                return Fail("class parameter needs a closed source body")
            }
            incoming.push(i)
            locals.insert(param.local.index as u64, MirFrameSlot {ty: param.ty, read_only: !param.is_mutable})
        }
        i = i + 1
    }
    let mut references: Option<HashMap<u64, TypeId>> = None
    let mut b: usize = 0
    while b < function.blocks.length() {
        let block: MirBlock = function.blocks⁅b⁆
        i = 0
        while i < block.instructions.length() {
            let instruction: MirInstruction = block.instructions⁅i⁆
            if type_table_is_class(table, instruction.ty) {
                if references.is_none() { references = Some(HashMap::new(0)) }
                let mut entries: HashMap<u64, TypeId> = references.unwrap()
                entries.insert(instruction.result as u64, instruction.ty)
            }
            i = i + 1
        }
        b = b + 1
    }
    let parameters: [usize] = incoming.to_array()
    let proof: MirFrameProof = MirFrameProof {constructors: ArrayList::new(0), parameters: parameters,
        calls: HashMap::new(0), locals: locals}
    if references.is_none() && parameters.length() == 0 {
        return Fine(MirFrameObjects {constructors: [], parameters: [], calls: proof.calls})
    }
    if function.entry_block.is_none() { return Fail("missing class frame entry") }
    if references.is_none() { references = Some(HashMap::new(0)) }
    return mir_frame_object_uses(function, table, references.unwrap(), function.entry_block.unwrap(), proof)
}

private micro mir_frame_object_uses(function: MirFunction, table: TypeTable, references: HashMap<u64, TypeId>,
    entry: MirBlockId, proof: MirFrameProof
) -> Result<MirFrameObjects, utf8> {
    let mut first: Option<usize> = None
    let mut b: usize = 0
    while b < function.blocks.length() {
        let block: MirBlock = function.blocks⁅b⁆
        if mir_frame_block_reenters(block.terminator, entry) { return Fail("class frame entry can repeat") }
        if mir_frame_terminator_uses(block.terminator, references) { return Fail("class reference escapes frame operations") }
        if block.id.index == entry.index {
            if first.is_some() { return Fail("duplicate class frame entry") }
            first = Some(b)
        }
        b = b + 1
    }
    if first.is_none() { return Fail("missing class frame entry") }
    match mir_frame_visit_block(function, function.blocks⁅first.unwrap()⁆, true, table, references, proof) {
        case Fine(_): ()
        case Fail(error): return Fail(error)
    }
    b = 0
    while b < function.blocks.length() {
        if b != first.unwrap() {
            match mir_frame_visit_block(function, function.blocks⁅b⁆, false, table, references, proof) {
                case Fine(_): ()
                case Fail(error): return Fail(error)
            }
        }
        b = b + 1
    }
    return Fine(MirFrameObjects {constructors: proof.constructors.to_array(), parameters: proof.parameters, calls: proof.calls})
}

private micro mir_frame_visit_block(function: MirFunction, block: MirBlock, in_entry: bool, table: TypeTable,
    references: HashMap<u64, TypeId>, proof: MirFrameProof
) -> Result<bool, utf8> {
    let mut available: HashMap<u64, bool> = HashMap::new(0)
    let mut i: usize = 0
    while i < block.instructions.length() {
        let instruction: MirInstruction = block.instructions⁅i⁆
        if !mir_frame_instruction(function, block, i, instruction, in_entry, table, references, proof, available) {
            return Fail("class reference escapes frame operations or lacks initialization")
        }
        i = i + 1
    }
    return Fine(true)
}

private micro mir_frame_instruction(function: MirFunction, block: MirBlock, before: usize, instruction: MirInstruction,
    in_entry: bool, table: TypeTable, references: HashMap<u64, TypeId>, proof: MirFrameProof, mut available: HashMap<u64, bool>
) -> bool {
    let reference: bool = references.contains_key(instruction.result as u64)
    match instruction.kind {
        case StructNew { declaration, field_ids, field_values }:
            if mir_frame_uses_any(references, field_values) { return false }
            if reference {
                if !in_entry { return false }
                proof.constructors.push(instruction.result)
                available.insert(instruction.result as u64, false)
            }
            return true
        case LoadLocal { local, ty }:
            let slot: Option<MirFrameSlot> = proof.locals.get(local.index as u64)
            if !reference { return slot.is_none() }
            if slot.is_none() || slot.unwrap().ty.value != ty.value { return false }
            available.insert(instruction.result as u64, slot.unwrap().read_only)
            return true
        case StoreLocal { local, value, ty }:
            if !reference { return !references.contains_key(value as u64) && !proof.locals.contains_key(local.index as u64) }
            let permission: Option<bool> = available.get(value as u64)
            if !in_entry || permission.is_none() { return false }
            if references.get(value as u64).unwrap().value != ty.value { return false }
            match proof.locals.get(local.index as u64) {
                case Some(bound):
                    if bound.ty.value != ty.value { return false }
                case None: ()
            }
            proof.locals.insert(local.index as u64, MirFrameSlot {ty: ty, read_only: permission.unwrap()})
            available.insert(instruction.result as u64, permission.unwrap())
            return true
        case FieldGet { object, field }:
            return !reference && mir_frame_receiver_available(references, available, object)
        case FieldSet { object, field, value }:
            if reference || references.contains_key(value as u64) { return false }
            if !references.contains_key(object as u64) { return true }
            match available.get(object as u64) {
                case Some(read_only): return !read_only
                case None: return false
            }
        case InvokeDirect { declaration, arguments }:
            if reference { return false }
            if !mir_frame_uses_any(references, arguments) { return true }
            if proof.parameters.length() != 0 { return false }
            let mut borrowed: ArrayList<MirFrameArgument> = ArrayList::new(0)
            let mut i: usize = 0
            while i < arguments.length() {
                let value: u32 = arguments⁅i⁆
                match references.get(value as u64) {
                    case Some(ty):
                        let permission: Option<bool> = available.get(value as u64)
                        if permission.is_none() { return false }
                        let writable: bool = !permission.unwrap() && mir_writable_receiver(function, block, before, value)
                        borrowed.push(MirFrameArgument {position: i, ty: ty, writable: writable})
                    case None: ()
                }
                i = i + 1
            }
            proof.calls.insert(instruction.result, borrowed.to_array())
            return true
        case Closure { declaration, captures }:
            return !reference && !mir_frame_captures_class(table, proof.locals, captures)
        else:
            return !reference && !mir_frame_other_use(instruction.kind, references)
    }
}

private micro mir_frame_receiver_available(references: HashMap<u64, TypeId>, available: HashMap<u64, bool>, object: u32) -> bool {
    return !references.contains_key(object as u64) || available.contains_key(object as u64)
}

private micro mir_frame_captures_class(table: TypeTable, locals: HashMap<u64, MirFrameSlot>, captures: [MirCapture]) -> bool {
    let mut i: usize = 0
    while i < captures.length() {
        let capture: MirCapture = captures⁅i⁆
        if type_table_is_class(table, capture.ty) || locals.contains_key(capture.source.index as u64) { return true }
        i = i + 1
    }
    return false
}

private micro mir_frame_uses_any(references: HashMap<u64, TypeId>, operands: [u32]) -> bool {
    let mut i: usize = 0
    while i < operands.length() {
        if references.contains_key(operands⁅i⁆ as u64) { return true }
        i = i + 1
    }
    return false
}

private micro mir_frame_block_reenters(terminator: MirTerminator, entry: MirBlockId) -> bool {
    match terminator {
        case Jump { target }: return target.index == entry.index
        case CondBranch { condition, then_target, else_target }: return then_target.index == entry.index || else_target.index == entry.index
        case LiteralBranch { value, literal, then_target, else_target }: return then_target.index == entry.index || else_target.index == entry.index
        else: return false
    }
}

private micro mir_frame_terminator_uses(terminator: MirTerminator, references: HashMap<u64, TypeId>) -> bool {
    match terminator {
        case Return { value }: return references.contains_key(value as u64)
        case Raise { value }: return references.contains_key(value as u64)
        case CondBranch { condition, then_target, else_target }: return references.contains_key(condition as u64)
        case LiteralBranch { value, literal, then_target, else_target }: return references.contains_key(value as u64)
        else: return false
    }
}

# Fail closed: a new MIR instruction must specify what it does with references
# before a frame-local object can appear in a function containing it.
private micro mir_frame_other_use(kind: MirInstructionKind, references: HashMap<u64, TypeId>) -> bool {
    match kind {
        case InvokeDirect { declaration, arguments }: return mir_frame_uses_any(references, arguments)
        case InvokeValue { callee, arguments }: return references.contains_key(callee as u64) || mir_frame_uses_any(references, arguments)
        case MessageReference { key, arguments }: return mir_frame_uses_any(references, arguments)
        case TupleField { object, index }: return references.contains_key(object as u64)
        case PointerLoad { pointer }: return references.contains_key(pointer as u64)
        case PointerStore { pointer, value }: return references.contains_key(pointer as u64) || references.contains_key(value as u64)
        case ArrayLiteral { elements }: return mir_frame_uses_any(references, elements)
        case TupleLiteral { elements }: return mir_frame_uses_any(references, elements)
        case VariantConstruct { variant, field_ids, field_values }: return mir_frame_uses_any(references, field_values)
        case VariantTest { value, variant }: return references.contains_key(value as u64)
        case VariantField { value, field }: return references.contains_key(value as u64)
        case Cast { value, ty }: return references.contains_key(value as u64)
        case StoreCapture { field, value }: return references.contains_key(value as u64)
        case ConstInt { value }: return false
        case ConstFloat { value }: return false
        case ConstString { value }: return false
        case ConstChar { value }: return false
        case ConstBool { value }: return false
        case ConstUnit: return false
        case ConstNull: return false
        case ConstNullDataPointer: return false
        case LoadCapture { field }: return false
        case EnumVariant { variant }: return false
        case LoadFlag { member }: return false
        case Nop: return false
        else: return true
    }
}

# Prove a read-only function parameter is only ever invoked in this body.
# Inspect every load before checking uses: block order need not be dominance order.
micro mir_invoke_only(function: MirFunction, position: usize) -> bool {
    if !function.implementation.has_body() || function.params⁅position⁆.is_mutable { return false }
    let mut inputs: HashMap<u64, TypeId> = HashMap::new(0)
    let mut b: usize = 0
    while b < function.blocks.length() {
        let code: [MirInstruction] = function.blocks⁅b⁆.instructions
        let mut i: usize = 0
        while i < code.length() {
            let op: MirInstruction = code⁅i⁆
            match op.kind {
                case LoadLocal { local, ty }:
                    if local.index == position { inputs.insert(op.result as u64, ty) }
                case StoreLocal { local, value, ty }:
                    if local.index == position { return false }
                case Closure { declaration, captures }:
                    let mut j: usize = 0
                    while j < captures.length() {
                        if captures⁅j⁆.source.index == position { return false }
                        j = j + 1
                    }
                else: ()
            }
            i = i + 1
        }
        b = b + 1
    }
    return mir_scoped_uses(function, inputs, None)
}

# A borrowed closure may be invoked locally or passed to a proven invoke-only
# parameter. A callee proof cannot rely on another proof (including its own).
micro mir_scoped_uses(function: MirFunction, inputs: HashMap<u64, TypeId>, index: Option<MirCallableIndex>) -> bool {
    let mut b: usize = 0
    while b < function.blocks.length() {
        let block: MirBlock = function.blocks⁅b⁆
        if mir_frame_terminator_uses(block.terminator, inputs) { return false }
        let mut i: usize = 0
        while i < block.instructions.length() {
            let op: MirInstruction = block.instructions⁅i⁆
            match op.kind {
                case InvokeDirect { declaration, arguments }:
                    let mut j: usize = 0
                    while j < arguments.length() {
                        if inputs.contains_key(arguments⁅j⁆ as u64) {
                            if index.is_none() { return false }
                            let target: Option<MirCallable> = index.unwrap().entries.get(declaration.index)
                            if target.is_none() || !target.unwrap().accepts_scoped(j) { return false }
                        }
                        j = j + 1
                    }
                case InvokeValue { callee, arguments }:
                    if mir_frame_uses_any(inputs, arguments) { return false }
                case LoadLocal { local, ty }: ()
                case Closure { declaration, captures }: ()
                case StoreLocal { local, value, ty }: if inputs.contains_key(value as u64) { return false }
                case StructNew { declaration, field_ids, field_values }: if mir_frame_uses_any(inputs, field_values) { return false }
                case FieldGet { object, field }: if inputs.contains_key(object as u64) { return false }
                case FieldSet { object, field, value }:
                    if inputs.contains_key(object as u64) || inputs.contains_key(value as u64) { return false }
                case FieldReplace { object, field, value }:
                    if inputs.contains_key(object as u64) || inputs.contains_key(value as u64) { return false }
                else: if mir_frame_other_use(op.kind, inputs) { return false }
            }
            i = i + 1
        }
        b = b + 1
    }
    return true
}
