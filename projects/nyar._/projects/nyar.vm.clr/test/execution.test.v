namespace nyar.vm.clr;

using nyar.vm.clr;
using nyar.vm.{VmStep, VmOutcome, VmFault, VmFaultKind};
using std.types.{Result, Fine, Fail};

micro sample_key(module: u64) -> ClrMethodKey {
    return ClrMethodKey {
        context: ClrLoadContextId { value: 1 },
        module: ClrModuleId { value: module },
        definition: ClrMethodRow { value: 1 },
        arguments: ClrGenericContextId { value: 4 }
    }
}

micro sample_frame() -> ClrFrame {
    return ClrFrame {
        method: sample_key(1),
        locals: [],
        stack: ClrEvalStack::new(2)
    }
}

[test]
micro eval_stack_enforces_depth_bounds() {
    let mut stack: ClrEvalStack = ClrEvalStack::new(2)
    match stack.push(Primitive { bits: 1 }) {
        case Fine(_): ()
        case Fail(_): panic("first push rejected")
    }
    match stack.push(Primitive { bits: 2 }) {
        case Fine(_): ()
        case Fail(_): panic("second push rejected")
    }
    match stack.push(Primitive { bits: 3 }) {
        case Fine(_): panic("stack overflow accepted")
        case Fail(reason):
            match reason {
                case StackOverflow: ()
                else: panic("wrong overflow rejection")
            }
    }
    match stack.pop() {
        case Fine(_): ()
        case Fail(_): panic("first pop rejected")
    }
    match stack.pop() {
        case Fine(_): ()
        case Fail(_): panic("second pop rejected")
    }
    match stack.pop() {
        case Fine(_): panic("stack underflow accepted")
        case Fail(reason):
            match reason {
                case StackUnderflow: ()
                else: panic("wrong underflow rejection")
            }
    }
}

[test]
micro call_check_gates_before_method_body() {
    let key: ClrMethodKey = sample_key(1)
    match clr_check_call(key, false, true, true, true) {
        case Fine(_): panic("inactive instance accepted")
        case Fail(reason):
            match reason {
                case InstanceInactive: ()
                else: panic("wrong rejection")
            }
    }
    match clr_check_call(key, true, false, true, true) {
        case Fine(_): panic("invalid closure accepted")
        case Fail(reason):
            match reason {
                case ClosureInvalid: ()
                else: panic("wrong rejection")
            }
    }
    match clr_check_call(key, true, true, false, true) {
        case Fine(_): panic("signature mismatch accepted")
        case Fail(reason):
            match reason {
                case SignatureMismatch: ()
                else: panic("wrong rejection")
            }
    }
    match clr_check_call(key, true, true, true, false) {
        case Fine(_): panic("uninitialized instance accepted")
        case Fail(reason):
            match reason {
                case NotInitialized: ()
                else: panic("wrong rejection")
            }
    }
    match clr_check_call(key, true, true, true, true) {
        case Fine(permission): if !clr_same_method(permission.method, key) { panic("permission lost") }
        case Fail(_): panic("valid call rejected")
    }
}

micro step_return(frame: ClrFrame) -> VmStep<ClrValue, u32, i32> {
    return Returned { result: Primitive { bits: 1 } }
}

micro step_raise(frame: ClrFrame) -> VmStep<ClrValue, u32, i32> {
    return Raised { cause: 9 }
}

[test]
micro guest_raise_and_engine_fault_are_separate() {
    let frame: ClrFrame = sample_frame()
    let permission: ClrCallPermission = ClrCallPermission { method: frame.method }
    let invoker: ClrInvoker<u32, i32> = ClrInvoker {
        step: micro(frame: ClrFrame) -> VmStep<ClrValue, u32, i32> { return step_raise(frame) }
    }
    match invoker.invoke(frame, permission) {
        case Fault { fault }: panic("guest raise became engine fault")
        case Guest { step }:
            match step {
                case Raised { cause }: if cause != 9 { panic("raise cause lost") }
                else: panic("raise swallowed as return")
            }
    }
    let other: ClrCallPermission = ClrCallPermission { method: sample_key(2) }
    match invoker.invoke(frame, other) {
        case Fault { fault }:
            match fault.kind {
                case InvalidInstanceState: ()
                else: panic("wrong fault kind")
            }
        else: panic("permission mismatch not faulted")
    }
}

[test]
micro handle_after_unload_is_not_alive() {
    let mut registry: ClrLoadRegistry = ClrLoadRegistry::new(ClrLoadContextId { value: 1 })
    let method: ClrMethodDefRow = ClrMethodDefRow {
        token: ClrToken { table: MethodDef, row: 1 },
        arity: 0,
        signature: ClrSignatureId { value: 3 },
        declaring_type: ClrToken { table: TypeDef, row: 1 }
    }
    let table: ClrMemberTable = ClrMemberTable { types: [], methods: [method], fields: [] }
    let description: ClrModuleDescription = ClrModuleDescription {
        token: ClrToken { table: Module, row: 1 },
        assembly: ClrSignatureId { value: 2 },
        type_count: 0,
        method_count: 1,
        field_count: 0
    }
    let scope: ClrModuleScope = registry.load_and_validate(description, table).unwrap()
    let key: ClrMethodKey = clr_method_key(scope, ClrMethodRow { value: 1 }, ClrGenericContextId { value: 4 }).unwrap()
    if !clr_handle_alive(registry, key) { panic("loaded handle reported dead") }
    registry.unload_module(scope.module)
    if clr_handle_alive(registry, key) { panic("unloaded handle alive") }
}
