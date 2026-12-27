namespace nyar.language.valkyrie.mir;

using nyar.language.valkyrie.mir;
using nyar.language.valkyrie.type_table;
using std.collection.{ArrayList, HashMap};
using std.types.{Result, Fine, Fail, Option, Some, None};

structure MirFrameObjects {
    constructors: [u32]
}

# Constructors and reference-slot writes are limited to a non-reentered
# entry. Other blocks may reload those initialized slots, but only use
# reference values defined earlier in their own block.
micro mir_frame_objects(function: MirFunction, table: TypeTable) -> Result<MirFrameObjects, utf8> {
    if type_table_is_class(table, function.return_type) { return Fail("class result needs a lifetime beyond the frame") }
    let mut i: usize = 0
    while i < function.params.length() {
        if type_table_is_class(table, function.params⁅i⁆.ty) { return Fail("class parameter needs an incoming lifetime") }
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
    if references.is_none() { return Fine(MirFrameObjects { constructors: [] }) }
    if function.entry_block.is_none() { return Fail("missing class frame entry") }
    return mir_frame_object_uses(function, table, references.unwrap(), function.entry_block.unwrap())
}

private micro mir_frame_object_uses(function: MirFunction, table: TypeTable, references: HashMap<u64, TypeId>, entry: MirBlockId) -> Result<MirFrameObjects, utf8> {
    let mut constructors: ArrayList<u32> = ArrayList::new(0)
    let mut locals: HashMap<u64, TypeId> = HashMap::new(0)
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
    match mir_frame_visit_block(function.blocks⁅first.unwrap()⁆, true, table, references, constructors, locals) {
        case Fine(_): ()
        case Fail(error): return Fail(error)
    }
    b = 0
    while b < function.blocks.length() {
        if b != first.unwrap() {
            match mir_frame_visit_block(function.blocks⁅b⁆, false, table, references, constructors, locals) {
                case Fine(_): ()
                case Fail(error): return Fail(error)
            }
        }
        b = b + 1
    }
    return Fine(MirFrameObjects { constructors: constructors.to_array() })
}

private micro mir_frame_visit_block(block: MirBlock, in_entry: bool, table: TypeTable, references: HashMap<u64, TypeId>,
    mut constructors: ArrayList<u32>, mut locals: HashMap<u64, TypeId>
) -> Result<bool, utf8> {
    let mut available: HashMap<u64, bool> = HashMap::new(0)
    let mut i: usize = 0
    while i < block.instructions.length() {
        let instruction: MirInstruction = block.instructions⁅i⁆
        if !mir_frame_instruction(instruction, in_entry, table, references, constructors, locals, available) {
            return Fail("class reference escapes frame operations or lacks initialization")
        }
        if references.contains_key(instruction.result as u64) { available.insert(instruction.result as u64, true) }
        i = i + 1
    }
    return Fine(true)
}

private micro mir_frame_instruction(instruction: MirInstruction, in_entry: bool, table: TypeTable, references: HashMap<u64, TypeId>,
    mut constructors: ArrayList<u32>, mut locals: HashMap<u64, TypeId>, available: HashMap<u64, bool>
) -> bool {
    let reference: bool = references.contains_key(instruction.result as u64)
    match instruction.kind {
        case StructNew { declaration, field_ids, field_values }:
            if mir_frame_uses_any(references, field_values) { return false }
            if reference {
                if !in_entry { return false }
                constructors.push(instruction.result)
            }
            return true
        case LoadLocal { local, ty }:
            if !reference { return !locals.contains_key(local.index as u64) }
            let bound: Option<TypeId> = locals.get(local.index as u64)
            if bound.is_none() { return false }
            return bound.unwrap().value == ty.value
        case StoreLocal { local, value, ty }:
            if !reference { return !references.contains_key(value as u64) && !locals.contains_key(local.index as u64) }
            if !in_entry || !available.contains_key(value as u64) { return false }
            if references.get(value as u64).unwrap().value != ty.value { return false }
            match locals.get(local.index as u64) {
                case Some(bound):
                    if bound.value != ty.value { return false }
                case None: ()
            }
            locals.insert(local.index as u64, ty)
            return true
        case FieldGet { object, field }:
            return !reference && mir_frame_receiver_available(references, available, object)
        case FieldSet { object, field, value }:
            return !reference && !references.contains_key(value as u64) && mir_frame_receiver_available(references, available, object)
        case Closure { declaration, captures }:
            return !reference && !mir_frame_captures_class(table, locals, captures)
        else:
            return !reference && !mir_frame_other_use(instruction.kind, references)
    }
}

private micro mir_frame_receiver_available(references: HashMap<u64, TypeId>, available: HashMap<u64, bool>, object: u32) -> bool {
    return !references.contains_key(object as u64) || available.contains_key(object as u64)
}

private micro mir_frame_captures_class(table: TypeTable, locals: HashMap<u64, TypeId>, captures: [MirCapture]) -> bool {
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
