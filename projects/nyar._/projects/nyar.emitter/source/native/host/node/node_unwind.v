namespace nyar.emitter.native.host.node;

using nyar.emitter.native.host.node;
using nyar.emitter.native.x64.program;
using std.types.{Result, Fine, Fail};

# Convert an uncaught length-delimited UTF-8 payload only at the host boundary.
# The callback handle scope still retains the bytes after internal unwinding.
micro node_unwind_callback(mut builder: X64ModuleBuilder, library: utf8, function: X64FunctionId,
    env: X64ValueId, context: X64ValueId, output: X64ValueId, zero: X64ValueId, failure: X64BlockId
) -> Result<X64BlockId, utf8> {
    let entry: X64BlockId = match builder.create_block(function) {
        case Fine(value): value
        case Fail(error): return Fail(error)
    }
    let data: X64ValueId = match builder.load(function, entry, context, 16, Mem64) {
        case Fine(value): value
        case Fail(error): return Fail(error)
    }
    let length: X64ValueId = match builder.load(function, entry, context, 24, Mem64) {
        case Fine(value): value
        case Fail(error): return Fail(error)
    }
    let convert: X64BlockId = match builder.create_block(function) {
        case Fine(value): value
        case Fail(error): return Fail(error)
    }
    match builder.terminate(function, entry, BranchIfZero {condition: data, then_block: failure, else_block: convert}) {
        case Fine(_): ()
        case Fail(error): return Fail(error)
    }
    let create: X64ImportId = match builder.declare_import(library, "napi_create_string_utf8") {
        case Fine(value): value
        case Fail(error): return Fail(error)
    }
    let make_error: X64ImportId = match builder.declare_import(library, "napi_create_error") {
        case Fine(value): value
        case Fail(error): return Fail(error)
    }
    let signal: X64ImportId = match builder.declare_import(library, "napi_throw") {
        case Fine(value): value
        case Fail(error): return Fail(error)
    }
    let ready: X64BlockId = match node_checked_call(builder, function, convert, failure, create, [env, data, length, output]) {
        case Fine(value): value
        case Fail(error): return Fail(error)
    }
    let message: X64ValueId = match builder.load(function, ready, output, 0, Mem64) {
        case Fine(value): value
        case Fail(error): return Fail(error)
    }
    let send: X64BlockId = match node_checked_call(builder, function, ready, failure, make_error, [env, zero, message, output]) {
        case Fine(value): value
        case Fail(error): return Fail(error)
    }
    let exception: X64ValueId = match builder.load(function, send, output, 0, Mem64) {
        case Fine(value): value
        case Fail(error): return Fail(error)
    }
    let done: X64BlockId = match node_checked_call(builder, function, send, failure, signal, [env, exception]) {
        case Fine(value): value
        case Fail(error): return Fail(error)
    }
    match builder.terminate(function, done, ReturnValue {value: zero}) {
        case Fine(_): return Fine(entry)
        case Fail(error): return Fail(error)
    }
}
