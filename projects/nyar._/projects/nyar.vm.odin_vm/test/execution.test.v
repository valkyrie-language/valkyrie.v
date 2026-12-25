namespace nyar.vm.odin_vm;

using nyar.vm.odin_vm;
using nyar.vm.{VmStep, VmOutcome, VmFaultKind};
using std.types.{Result, Fine, Fail, Option, Some, None};

micro test_description() -> OdinModuleDescription {
    let entry: OdinFunctionDescriptor = OdinFunctionDescriptor {
        index: 0, arity: 1, locals: 2, root_slots: [0], entry: true, raise_edge: None
    }
    let other: OdinFunctionDescriptor = OdinFunctionDescriptor {
        index: 1, arity: 0, locals: 1, root_slots: [], entry: false, raise_edge: None
    }
    return OdinModuleDescription {
        functions: [entry, other], entries: [OdinFunctionIndex { value: 0 }], imports: [], globals: 2
    }
}

micro exec_test_image() -> OdinModuleImage {
    return OdinModuleImage { description: test_description(), globals: 2, slots: [] }
}

micro test_open(id: u64) -> OdinInstance {
    let context: OdinInstanceContext = OdinInstanceContext {
        instance_id: OdinInstanceId { value: id }, requested_globals: 1, requested_tasks: 1
    }
    match odin_open_instance(exec_test_image(), context) {
        case Fine(instance): instance
        case Fail(error): panic("open failed")
    }
}

[test]
micro check_entry_accepts_owned_entry() {
    let instance: OdinInstance = test_open(7)
    let entry: OdinEntry = OdinEntry { instance: instance.id, function: OdinFunctionIndex { value: 0 } }
    match odin_check_entry(test_description(), instance, entry) {
        case Fine(frame):
            if frame.locals != 2 { panic("lost locals") }
            if frame.entry.function.value != 0 { panic("entry lost") }
        case Fail(error): panic("valid entry rejected")
    }
}

[test]
micro check_entry_rejects_foreign_instance() {
    let owner: OdinInstance = test_open(7)
    let other: OdinInstance = test_open(8)
    let entry: OdinEntry = OdinEntry { instance: owner.id, function: OdinFunctionIndex { value: 0 } }
    match odin_check_entry(test_description(), other, entry) {
        case Fail(error):
            match error {
                case InstanceIdentityMismatch: ()
                else: panic("wrong rejection")
            }
        case Fine(frame): panic("foreign entry accepted")
    }
}

[test]
micro check_entry_rejects_out_of_range_and_non_entry() {
    let instance: OdinInstance = test_open(7)
    let out_of_range: OdinEntry = OdinEntry { instance: instance.id, function: OdinFunctionIndex { value: 9 } }
    match odin_check_entry(test_description(), instance, out_of_range) {
        case Fail(error):
            match error {
                case FunctionOutOfRange: ()
                else: panic("wrong rejection")
            }
        case Fine(frame): panic("out-of-range function accepted")
    }
    let non_entry: OdinEntry = OdinEntry { instance: instance.id, function: OdinFunctionIndex { value: 1 } }
    match odin_check_entry(test_description(), instance, non_entry) {
        case Fail(error):
            match error {
                case EntryNotMarked: ()
                else: panic("wrong rejection")
            }
        case Fine(frame): panic("non-entry accepted")
    }
}

class CountingState {
    count: usize
}

micro count_step(current: CountingState) -> VmStep<i64, u32, i32> {
    current.count = current.count + 1
    if current.count == 2 { return Returned { result: 42 } }
    return Advanced
}

[test]
micro interpreter_runs_budget_and_returns() {
    let state: CountingState = CountingState { count: 0 }
    let runner: OdinInterpreter<CountingState, i64, u32, i32> = OdinInterpreter {
        step: micro(current: CountingState) -> VmStep<i64, u32, i32> { return count_step(current) }
    }
    match runner.run(state, 1) {
        case BudgetReached: if state.count != 1 { panic("bad budget") }
        else: panic("early stop")
    }
    match runner.run(state, 8) {
        case Stopped { outcome }:
            match outcome {
                case Returned { result }: if result != 42 { panic("bad result") }
                else: panic("wrong stop")
            }
        else: panic("expected stop")
    }
}

class SuspendedState {
    count: usize
}

micro suspend_step(state: SuspendedState) -> VmStep<i64, SuspendedState, i32> {
    state.count = state.count + 1
    return Suspended { suspension: state }
}

[test]
micro interpreter_reports_suspension() {
    let state: SuspendedState = SuspendedState { count: 0 }
    let runner: OdinInterpreter<SuspendedState, i64, SuspendedState, i32> = OdinInterpreter {
        step: micro(current: SuspendedState) -> VmStep<i64, SuspendedState, i32> { return suspend_step(current) }
    }
    match runner.run(state, 4) {
        case Stopped { outcome }:
            match outcome {
                case Suspended { suspension }: if suspension.count != 1 { panic("suspension replayed") }
                else: panic("expected suspension")
            }
        else: panic("expected stop")
    }
}

[test]
micro guest_raise_and_engine_fault_are_separate_channels() {
    let guest: VmOutcome<i64, u32, i32, i32> = odin_guest(Raised { cause: 3 })
    if guest.is_fault() { panic("guest raise treated as engine fault") }
    let engine: VmOutcome<i64, u32, i32, i32> = odin_engine_fault(VerificationFailed, 1)
    if !engine.is_fault() { panic("engine fault lost") }
}

[test]
micro checkpoint_detects_reentry_rewrite() {
    let mut state: OdinExecutionState = OdinExecutionState::new(OdinInstanceId { value: 7 }, 1)
    let entry: OdinEntry = OdinEntry { instance: OdinInstanceId { value: 7 }, function: OdinFunctionIndex { value: 0 } }
    let frame: OdinFrame = OdinFrame { entry: entry, locals: 2, roots: [] }
    state.push_frame(frame)
    let checkpoint: OdinCheckpoint = state.snapshot()
    state.push_frame(frame)
    if odin_checkpoint_valid(state, checkpoint) { panic("reentry rewrote frame depth") }
}

[test]
micro host_reentry_contract_is_declared_per_import() {
    let contract: OdinImport = OdinImport {
        capability: OdinCapabilityId { value: 1 },
        signature: OdinSignatureId { value: 2 },
        may_allocate: false,
        may_suspend: false,
        may_reenter: false,
        may_retain: false
    }
    if odin_host_allows_reentry(contract) { panic("non-reentrant host allowed reentry") }
}
