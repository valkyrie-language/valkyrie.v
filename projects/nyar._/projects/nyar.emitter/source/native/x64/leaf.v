namespace nyar.emitter.native.x64.leaf;

using nyar.emitter.native.x64.leaf;
using nyar.emitter.native.x64.program;
using std.types.{Option, Some, None, Result, Fine, Fail};
using std.collection.{ArrayList};

# Straight-line Win64 leaf assembly with register arguments. Only RAX may
# be written. The input registers are immutable, so no stack or saves are needed.
structure Win64Leaf {
    parameters: usize
    predicate: bool
    instructions: [utf8]
}

private micro leaf_input(name: utf8, count: usize) -> Option<usize> {
    let names: [utf8] = ["rcx", "rdx", "r8", "r9"]
    let mut i: usize = 0
    while i < count && i < names.length() {
        if name == names⁅i⁆ { return Some(i) }
        i = i + 1
    }
    return None
}

private micro leaf_binary(name: utf8) -> Option<NativeIntegerBinaryOperation> {
    if name == "add" { return Some(Add) }
    if name == "sub" { return Some(Subtract) }
    if name == "imul" { return Some(Multiply) }
    if name == "and" { return Some(BitAnd) }
    if name == "or" { return Some(BitOr) }
    if name == "xor" { return Some(BitXor) }
    return None
}

private micro leaf_condition(name: utf8) -> Option<NativeCompareOperation> {
    if name == "sete" { return Some(Equal) }
    if name == "setne" { return Some(NotEqual) }
    if name == "setb" { return Some(LessUnsigned) }
    if name == "setl" { return Some(LessSigned) }
    return None
}

# Translate the actual instruction stream, never the link name. A pending
# comparison must feed SETcc immediately and only AL is defined afterwards.
micro assemble_win64_leaf(mut builder: X64ModuleBuilder, leaf: Win64Leaf) -> Result<X64FunctionId, utf8> {
    if leaf.parameters > 4 || leaf.instructions.length() < 2 { return Fail("unsupported leaf signature or body") }
    let mut types: ArrayList<X64Scalar> = ArrayList::new(leaf.parameters)
    while types.length() < leaf.parameters { types.push(I64) }
    let target: X64FunctionId = builder.declare_function(X64Signature { parameters: types.to_array(), returns: I64 })
    let block: X64BlockId = match builder.create_block(target) {
        case Fine(value): value
        case Fail(error): return Fail(error)
    }
    let mut inputs: ArrayList<X64ValueId> = ArrayList::new(leaf.parameters)
    while inputs.length() < leaf.parameters {
        match builder.parameter(target, block, inputs.length() as u32, I64) {
            case Fine(value): inputs.push(value)
            case Fail(error): return Fail(error)
        }
    }
    let mut accumulator: Option<X64ValueId> = None
    let mut predicate: bool = false
    let mut i: usize = 0
    while i < leaf.instructions.length() {
        let words: [utf8] = leaf.instructions⁅i⁆.split_whitespace()
        i = i + 1
        if words.length() == 1 && words⁅0⁆ == "ret" {
            if i != leaf.instructions.length() || accumulator.is_none() || predicate != leaf.predicate { return Fail("invalid leaf return") }
            match builder.terminate(target, block, ReturnValue { value: accumulator.unwrap() }) {
                case Fine(_): return Fine(target)
                case Fail(error): return Fail(error)
            }
        }
        if predicate || words.length() != 3 || !words⁅1⁆.ends_with(",") { return Fail("invalid leaf instruction") }
        let source: usize = match leaf_input(words⁅2⁆, leaf.parameters) {
            case Some(slot): slot
            case None: return Fail("undefined leaf register")
        }
        let rhs: X64ValueId = inputs⁅source⁆
        let destination: utf8 = words⁅1⁆.slice(0, words⁅1⁆.length() - 1)
        if words⁅0⁆ == "cmp" {
            if i >= leaf.instructions.length() { return Fail("missing flag consumer") }
            let flags: [utf8] = leaf.instructions⁅i⁆.split_whitespace()
            i = i + 1
            if flags.length() != 2 || flags⁅1⁆ != "al" { return Fail("invalid flag consumer") }
            let comparison: NativeCompareOperation = match leaf_condition(flags⁅0⁆) {
                case Some(value): value
                case None: return Fail("unsupported flag condition")
            }
            let mut left: Option<X64ValueId> = accumulator
            if destination != "rax" {
                match leaf_input(destination, leaf.parameters) {
                    case Some(slot): left = Some(inputs⁅slot⁆)
                    case None: return Fail("undefined comparison register")
                }
            }
            if left.is_none() { return Fail("undefined accumulator") }
            match builder.compare(target, block, comparison, I64, left.unwrap(), rhs) {
                case Fine(value): accumulator = Some(value)
                case Fail(error): return Fail(error)
            }
            predicate = true
        } else {
            if destination != "rax" { return Fail("invalid leaf write") }
            if words⁅0⁆ == "mov" { accumulator = Some(rhs) }
            else {
                let operation: NativeIntegerBinaryOperation = match leaf_binary(words⁅0⁆) {
                    case Some(value): value
                    case None: return Fail("unsupported leaf instruction")
                }
                if accumulator.is_none() { return Fail("undefined accumulator") }
                match builder.integer_binary(target, block, operation, I64, accumulator.unwrap(), rhs, Wrap) {
                    case Fine(value): accumulator = Some(value)
                    case Fail(error): return Fail(error)
                }
            }
        }
    }
    return Fail("missing leaf return")
}
