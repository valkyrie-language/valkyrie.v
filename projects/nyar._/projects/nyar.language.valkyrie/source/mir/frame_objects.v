namespace nyar.language.valkyrie.mir;

using nyar.language.valkyrie.mir;
using nyar.language.valkyrie.type_table;
using std.collection.{ArrayList, HashMap};
using std.types.{Result, Fine, Fail, Option, Some, None};

structure MirFrameObjects {
    constructors: [u32]
}

# A deliberately small proof: all definitions and uses of these references
# are in the entry block, which has no incoming edge. The local state here
# describes definite initialization and is independent of target storage.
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
    let mut available: HashMap<u64, bool> = HashMap::new(0)
    let mut b: usize = 0
    while b < function.blocks.length() {
        let block: MirBlock = function.blocks⁅b⁆
        let in_entry: bool = block.id.index == entry.index
        if mir_frame_block_reenters(block.terminator, entry) { return Fail("class frame entry can repeat") }
        if mir_frame_terminator_uses(block.terminator, references) { return Fail("class reference escapes frame operations") }
        let mut i: usize = 0
        while i < block.instructions.length() {
            let instruction: MirInstruction = block.instructions⁅i⁆
            i = i + 1
            match mir_frame_visit(instruction, in_entry, table, references, constructors, locals, available) {
                case Fine(_): ()
                case Fail(error): return Fail(error)
            }
        }
        b = b + 1
    }
    return Fine(MirFrameObjects { constructors: constructors.to_array() })
}

private micro mir_frame_visit(instruction: MirInstruction, in_entry: bool, table: TypeTable, references: HashMap<u64, TypeId>,
    mut constructors: ArrayList<u32>, mut locals: HashMap<u64, TypeId>, mut available: HashMap<u64, bool>
) -> Result<bool, utf8> {
    let reference: bool = references.contains_key(instruction.result as u64)
    if reference && !in_entry { return Fail("class reference outside the frame entry block") }
    let supported: bool = mir_frame_instruction(instruction, in_entry, table, references, constructors, locals, available)
    if !supported { return Fail("class reference escapes frame operations or lacks initialization") }
    if reference { available.insert(instruction.result as u64, true) }
    return Fine(true)
}

private micro mir_frame_instruction(instruction: MirInstruction, in_entry: bool, table: TypeTable, references: HashMap<u64, TypeId>,
    mut constructors: ArrayList<u32>, mut locals: HashMap<u64, TypeId>, available: HashMap<u64, bool>
) -> bool {
    let reference: bool = references.contains_key(instruction.result as u64)
    match instruction.kind {
        case StructNew { declaration, field_ids, field_values }:
            if mir_frame_uses_any(references, field_values) { return false }
            if reference { constructors.push(instruction.result) }
            return true
        case LoadLocal { local, ty }:
            if !reference { return true }
            let bound: Option<TypeId> = locals.get(local.index as u64)
            if bound.is_none() { return false }
            return bound.unwrap().value == ty.value
        case StoreLocal { local, value, ty }:
            if !reference { return !references.contains_key(value as u64) && !locals.contains_key(local.index as u64) }
            if !available.contains_key(value as u64) { return false }
            locals.insert(local.index as u64, ty)
            return true
        case FieldGet { object, field }:
            return !reference && mir_frame_receiver_available(references, available, in_entry, object)
        case FieldSet { object, field, value }:
            return !reference && !references.contains_key(value as u64) && mir_frame_receiver_available(references, available, in_entry, object)
        case Closure { declaration, captures }:
            return !reference && !mir_frame_captures_class(table, locals, captures)
        else:
            return !reference && !mir_frame_other_use(instruction.kind, references)
    }
}

private micro mir_frame_receiver_available(references: HashMap<u64, TypeId>, available: HashMap<u64, bool>, in_entry: bool, object: u32) -> bool {
    return !references.contains_key(object as u64) || (in_entry && available.contains_key(object as u64))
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
