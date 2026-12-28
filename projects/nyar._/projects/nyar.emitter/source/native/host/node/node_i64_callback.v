namespace nyar.emitter.native.host.node;

using nyar.emitter.native.host.node;
using nyar.emitter.native.x64.program;
using std.collection.{ArrayList};
using std.types.{Result, Fine, Fail};

# 每个回调有自己的参数区。argc 是输入容量和输出实参个数；多留一个位置检测多参。
micro node_export_callback(
    mut builder: X64ModuleBuilder, imports: NodeCallbackImports, target: NodeExport, scoped: bool
) -> Result<X64FunctionId, utf8> {
    let function: X64FunctionId = node_callback_function(builder)
    let start: X64BlockId = match builder.create_block(function) {
        case Fine(value): value
        case Fail(error): return Fail(error)
    }
    let env: X64ValueId = match builder.parameter(function, start, 0, I64) {
        case Fine(value): value
        case Fail(error): return Fail(error)
    }
    let info: X64ValueId = match builder.parameter(function, start, 1, I64) {
        case Fine(value): value
        case Fail(error): return Fail(error)
    }
    let zero: X64ValueId = match builder.integer_constant(function, start, 0) {
        case Fine(value): value
        case Fail(error): return Fail(error)
    }
    let output: X64ValueId = match builder.stack_area(function, start, 1) {
        case Fine(value): value
        case Fail(error): return Fail(error)
    }
    let lossless: X64ValueId = match builder.stack_area(function, start, 1) {
        case Fine(value): value
        case Fail(error): return Fail(error)
    }
    let argc: X64ValueId = match builder.stack_area(function, start, 1) {
        case Fine(value): value
        case Fail(error): return Fail(error)
    }
    let argv: X64ValueId = match builder.stack_area(function, start, (target.parameters.length() + 1) as u32) {
        case Fine(value): value
        case Fail(error): return Fail(error)
    }
    let capacity: X64ValueId = match builder.integer_constant(function, start, (target.parameters.length() + 1) as i64) {
        case Fine(value): value
        case Fail(error): return Fail(error)
    }
    match builder.store(function, start, argc, 0, Mem64, capacity) {
        case Fine(_): ()
        case Fail(error): return Fail(error)
    }
    let failure: X64BlockId = match node_error_block(builder, function, env, zero, imports.throw_error, "Node-API callback failed") {
        case Fine(value): value
        case Fail(error): return Fail(error)
    }
    let invalid: X64BlockId = match node_error_block(builder, function, env, zero, imports.throw_type_error, "Arguments do not match the declared Node signature") {
        case Fine(value): value
        case Fail(error): return Fail(error)
    }
    let read_info: [X64ValueId] = [env, info, argc, argv, zero, zero]
    let check: X64BlockId = match node_checked_call(builder, function, start, failure, imports.get_cb_info, read_info) {
        case Fine(value): value
        case Fail(error): return Fail(error)
    }
    let actual: X64ValueId = match builder.load(function, check, argc, 0, Mem64) {
        case Fine(value): value
        case Fail(error): return Fail(error)
    }
    let expected: X64ValueId = match builder.integer_constant(function, check, target.parameters.length() as i64) {
        case Fine(value): value
        case Fail(error): return Fail(error)
    }
    let correct: X64ValueId = match builder.compare(function, check, Equal, I64, actual, expected) {
        case Fine(value): value
        case Fail(error): return Fail(error)
    }
    let first: X64BlockId = match builder.create_block(function) {
        case Fine(value): value
        case Fail(error): return Fail(error)
    }
    match builder.terminate(function, check, BranchIfZero { condition: correct, then_block: invalid, else_block: first }) {
        case Fine(_): ()
        case Fail(error): return Fail(error)
    }

    let mut current: X64BlockId = first
    let mut inputs: ArrayList<X64ValueId> = ArrayList::new(target.parameters.length())
    let mut context: X64ValueId = zero
    if scoped {
        context = match builder.stack_area(function, current, 4) {
            case Fine(value): value
            case Fail(error): return Fail(error)
        }
        match builder.store(function, current, context, 0, Mem64, env) {
            case Fine(_): ()
            case Fail(error): return Fail(error)
        }
        match builder.store(function, current, context, 8, Mem64, zero) {
            case Fine(_): ()
            case Fail(error): return Fail(error)
        }
        match builder.store(function, current, context, 16, Mem64, zero) {
            case Fine(_): ()
            case Fail(error): return Fail(error)
        }
        match builder.store(function, current, context, 24, Mem64, zero) {
            case Fine(_): ()
            case Fail(error): return Fail(error)
        }
        inputs.push(context)
        inputs.push(zero)
    }
    let mut index: usize = 0
    while index < target.parameters.length() {
        let displacement: i32 = match x64_word_offset(index) {
            case Fine(value): value
            case Fail(error): return Fail(error)
        }
        let argument: X64ValueId = match builder.load(function, current, argv, displacement, Mem64) {
            case Fine(value): value
            case Fail(error): return Fail(error)
        }
        match target.parameters⁅index⁆ {
            case SignedBigInt:
                let get_bigint: X64ImportId = match builder.declare_import(imports.library, "napi_get_value_bigint_int64") {
                    case Fine(value): value
                    case Fail(error): return Fail(error)
                }
                let read: [X64ValueId] = [env, argument, output, lossless]
                let converted: X64BlockId = match node_checked_call(builder, function, current, invalid, get_bigint, read) {
                    case Fine(value): value
                    case Fail(error): return Fail(error)
                }
                let fits: X64ValueId = match builder.load(function, converted, lossless, 0, Mem8) {
                    case Fine(value): value
                    case Fail(error): return Fail(error)
                }
                let next: X64BlockId = match builder.create_block(function) {
                    case Fine(value): value
                    case Fail(error): return Fail(error)
                }
                match builder.terminate(function, converted, BranchIfZero { condition: fits, then_block: invalid, else_block: next }) {
                    case Fine(_): ()
                    case Fail(error): return Fail(error)
                }
                let integer: X64ValueId = match builder.load(function, next, output, 0, Mem64) {
                    case Fine(value): value
                    case Fail(error): return Fail(error)
                }
                inputs.push(integer)
                current = next
            case BorrowedUtf8:
                let ready: X64BlockId = match node_read_utf8(builder, imports.library, function, current, invalid, failure, env, argument, zero, output, inputs) {
                    case Fine(value): value
                    case Fail(error): return Fail(error)
                }
                current = ready
        }
        index = index + 1
    }
    let answer: X64ValueId = match builder.call(function, current, target.function, inputs.to_array()) {
        case Fine(value): value
        case Fail(error): return Fail(error)
    }
    if scoped {
        let status: X64ValueId = match builder.load(function, current, context, 8, Mem64) {
            case Fine(value): value
            case Fail(error): return Fail(error)
        }
        let ok: X64BlockId = match builder.create_block(function) {
            case Fine(value): value
            case Fail(error): return Fail(error)
        }
        let unwind: X64BlockId = match node_unwind_callback(builder, imports.library, function, env, context, output, zero, failure) {
            case Fine(value): value
            case Fail(error): return Fail(error)
        }
        match builder.terminate(function, current, BranchIfZero {condition: status, then_block: ok, else_block: unwind}) {
            case Fine(_): ()
            case Fail(error): return Fail(error)
        }
        current = ok
    }
    let create: [X64ValueId] = [env, answer, output]
    let finish: X64BlockId = match node_checked_call(builder, function, current, failure, imports.create_bigint, create) {
        case Fine(value): value
        case Fail(error): return Fail(error)
    }
    let handle: X64ValueId = match builder.load(function, finish, output, 0, Mem64) {
        case Fine(value): value
        case Fail(error): return Fail(error)
    }
    match builder.terminate(function, finish, ReturnValue { value: handle }) {
        case Fine(_): ()
        case Fail(error): return Fail(error)
    }
    return Fine(function)
}
