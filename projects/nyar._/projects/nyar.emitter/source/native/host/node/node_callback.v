namespace nyar.emitter.native.host.node;

using nyar.emitter.native.host.node;
using nyar.emitter.native.x64.program;
using std.collection.{ArrayList};
using std.types.{Some, Result, Fine, Fail};

# N-API 状态码只有低 32 位有定义。每个非零返回值先进入异常路径再返回空句柄。
micro node_checked_call(
    mut builder: X64ModuleBuilder, function: X64FunctionId, block: X64BlockId,
    failure: X64BlockId, symbol: X64ImportId, arguments: [X64ValueId]
) -> Result<X64BlockId, utf8> {
    let raw: X64ValueId = match builder.call_import(function, block, symbol, arguments) {
        case Fine(value): value
        case Fail(error): return Fail(error)
    }
    let status: X64ValueId = match builder.integer_cast(function, block, raw, I64, I32, Truncate) {
        case Fine(value): value
        case Fail(error): return Fail(error)
    }
    let next: X64BlockId = match builder.create_block(function) {
        case Fine(value): value
        case Fail(error): return Fail(error)
    }
    match builder.terminate(function, block, BranchIfZero { condition: status, then_block: next, else_block: failure }) {
        case Fine(_): ()
        case Fail(error): return Fail(error)
    }
    return Fine(next)
}

micro node_text_data(mut builder: X64ModuleBuilder, text: utf8) -> X64DataId {
    let raw: [u8] = text.bytes()
    let mut bytes: ArrayList<u8> = ArrayList::new(raw.length() + 1)
    let mut index: usize = 0
    while index < raw.length() {
        bytes.push(raw⁅index⁆)
        index = index + 1
    }
    bytes.push(0 as u8)
    return builder.declare_data(bytes.to_array())
}

micro node_error_block(
    mut builder: X64ModuleBuilder, function: X64FunctionId, env: X64ValueId,
    zero: X64ValueId, symbol: X64ImportId, message: utf8
) -> Result<X64BlockId, utf8> {
    let failure: X64BlockId = match builder.create_block(function) {
        case Fine(value): value
        case Fail(error): return Fail(error)
    }
    let text: X64DataId = node_text_data(builder, message)
    let address: X64ValueId = match builder.address_of_data(function, failure, text, 0) {
        case Fine(value): value
        case Fail(error): return Fail(error)
    }
    let arguments: [X64ValueId] = [env, zero, address]
    match builder.call_import(function, failure, symbol, arguments) {
        case Fine(_): ()
        case Fail(error): return Fail(error)
    }
    match builder.terminate(function, failure, ReturnValue { value: zero }) {
        case Fine(_): ()
        case Fail(error): return Fail(error)
    }
    return Fine(failure)
}

micro node_callback_function(mut builder: X64ModuleBuilder) -> X64FunctionId {
    let parameters: [X64Scalar] = [I64, I64]
    return builder.declare_function(X64Signature { parameters: parameters, returns: Some(I64) })
}
