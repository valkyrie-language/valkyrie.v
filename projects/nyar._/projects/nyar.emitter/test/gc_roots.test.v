namespace nyar.emitter.native.runtime;

using nyar.emitter.native.runtime;
using nyar.emitter.native.x64.program;
using nyar.emitter.native.x64.{NativeX64Artifact, native_x64_emit_module};
using nyar.emitter.native.x64.abi.{x64_win64_abi};
using std.types.{Fine, Fail, Some};

[test]
micro test_gc_record_and_element_offsets() -> unit {
    let byte: X64FieldLayout = X64FieldLayout { size: 1, alignment: 1, managed: false }
    let pointer: X64FieldLayout = X64FieldLayout { size: 8, alignment: 8, managed: true }
    let record: X64RecordLayout = x64_layout_record([byte, pointer, pointer]).unwrap()
    let mut element: X64RecordLayout = x64_layout_record([pointer]).unwrap()
    native_object_layout_fact_valid(NativeObjectLayoutFact { object: record, element: Some(element) }).unwrap()
    element.size = 9
    match native_object_layout_fact_valid(NativeObjectLayoutFact { object: record, element: Some(element) }) {
        case Fine(_): panic("unaligned reference stride")
        case Fail(_): ()
    }
    let mut invalid: X64RecordLayout = record
    invalid.reference_offsets = [8 as u32, 8 as u32]
    match x64_reference_map_valid(invalid) {
        case Fine(_): panic("duplicate reference")
        case Fail(_): ()
    }
    invalid.reference_offsets = [16 as u32]
    invalid.offsets = [0 as u32, 8 as u32]
    match x64_reference_map_valid(invalid) {
        case Fine(_): panic("reference to padding")
        case Fail(_): ()
    }
    invalid.reference_offsets = [0xFFFFFFF8 as u32]
    invalid.offsets = [0xFFFFFFF8 as u32]
    match x64_reference_map_valid(invalid) {
        case Fine(_): panic("wrapped offset")
        case Fail(_): ()
    }
}

[test]
micro test_gc_service_uses_target_call() -> unit {
    let mut builder: X64ModuleBuilder = x64_builder()
    let inputs: [X64Scalar] = [I64, I64]
    let params: [X64Scalar] = [I64, I64, I64]
    let caller: X64FunctionId = builder.declare_function(X64Signature { parameters: inputs, returns: Some(I64) })
    let service: X64FunctionId = builder.declare_function(X64Signature { parameters: params, returns: Some(I64) })
    let block: X64BlockId = builder.create_block(caller).unwrap()
    let frame: NativeGcActiveFrame = NativeGcActiveFrame {
        id: NativeGcRootFrameId { value: 42 }, owner: caller,
        handle: builder.parameter(caller, block, 0, I64).unwrap(), capacity: 3
    }
    let payload: X64ValueId = builder.parameter(caller, block, 1, I64).unwrap()
    let mut slot: NativeRootSlotFact = NativeRootSlotFact { frame: frame.id, slot_index: 2, managed: true }
    match native_gc_emit_register_root(builder, service, frame, block, slot, payload) {
        case Fine(_): panic("undefined root service accepted")
        case Fail(_): ()
    }
    let body: X64BlockId = builder.create_block(service).unwrap()
    let status: X64ValueId = builder.parameter(service, body, 1, I64).unwrap()
    builder.terminate(service, body, ReturnValue { value: status }).unwrap()
    slot.frame = NativeGcRootFrameId { value: 17 }
    match native_gc_emit_register_root(builder, service, frame, block, slot, payload) {
        case Fine(_): panic("wrong frame accepted")
        case Fail(_): ()
    }
    slot.frame = frame.id
    match native_gc_emit_register_root(builder, service, frame, body, slot, payload) {
        case Fine(_): panic("call inserted in another function")
        case Fail(_): ()
    }
    slot.managed = false
    match native_gc_emit_register_root(builder, service, frame, block, slot, payload) {
        case Fine(_): panic("non-reference published as a root")
        case Fail(_): ()
    }
    slot.managed = true
    slot.slot_index = 3
    match native_gc_emit_register_root(builder, service, frame, block, slot, payload) {
        case Fine(_): panic("out-of-range slot accepted")
        case Fail(_): ()
    }
    if builder.next_value != 3 { panic("failed root call left instructions") }
    slot.slot_index = 2
    let result: X64ValueId = native_gc_emit_register_root(builder, service, frame, block, slot, payload).unwrap()
    builder.terminate(caller, block, ReturnValue { value: result }).unwrap()
    builder.set_entry(caller).unwrap()
    let module: X64Module = builder.finish().unwrap()
    let artifact: NativeX64Artifact = native_x64_emit_module(module, x64_win64_abi(), module.exports).unwrap()
    if artifact.encoded.fixups.length() != 1 || artifact.imports.length() != 0 { panic("expected one local call") }
}

[test]
micro test_gc_rejects_truncated_service_signature() -> unit {
    let mut builder: X64ModuleBuilder = x64_builder()
    let words: [X64Scalar] = [I64, I64, I64]
    let truncated: [X64Scalar] = [I64, I64, I32]
    let caller: X64FunctionId = builder.declare_function(X64Signature { parameters: words, returns: Some(I64) })
    let bad_input: X64FunctionId = builder.declare_function(X64Signature { parameters: truncated, returns: Some(I64) })
    let bad_output: X64FunctionId = builder.declare_function(X64Signature { parameters: words, returns: Some(Bool) })
    let block: X64BlockId = builder.create_block(caller).unwrap()
    let frame: NativeGcActiveFrame = NativeGcActiveFrame {
        id: NativeGcRootFrameId { value: 1 }, owner: caller,
        handle: builder.parameter(caller, block, 0, I64).unwrap(), capacity: 1
    }
    let payload: X64ValueId = builder.parameter(caller, block, 1, I64).unwrap()
    let slot: NativeRootSlotFact = NativeRootSlotFact { frame: frame.id, slot_index: 0, managed: true }
    builder.create_block(bad_input).unwrap()
    builder.create_block(bad_output).unwrap()
    match native_gc_emit_register_root(builder, bad_input, frame, block, slot, payload) {
        case Fine(_): panic("truncated payload accepted")
        case Fail(_): ()
    }
    match native_gc_emit_register_root(builder, bad_output, frame, block, slot, payload) {
        case Fine(_): panic("ambiguous status accepted")
        case Fail(_): ()
    }
    if builder.next_value != 2 { panic("bad ABI mutated the caller") }
}
