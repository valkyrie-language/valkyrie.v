namespace nyar.emitter.native.host.node;

using nyar.emitter.native.host.node;
using nyar.emitter.native.x64.program;
using std.collection.{ArrayList};
using std.types.{Result, Fine, Fail};

# The callback's implicit handle scope roots this unexposed ArrayBuffer across
# all subsequent argument conversions and the synchronous call. No V object is
# fabricated. Neither the pointer nor its owner can escape through the i64 ABI.
micro node_read_utf8(
    mut builder: X64ModuleBuilder, library: utf8, function: X64FunctionId,
    start: X64BlockId, invalid: X64BlockId, failure: X64BlockId, env: X64ValueId,
    argument: X64ValueId, zero: X64ValueId, output: X64ValueId, mut inputs: ArrayList<X64ValueId>
) -> Result<X64BlockId, utf8> {
    let read: X64ImportId = match builder.declare_import(library, "napi_get_value_string_utf8") {
        case Fine(value): value
        case Fail(error): return Fail(error)
    }
    let allocate: X64ImportId = match builder.declare_import(library, "napi_create_arraybuffer") {
        case Fine(value): value
        case Fail(error): return Fail(error)
    }
    let measure: [X64ValueId] = [env, argument, zero, zero, output]
    let measured: X64BlockId = match node_checked_call(builder, function, start, invalid, read, measure) {
        case Fine(value): value
        case Fail(error): return Fail(error)
    }
    let length: X64ValueId = match builder.load(function, measured, output, 0, Mem64) {
        case Fine(value): value
        case Fail(error): return Fail(error)
    }
    let one: X64ValueId = match builder.integer_constant(function, measured, 1) {
        case Fine(value): value
        case Fail(error): return Fail(error)
    }
    let capacity: X64ValueId = match builder.integer_binary(function, measured, Add, I64, length, one, Wrap) {
        case Fine(value): value
        case Fail(error): return Fail(error)
    }
    let reserve: X64BlockId = match builder.create_block(function) {
        case Fine(value): value
        case Fail(error): return Fail(error)
    }
    match builder.terminate(function, measured, BranchIfZero { condition: capacity, then_block: failure, else_block: reserve }) {
        case Fine(_): ()
        case Fail(error): return Fail(error)
    }
    let owner: X64ValueId = match builder.stack_area(function, reserve, 1) {
        case Fine(value): value
        case Fail(error): return Fail(error)
    }
    let create: [X64ValueId] = [env, capacity, output, owner]
    let allocated: X64BlockId = match node_checked_call(builder, function, reserve, failure, allocate, create) {
        case Fine(value): value
        case Fail(error): return Fail(error)
    }
    let data: X64ValueId = match builder.load(function, allocated, output, 0, Mem64) {
        case Fine(value): value
        case Fail(error): return Fail(error)
    }
    let copy: [X64ValueId] = [env, argument, data, capacity, output]
    let copied: X64BlockId = match node_checked_call(builder, function, allocated, failure, read, copy) {
        case Fine(value): value
        case Fail(error): return Fail(error)
    }
    let actual: X64ValueId = match builder.load(function, copied, output, 0, Mem64) {
        case Fine(value): value
        case Fail(error): return Fail(error)
    }
    let complete: X64ValueId = match builder.compare(function, copied, Equal, I64, length, actual) {
        case Fine(value): value
        case Fail(error): return Fail(error)
    }
    let ready: X64BlockId = match builder.create_block(function) {
        case Fine(value): value
        case Fail(error): return Fail(error)
    }
    match builder.terminate(function, copied, BranchIfZero { condition: complete, then_block: failure, else_block: ready }) {
        case Fine(_): ()
        case Fail(error): return Fail(error)
    }
    inputs.push(data)
    inputs.push(actual)
    return Fine(ready)
}
