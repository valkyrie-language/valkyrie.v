namespace nyar.emitter.native.runtime;

using nyar.emitter.native.runtime;
using nyar.emitter.native.x64.program;
using std.types.{Result, Fine, Fail};

structure NativeGcActiveFrame {
    id: NativeGcRootFrameId
    owner: X64FunctionId
    handle: X64ValueId
    capacity: u32
}

# A bound local function is the only service identity. The normal x64 call
# emitter assigns its label in the same domain as every other function.
# The projection decides where to publish roots and how to branch on status.
micro native_gc_emit_register_root(
    mut builder: X64ModuleBuilder,
    service: X64FunctionId,
    frame: NativeGcActiveFrame,
    block: X64BlockId,
    slot: NativeRootSlotFact,
    payload: X64ValueId
) -> Result<X64ValueId, utf8> {
    if !slot.managed || frame.id.value == 0 || frame.id.value != slot.frame.value || slot.slot_index >= frame.capacity {
        return Fail("invalid root frame or slot")
    }
    if frame.handle.value >= builder.next_value || payload.value >= builder.next_value {
        return Fail("unknown root call operand")
    }
    let position: i32 = x64_builder_function_index(builder, service)
    if position < 0 || builder.block_count(service) == 0 || service.value == frame.owner.value {
        return Fail("missing root service definition")
    }
    let signature: X64Signature = builder.functions⁅position as usize⁆.signature
    if signature.parameters.length() != 3 { return Fail("invalid root service arity") }
    if signature.returns.is_none() { return Fail("missing root status carrier") }
    match signature.returns.unwrap() {
        case I64: ()
        else: return Fail("invalid root status carrier")
    }
    let mut i: usize = 0
    while i < signature.parameters.length() {
        match signature.parameters⁅i⁆ {
            case I64: ()
            else: return Fail("invalid root argument carrier")
        }
        i = i + 1
    }
    let index: X64ValueId = match builder.integer_constant(frame.owner, block, slot.slot_index as i64) {
        case Fine(value): value
        case Fail(error): return Fail(error)
    }
    let arguments: [X64ValueId] = [frame.handle, index, payload]
    return builder.call(frame.owner, block, service, arguments)
}
