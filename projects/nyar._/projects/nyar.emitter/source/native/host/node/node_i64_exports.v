namespace nyar.emitter.native.host.node;

using nyar.emitter.native.host.node;
using nyar.emitter.native.x64.program;
using std.types.{Result, Fine, Fail};

# BorrowedUtf8 展开为 data 和 byte_length 两个目标字，只在同步回调内可用。
enums NodeParameter {
    SignedBigInt
    BorrowedUtf8
}

micro node_parameter_words(parameter: NodeParameter) -> usize {
    match parameter {
        case SignedBigInt: return 1
        case BorrowedUtf8: return 2
    }
}

# name 已是宿主公开名，不参与源码查找。function 必须属于当前目标模块。
structure NodeExport {
    name: utf8
    function: X64FunctionId
    parameters: [NodeParameter]
}

micro node_valid_c_string(text: utf8) -> bool {
    let bytes: [u8] = text.bytes()
    let mut index: usize = 0
    while index < bytes.length() {
        if bytes⁅index⁆ == 0 { return false }
        index = index + 1
    }
    return index != 0
}

micro node_validate_exports(builder: X64ModuleBuilder, exports: [NodeExport], scoped: bool) -> Result<bool, utf8> {
    if exports.length() == 0 || builder.has_entry || builder.exports.length() != 0 {
        return Fail("Node 模块需要宿主导出列表且不能已有入口或原生导出")
    }
    let mut index: usize = 0
    while index < exports.length() {
        let target: NodeExport = exports⁅index⁆
        if !node_valid_c_string(target.name) {
            return Fail("Node 导出名必须非空且不含 NUL")
        }
        let mut previous: usize = 0
        while previous < index {
            if exports⁅previous⁆.name == target.name { return Fail("Node 宿主公开名重复") }
            previous = previous + 1
        }
        let position: i32 = x64_builder_function_index(builder, target.function)
        if position < 0 || builder.block_count(target.function) == 0 {
            return Fail("Node 导出缺少目标函数定义")
        }
        let signature: X64Signature = builder.functions⁅position as usize⁆.signature
        let mut logical: usize = 0
        let mut words: usize = 0
        if scoped { words = 2 }
        while logical < target.parameters.length() {
            words = words + node_parameter_words(target.parameters⁅logical⁆)
            logical = logical + 1
        }
        if words != signature.parameters.length() || words > 268435455 {
            return Fail("Node 参数个数与签名不符或参数区偏移溢出")
        }
        if signature.returns.is_none() { return Fail("Node BigInt export has no result") }
        match signature.returns.unwrap() {
            case I64: ()
            case _: return Fail("Node BigInt 返回槽必须为 I64")
        }
        let mut param: usize = 0
        while param < words {
            match signature.parameters⁅param⁆ {
                case I64: ()
                case _: return Fail("Node 参数槽必须为 I64")
            }
            param = param + 1
        }
        index = index + 1
    }
    return Fine(true)
}

micro node_wrap_exports(
    mut builder: X64ModuleBuilder, exports: [NodeExport], runtime_library: utf8, scoped: bool
) -> Result<bool, utf8> {
    if !node_valid_c_string(runtime_library) { return Fail("Node 宿主导入库名无效") }
    match node_validate_exports(builder, exports, scoped) {
        case Fine(_): ()
        case Fail(error): return Fail(error)
    }
    let imports: NodeCallbackImports = match node_callback_imports(builder, runtime_library) {
        case Fine(value): value
        case Fail(error): return Fail(error)
    }
    let function: X64FunctionId = node_callback_function(builder)
    let start: X64BlockId = match builder.create_block(function) {
        case Fine(value): value
        case Fail(error): return Fail(error)
    }
    let env: X64ValueId = match builder.parameter(function, start, 0, I64) {
        case Fine(value): value
        case Fail(error): return Fail(error)
    }
    let object: X64ValueId = match builder.parameter(function, start, 1, I64) {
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
    let failure: X64BlockId = match node_error_block(builder, function, env, zero, imports.throw_error, "Node-API module registration failed") {
        case Fine(value): value
        case Fail(error): return Fail(error)
    }
    let mut current: X64BlockId = start
    let mut index: usize = 0
    while index < exports.length() {
        let target: NodeExport = exports⁅index⁆
        let callback: X64FunctionId = match node_export_callback(builder, imports, target, scoped) {
            case Fine(value): value
            case Fail(error): return Fail(error)
        }
        let address: X64ValueId = match builder.address_of_function(function, current, callback) {
            case Fine(value): value
            case Fail(error): return Fail(error)
        }
        let data: X64DataId = node_text_data(builder, target.name)
        let name: X64ValueId = match builder.address_of_data(function, current, data, 0) {
            case Fine(value): value
            case Fail(error): return Fail(error)
        }
        let length: X64ValueId = match builder.integer_constant(function, current, target.name.bytes().length() as i64) {
            case Fine(value): value
            case Fail(error): return Fail(error)
        }
        let create: [X64ValueId] = [env, name, length, address, zero, output]
        let created: X64BlockId = match node_checked_call(builder, function, current, failure, imports.create_function, create) {
            case Fine(value): value
            case Fail(error): return Fail(error)
        }
        let handle: X64ValueId = match builder.load(function, created, output, 0, Mem64) {
            case Fine(value): value
            case Fail(error): return Fail(error)
        }
        let assign: [X64ValueId] = [env, object, name, handle]
        let assigned: X64BlockId = match node_checked_call(builder, function, created, failure, imports.set_property, assign) {
            case Fine(value): value
            case Fail(error): return Fail(error)
        }
        current = assigned
        index = index + 1
    }
    match builder.terminate(function, current, ReturnValue { value: object }) {
        case Fine(_): ()
        case Fail(error): return Fail(error)
    }
    match builder.export_function(function, "napi_register_module_v1") {
        case Fine(_): ()
        case Fail(error): return Fail(error)
    }
    return builder.set_entry(function)
}
