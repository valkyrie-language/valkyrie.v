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
                if !type_table_is_class(table, op.ty) { continue }
                if !type_table_is_closed(table, op.ty) { return Fail("open reference value") }
                references.insert(op.result, op.ty)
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
                    case FieldGet { object, field }:
                        if values.contains_key(object) { values.insert(op.result, true) }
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
                    if loans.length() != 0 { calls.insert(op.result, loans.to_array()) }
                else: ()
            }
            i = i + 1
        }
        b = b + 1
    }
    return Fine(MirFrameObjects {constructors: [], parameters: parameters.to_array(), calls: calls})
}
