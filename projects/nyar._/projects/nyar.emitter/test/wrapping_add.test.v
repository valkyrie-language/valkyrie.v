namespace nyar.emitter.native.x64.program;

using nyar.emitter.native.x64.program;
using nyar.emitter.native.x64.{NativeX64Artifact, native_x64_emit_module};
using nyar.emitter.native.x64.abi.{x64_win64_abi, x64_sysv_abi};
using std.types.{Some, Fine, Fail};

[test]
micro test_wrapping_add_rejects_before_emission() -> unit {
    let mut builder: X64ModuleBuilder = x64_builder()
    let inputs: [X64Scalar] = [I64, I64]
    let function: X64FunctionId = builder.declare_function(X64Signature { parameters: inputs, returns: Some(I64) })
    let block: X64BlockId = builder.create_block(function).unwrap()
    let a: X64ValueId = builder.parameter(function, block, 0, I64).unwrap()
    let b: X64ValueId = builder.parameter(function, block, 1, I64).unwrap()
    let before: u32 = builder.next_value
    match builder.wrapping_add(function, block, a, b, 0) {
        case Fine(_): panic("zero width accepted")
        case Fail(_): ()
    }
    match builder.wrapping_add(function, block, a, b, 65) {
        case Fine(_): panic("multiword addition silently truncated")
        case Fail(_): ()
    }
    match builder.wrapping_add(function, block, a, X64ValueId { value: before }, 24) {
        case Fine(_): panic("undefined operand accepted")
        case Fail(_): ()
    }
    if builder.next_value != before || builder.functions⁅0⁆.blocks⁅0⁆.instructions.length() != 2 {
        panic("failed addition changed the target block")
    }
}

[test]
micro test_wrapping_add_emits_without_runtime_helpers() -> unit {
    let widths: [usize] = [1, 3, 24, 63, 64]
    let mut i: usize = 0
    while i < widths.length() {
        let mut builder: X64ModuleBuilder = x64_builder()
        let inputs: [X64Scalar] = [I64, I64]
        let function: X64FunctionId = builder.declare_function(X64Signature { parameters: inputs, returns: Some(I64) })
        let block: X64BlockId = builder.create_block(function).unwrap()
        let a: X64ValueId = builder.parameter(function, block, 0, I64).unwrap()
        let b: X64ValueId = builder.parameter(function, block, 1, I64).unwrap()
        let sum: X64ValueId = builder.wrapping_add(function, block, a, b, widths⁅i⁆).unwrap()
        builder.terminate(function, block, ReturnValue { value: sum }).unwrap()
        builder.set_entry(function).unwrap()
        let module: X64Module = builder.finish().unwrap()
        let win: NativeX64Artifact = native_x64_emit_module(module, x64_win64_abi(), module.exports).unwrap()
        let sysv: NativeX64Artifact = native_x64_emit_module(module, x64_sysv_abi(), module.exports).unwrap()
        if win.encoded.text.length() == 0 || sysv.encoded.text.length() == 0 { panic("missing x64 code") }
        if win.imports.length() != 0 || sysv.imports.length() != 0 { panic("unexpected arithmetic import") }
        if win.encoded.fixups.length() != 0 || sysv.encoded.fixups.length() != 0 { panic("unexpected arithmetic dependency") }
        i = i + 1
    }
}
