namespace nyar.emitter.native.x64.leaf;

using nyar.emitter.native.x64.leaf;
using nyar.emitter.native.x64.program;
using std.types.{Option, Some, None, Result, Fine, Fail};
using std.collection.{ArrayList};

# Straight-line Win64 leaf assembly. Only RAX is writable before the final
# division sequence, which consumes RDX:RAX and can also return the remainder.
structure Win64Leaf {
    parameters: usize
    predicate: bool
    instructions: [utf8]
}

micro assemble_win64_relocated_leaf(mut builder: X64ModuleBuilder, instructions: [utf8], immediate: u32) -> Result<X64FunctionId, utf8> {
    let invalid: utf8 = "expected mov rax, 0 and ret in relocated leaf"
    if instructions.length() != 2 { return Fail(invalid) }
    let move: [utf8] = instructions⁅0⁆.split_whitespace()
    let finish: [utf8] = instructions⁅1⁆.split_whitespace()
    if move.length() != 3 || move⁅0⁆ != "mov" || move⁅1⁆ != "rax," || move⁅2⁆ != "0"
        || finish.length() != 1 || finish⁅0⁆ != "ret" { return Fail(invalid) }
    let target: X64FunctionId = builder.declare_function(X64Signature { parameters: [], returns: Some(I64) })
    let block: X64BlockId = match builder.create_block(target) {
        case Fine(value): value
        case Fail(error): return Fail(error)
    }
    let value: X64ValueId = match builder.integer_constant(target, block, immediate as i64) {
        case Fine(result): result
        case Fail(error): return Fail(error)
    }
    match builder.terminate(target, block, ReturnValue { value: value }) {
        case Fine(_): return Fine(target)
        case Fail(error): return Fail(error)
    }
}

# Win64 (address, unsigned byte offset) -> address. Verify the actual
# dataflow from the first parameter before translating its machine words.
micro assemble_win64_address_leaf(mut builder: X64ModuleBuilder, instructions: [utf8]) -> Result<X64FunctionId, utf8> {
    let invalid: utf8 = "expected a direct address derivation from the base and byte offset"
    if instructions.length() != 3 { return Fail(invalid) }
    let copy: [utf8] = instructions⁅0⁆.split_whitespace()
    let offset: [utf8] = instructions⁅1⁆.split_whitespace()
    if copy.length() != 3 || copy⁅0⁆ != "mov" || copy⁅1⁆ != "rax," || copy⁅2⁆ != "rcx"
        || offset.length() != 3 || offset⁅0⁆ != "add" || offset⁅1⁆ != "rax," || offset⁅2⁆ != "rdx" {
        return Fail(invalid)
    }
    let finish: [utf8] = instructions⁅2⁆.split_whitespace()
    if finish.length() != 1 || finish⁅0⁆ != "ret" { return Fail(invalid) }
    return assemble_win64_leaf(builder, Win64Leaf { parameters: 2, predicate: false, instructions: instructions })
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
    let target: X64FunctionId = builder.declare_function(X64Signature { parameters: types.to_array(), returns: Some(I64) })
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
        if predicate { return Fail("invalid instruction after predicate") }
        let narrow: bool = words.length() == 1 && words⁅0⁆ == "cdq"
        let signed_high: bool = narrow || (words.length() == 1 && words⁅0⁆ == "cqo")
        let zero_high: bool = words.length() == 3 && words⁅0⁆ == "xor" && words⁅1⁆ == "rdx," && words⁅2⁆ == "rdx"
        if signed_high || zero_high {
            if accumulator.is_none() || leaf.parameters == 0 || i >= leaf.instructions.length() { return Fail("missing dividend") }
            let divide: [utf8] = leaf.instructions⁅i⁆.split_whitespace()
            i = i + 1
            let divisor: utf8 = if narrow { "ecx" } else { "rcx" }
            if divide.length() != 2 || divide⁅1⁆ != divisor { return Fail("invalid divisor") }
            if (signed_high && divide⁅0⁆ != "idiv") || (zero_high && divide⁅0⁆ != "div") { return Fail("invalid high dividend") }
            let mut operation: NativeIntegerBinaryOperation = if signed_high { DivideSigned } else { DivideUnsigned }
            let width: X64Scalar = if narrow { I32 } else { I64 }
            if narrow {
                if i + 2 != leaf.instructions.length() { return Fail("expected extended division result") }
                let extend: [utf8] = leaf.instructions⁅i⁆.split_whitespace()
                if extend.length() != 3 || extend⁅0⁆ != "movsxd" || extend⁅1⁆ != "rax," { return Fail("invalid sign extension") }
                if extend⁅2⁆ == "edx" { operation = RemainderSigned }
                else if extend⁅2⁆ != "eax" { return Fail("invalid division result") }
                i = i + 1
            } else if i + 2 == leaf.instructions.length() {
                let move: [utf8] = leaf.instructions⁅i⁆.split_whitespace()
                if move.length() != 3 || move⁅0⁆ != "mov" || move⁅1⁆ != "rax," || move⁅2⁆ != "rdx" { return Fail("invalid remainder move") }
                operation = if signed_high { RemainderSigned } else { RemainderUnsigned }
                i = i + 1
            }
            if i + 1 != leaf.instructions.length() || leaf.instructions⁅i⁆ != "ret" { return Fail("expected return after division") }
            match builder.integer_binary(target, block, operation, width, accumulator.unwrap(), inputs⁅0⁆, Trap) {
                case Fine(value): accumulator = Some(value)
                case Fail(error): return Fail(error)
            }
            continue
        }
        if words.length() != 3 || !words⁅1⁆.ends_with(",") { return Fail("invalid leaf instruction") }
        if words⁅2⁆ == "cl" {
            if leaf.parameters == 0 || words⁅1⁆ != "rax," || accumulator.is_none() { return Fail("invalid shift operands") }
            let mut operation: NativeIntegerBinaryOperation = ShiftLeft
            if words⁅0⁆ == "shr" { operation = ShiftRightUnsigned }
            else if words⁅0⁆ == "sar" { operation = ShiftRightSigned }
            else if words⁅0⁆ != "shl" { return Fail("invalid shift") }
            match builder.integer_binary(target, block, operation, I64, accumulator.unwrap(), inputs⁅0⁆, Wrap) {
                case Fine(value): accumulator = Some(value)
                case Fail(error): return Fail(error)
            }
            continue
        }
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
