namespace nyar.emitter.native.x64;

using nyar.emitter.native.x64;
using nyar.emitter.native.x64.program;
using nyar.emitter.native.x64.abi.{x64_win64_abi};
using nyar.emitter.native.link.{native_pe_link_executable, native_pe_link_dll};
using std.types.{Some, Result};

# 案例 A：完全没有 Valkyrie 参与的 Native 发射闭环。
# 用受检构造接口直接构造五参数函数、比较分支、跨调用存活值，并完成 x64 发射与 PE 链接。

micro native_x64_test_u16(bytes: [u8], offset: usize) -> u16 {
    return (bytes⁅offset⁆ as u16) | ((bytes⁅offset + 1⁆ as u16) << 8)
}

micro native_x64_test_executable(module: X64Module) -> Result<[u8], utf8> {
    let artifact: NativeX64Artifact = match native_x64_emit_module(module, x64_win64_abi(), module.exports) {
        case Fine(value):
            value
        case Fail(error):
            return Fail(error)
    }
    return native_pe_link_executable(artifact)
}

micro native_x64_test_dll(module: X64Module, module_name: utf8) -> Result<[u8], utf8> {
    let artifact: NativeX64Artifact = match native_x64_emit_module(module, x64_win64_abi(), module.exports) {
        case Fine(value):
            value
        case Fail(error):
            return Fail(error)
    }
    return native_pe_link_dll(artifact, module_name)
}

[test]
micro test_native_x64_builds_five_argument_branching_module_without_language_types() -> unit {
    let mut builder: X64ModuleBuilder = x64_builder()
    let add_two_parameters: [X64Scalar] = [I64, I64]
    let add_two: X64FunctionId = builder.declare_function(X64Signature {
        parameters: add_two_parameters,
        returns: Some(I64)
    })
    let add_block: X64BlockId = match builder.create_block(add_two) {
        case Fine(block):
            block
        case Fail(error):
            panic("加法函数基本块创建失败")
    }
    let add_a: X64ValueId = match builder.parameter(add_two, add_block, 0 as u32, I64) {
        case Fine(value):
            value
        case Fail(error):
            panic("加法参数 a 创建失败")
    }
    let add_b: X64ValueId = match builder.parameter(add_two, add_block, 1 as u32, I64) {
        case Fine(value):
            value
        case Fail(error):
            panic("加法参数 b 创建失败")
    }
    let sum: X64ValueId = match builder.integer_binary(
        add_two, add_block, Add, I64, add_a, add_b, Wrap) {
        case Fine(value):
            value
        case Fail(error):
            panic("加法运算创建失败")
    }
    match builder.terminate(add_two, add_block, ReturnValue { value: sum }) {
        case Fine(_):
            ()
        case Fail(error):
            panic("加法函数返回终结失败")
    }

    let target_parameters: [X64Scalar] = [I64, I64, I64, I64, I64]
    let target: X64FunctionId = builder.declare_function(X64Signature {
        parameters: target_parameters,
        returns: Some(I64)
    })
    let entry_block: X64BlockId = match builder.create_block(target) {
        case Fine(block):
            block
        case Fail(error):
            panic("五参数函数入口块创建失败")
    }
    let then_block: X64BlockId = match builder.create_block(target) {
        case Fine(block):
            block
        case Fail(error):
            panic("五参数函数 then 块创建失败")
    }
    let else_block: X64BlockId = match builder.create_block(target) {
        case Fine(block):
            block
        case Fail(error):
            panic("五参数函数 else 块创建失败")
    }
    let param0: X64ValueId = match builder.parameter(target, entry_block, 0 as u32, I64) {
        case Fine(value):
            value
        case Fail(error):
            panic("五参数 param0 创建失败")
    }
    let param1: X64ValueId = match builder.parameter(target, entry_block, 1 as u32, I64) {
        case Fine(value):
            value
        case Fail(error):
            panic("五参数 param1 创建失败")
    }
    let param2: X64ValueId = match builder.parameter(target, entry_block, 2 as u32, I64) {
        case Fine(value):
            value
        case Fail(error):
            panic("五参数 param2 创建失败")
    }
    let param3: X64ValueId = match builder.parameter(target, entry_block, 3 as u32, I64) {
        case Fine(value):
            value
        case Fail(error):
            panic("五参数 param3 创建失败")
    }
    let param4: X64ValueId = match builder.parameter(target, entry_block, 4 as u32, I64) {
        case Fine(value):
            value
        case Fail(error):
            panic("五参数 param4 创建失败")
    }
    let condition: X64ValueId = match builder.compare(
        target, entry_block, LessSigned, I64, param0, param1) {
        case Fine(value):
            value
        case Fail(error):
            panic("比较创建失败")
    }
    match builder.terminate(target, entry_block, BranchIfZero {
        condition: condition,
        then_block: then_block,
        else_block: else_block
    }) {
        case Fine(_):
            ()
        case Fail(error):
            panic("分支终结失败")
    }

    let then_call_arguments: [X64ValueId] = [param0, param4]
    let then_call: X64ValueId = match builder.call(target, then_block, add_two, then_call_arguments) {
        case Fine(value):
            value
        case Fail(error):
            panic("then 调用创建失败")
    }
    let then_sum: X64ValueId = match builder.integer_binary(
        target, then_block, Add, I64, then_call, param3, Wrap) {
        case Fine(value):
            value
        case Fail(error):
            panic("then 加法创建失败")
    }
    match builder.terminate(target, then_block, ReturnValue { value: then_sum }) {
        case Fine(_):
            ()
        case Fail(error):
            panic("then 返回终结失败")
    }

    let else_call_arguments: [X64ValueId] = [param1, param3]
    let else_call: X64ValueId = match builder.call(target, else_block, add_two, else_call_arguments) {
        case Fine(value):
            value
        case Fail(error):
            panic("else 调用创建失败")
    }
    let else_diff: X64ValueId = match builder.integer_binary(
        target, else_block, Subtract, I64, else_call, param4, Wrap) {
        case Fine(value):
            value
        case Fail(error):
            panic("else 减法创建失败")
    }
    match builder.terminate(target, else_block, ReturnValue { value: else_diff }) {
        case Fine(_):
            ()
        case Fail(error):
            panic("else 返回终结失败")
    }

    let entry_parameters: [X64Scalar] = []
    let entry: X64FunctionId = builder.declare_function(X64Signature {
        parameters: entry_parameters,
        returns: Some(I64)
    })
    let entry_code: X64BlockId = match builder.create_block(entry) {
        case Fine(block):
            block
        case Fail(error):
            panic("入口块创建失败")
    }
    let c0: X64ValueId = match builder.integer_constant(entry, entry_code, 10) {
        case Fine(value):
            value
        case Fail(error):
            panic("常量 c0 创建失败")
    }
    let c1: X64ValueId = match builder.integer_constant(entry, entry_code, 3) {
        case Fine(value):
            value
        case Fail(error):
            panic("常量 c1 创建失败")
    }
    let c2: X64ValueId = match builder.integer_constant(entry, entry_code, 7) {
        case Fine(value):
            value
        case Fail(error):
            panic("常量 c2 创建失败")
    }
    let c3: X64ValueId = match builder.integer_constant(entry, entry_code, 2) {
        case Fine(value):
            value
        case Fail(error):
            panic("常量 c3 创建失败")
    }
    let c4: X64ValueId = match builder.integer_constant(entry, entry_code, 5) {
        case Fine(value):
            value
        case Fail(error):
            panic("常量 c4 创建失败")
    }
    let entry_result_arguments: [X64ValueId] = [c0, c1, c2, c3, c4]
    let entry_result: X64ValueId = match builder.call(entry, entry_code, target, entry_result_arguments) {
        case Fine(value):
            value
        case Fail(error):
            panic("入口调用目标失败")
    }
    match builder.terminate(entry, entry_code, ReturnValue { value: entry_result }) {
        case Fine(_):
            ()
        case Fail(error):
            panic("入口返回终结失败")
    }
    match builder.set_entry(entry) {
        case Fine(_):
            ()
        case Fail(error):
            panic("入口设置失败")
    }
    let module: X64Module = match builder.finish() {
        case Fine(value):
            value
        case Fail(error):
            panic("Native 模块构造失败")
    }
    match native_x64_test_executable(module) {
        case Fine(bytes):
            if bytes.length() < 512 {
                panic("PE 制品字节数异常")
            }
            if native_x64_test_u16(bytes, 0) != 0x5A4D {
                panic("PE DOS 魔数不符")
            }
        case Fail(error):
            panic("无语言依赖 Native 模块应成功发射")
    }
}

[test]
micro test_native_x64_builds_bitwise_unary_and_shift_module() -> unit {
    let mut builder: X64ModuleBuilder = x64_builder()
    let function_id_parameters: [X64Scalar] = [I64, I64]
    let function_id: X64FunctionId = builder.declare_function(X64Signature {
        parameters: function_id_parameters,
        returns: Some(I64)
    })
    let block: X64BlockId = match builder.create_block(function_id) {
        case Fine(value):
            value
        case Fail(error):
            panic("位运算函数块创建失败")
    }
    let a: X64ValueId = match builder.parameter(function_id, block, 0 as u32, I64) {
        case Fine(value):
            value
        case Fail(error):
            panic("位运算参数 a 创建失败")
    }
    let b: X64ValueId = match builder.parameter(function_id, block, 1 as u32, I64) {
        case Fine(value):
            value
        case Fail(error):
            panic("位运算参数 b 创建失败")
    }
    let inverted: X64ValueId = match builder.integer_unary(function_id, block, BitNot, I64, a) {
        case Fine(value):
            value
        case Fail(error):
            panic("一元取反创建失败")
    }
    let masked: X64ValueId = match builder.integer_binary(
        function_id, block, BitAnd, I64, inverted, b, Wrap) {
        case Fine(value):
            value
        case Fail(error):
            panic("位与创建失败")
    }
    let shift: X64ValueId = match builder.integer_constant(function_id, block, 1) {
        case Fine(value):
            value
        case Fail(error):
            panic("移位常量创建失败")
    }
    let shifted: X64ValueId = match builder.integer_binary(
        function_id, block, ShiftLeft, I64, masked, shift, Wrap) {
        case Fine(value):
            value
        case Fail(error):
            panic("左移创建失败")
    }
    match builder.terminate(function_id, block, ReturnValue { value: shifted }) {
        case Fine(_):
            ()
        case Fail(error):
            panic("位运算函数返回失败")
    }
    match builder.set_entry(function_id) {
        case Fine(_):
            ()
        case Fail(error):
            panic("位运算入口设置失败")
    }
    match builder.export_function(function_id, "bitops") {
        case Fine(_):
            ()
        case Fail(error):
            panic("位运算导出失败")
    }
    let module: X64Module = match builder.finish() {
        case Fine(value):
            value
        case Fail(error):
            panic("位运算 Native 模块构造失败")
    }
    match native_x64_test_executable(module) {
        case Fine(bytes):
            if bytes.length() < 512 || native_x64_test_u16(bytes, 0) != 0x5A4D {
                panic("位运算模块 PE 制品异常")
            }
        case Fail(error):
            panic("位运算 Native 模块应成功发射")
    }
    match native_x64_test_dll(module, "bitops.dll") {
        case Fine(bytes):
            if bytes.length() < 512 || native_x64_test_u16(bytes, 0) != 0x5A4D {
                panic("位运算模块 DLL 制品异常")
            }
        case Fail(error):
            panic("位运算 Native 模块应成功导出 DLL")
    }
}

[test]
micro test_native_x64_builds_import_and_readonly_data_module() -> unit {
    let mut builder: X64ModuleBuilder = x64_builder()
    let import_id: X64ImportId = match builder.declare_import("kernel32.dll", "GetProcessHeap") {
        case Fine(value):
            value
        case Fail(error):
            panic("外部导入声明失败")
    }
    let data_id: X64DataId = builder.declare_data([1 as u8, 2 as u8, 3 as u8, 4 as u8])
    let function_id_parameters: [X64Scalar] = []
    let function_id: X64FunctionId = builder.declare_function(X64Signature {
        parameters: function_id_parameters,
        returns: Some(I64)
    })
    let block: X64BlockId = match builder.create_block(function_id) {
        case Fine(value):
            value
        case Fail(error):
            panic("导入数据模块块创建失败")
    }
    let address: X64ValueId = match builder.address_of_data(function_id, block, data_id, 1 as u32) {
        case Fine(value):
            value
        case Fail(error):
            panic("数据地址构造失败")
    }
    let imported_arguments: [X64ValueId] = []
    let imported: X64ValueId = match builder.call_import(function_id, block, import_id, imported_arguments) {
        case Fine(value):
            value
        case Fail(error):
            panic("外部导入调用构造失败")
    }
    match builder.terminate(function_id, block, ReturnValue { value: imported }) {
        case Fine(_):
            ()
        case Fail(error):
            panic("导入数据模块返回失败")
    }
    match builder.set_entry(function_id) {
        case Fine(_):
            ()
        case Fail(error):
            panic("导入数据模块入口设置失败")
    }
    let module: X64Module = match builder.finish() {
        case Fine(value):
            value
        case Fail(error):
            panic("导入数据模块构造失败")
    }
    match native_x64_test_executable(module) {
        case Fine(bytes):
            if bytes.length() < 512 || native_x64_test_u16(bytes, 0) != 0x5A4D {
                panic("导入数据模块 PE 制品异常")
            }
        case Fail(error):
            panic("导入数据 Native 模块应成功发射")
    }
}
