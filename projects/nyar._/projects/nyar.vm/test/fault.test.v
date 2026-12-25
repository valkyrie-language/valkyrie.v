namespace nyar.vm;

using nyar.vm;

[test]
micro guest_raise_and_engine_fault_are_separate_channels() {
    let fault: VmFault<i32> = fault_for_stage(Bind, 5)
    match fault.kind {
        case BindingFailed: if fault.detail != 5 { panic("fault detail lost") }
        else: panic("wrong fault kind")
    }
    let guest: VmOutcome<i32, u32, i32, i32> = Guest { step: Raised { cause: 13 } }
    if guest.is_fault() { panic("guest raise treated as engine fault") }
    let engine: VmOutcome<i32, u32, i32, i32> = Fault { fault: fault }
    if !engine.is_fault() { panic("engine fault lost") }
}