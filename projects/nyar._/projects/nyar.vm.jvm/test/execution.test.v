namespace nyar.vm.jvm;

using nyar.vm.jvm;
using std.collection.{ArrayList};
using std.types.{Result, Fine, Fail, Option, Some, None};

micro exec_public_flags(is_static: bool) -> JvmAccessFlags {
    return JvmAccessFlags { is_public: true, is_final: false, is_static: is_static, is_abstract: false, is_synthetic: false }
}

micro exec_method(flags: JvmAccessFlags) -> JvmMethodDef {
    let owner: JvmClassKey = JvmClassKey { loader: JvmDefiningLoaderId { value: 1 }, name: JvmBinaryNameId { value: 2 } }
    return JvmMethodDef {
        id: JvmMethodId { value: 3 },
        owner: owner,
        signature: JvmMethodSignature { name: JvmMethodNameId { value: 10 }, descriptor: JvmDescriptorId { value: 20 } },
        flags: flags,
        declared_interface: false,
        max_locals: 2,
        max_stack: 2,
    }
}

micro exec_signature() -> JvmMethodSignature {
    return JvmMethodSignature { name: JvmMethodNameId { value: 10 }, descriptor: JvmDescriptorId { value: 20 } }
}

[test]
micro frame_respects_local_and_stack_bounds() {
    let mut frame: JvmFrame = JvmFrame::new(JvmMethodId { value: 1 }, 2, 2)

    match frame.local_set(0, Int64 { value: 5 }) {
        case Fine(_): ()
        case Fail(_): panic("local set in range failed")
    }
    match frame.local_get(0) {
        case Fine(value):
            match value {
                case Int64 { value }: if value != 5 { panic("local value lost") }
                else: panic("local value type mismatch")
            }
        case Fail(_): panic("local get in range failed")
    }
    match frame.local_set(2, Void) {
        case Fail(LocalSlotOutOfRange): ()
        else: panic("local slot out of range accepted")
    }

    match frame.push(Int64 { value: 1 }) {
        case Fine(_): ()
        case Fail(_): panic("first push failed")
    }
    match frame.push(Int64 { value: 2 }) {
        case Fine(_): ()
        case Fail(_): panic("second push failed")
    }
    match frame.push(Int64 { value: 3 }) {
        case Fail(StackOverflow): ()
        else: panic("stack overflow accepted")
    }
    if frame.depth() != 2 { panic("stack depth wrong") }
    match frame.pop() {
        case Fine(_): ()
        case Fail(_): panic("first pop failed")
    }
    match frame.pop() {
        case Fine(_): ()
        case Fail(_): panic("second pop failed")
    }
    match frame.pop() {
        case Fail(StackUnderflow): ()
        else: panic("stack underflow accepted")
    }
}

[test]
micro call_permission_checks_class_method_and_access() {
    let method: JvmMethodDef = exec_method(exec_public_flags(false))
    let signature: JvmMethodSignature = exec_signature()

    match jvm_check_call(Some(method), signature, Initialized, false) {
        case Allowed: ()
        case Rejected { reason }: panic("allowed call rejected")
    }
    match jvm_check_call(Some(method), signature, Linked, false) {
        case Rejected { reason: ClassNotInitialized }: ()
        else: panic("linked class must reject call")
    }
    match jvm_check_call(None, signature, Initialized, false) {
        case Rejected { reason: MethodNotFound }: ()
        else: panic("missing method must reject")
    }
    let other: JvmMethodSignature = JvmMethodSignature { name: JvmMethodNameId { value: 33 }, descriptor: JvmDescriptorId { value: 20 } }
    match jvm_check_call(Some(method), other, Initialized, false) {
        case Rejected { reason: SignatureMismatch }: ()
        else: panic("signature mismatch must reject")
    }
    match jvm_check_call(Some(method), signature, Initialized, true) {
        case Rejected { reason: MethodNotStatic }: ()
        else: panic("static/instance mismatch must reject")
    }
    let private_method: JvmMethodDef = exec_method(JvmAccessFlags { is_public: false, is_final: false, is_static: false, is_abstract: false, is_synthetic: false })
    match jvm_check_call(Some(private_method), signature, Initialized, false) {
        case Rejected { reason: IllegalAccess }: ()
        else: panic("non-public method must reject")
    }
}

[test]
micro exception_handler_dispatch_matches_range_and_type() {
    let exc: JvmClassKey = JvmClassKey { loader: JvmDefiningLoaderId { value: 1 }, name: JvmBinaryNameId { value: 9 } }
    let other: JvmClassKey = JvmClassKey { loader: JvmDefiningLoaderId { value: 1 }, name: JvmBinaryNameId { value: 10 } }

    let mut handlers: ArrayList<JvmExceptionHandler> = ArrayList::new(2)
    handlers.push(JvmExceptionHandler { start: 0, end: 10, handler_pc: 20, catch_type: None })
    handlers.push(JvmExceptionHandler { start: 10, end: 20, handler_pc: 30, catch_type: Some(exc) })
    let table: [JvmExceptionHandler] = handlers.to_array()

    match jvm_find_handler(table, 5, exc) {
        case Some(pc): if pc != 20 { panic("any-catch handler pc lost") }
        case None: panic("any-catch handler not found")
    }
    match jvm_find_handler(table, 12, exc) {
        case Some(pc): if pc != 30 { panic("typed handler pc lost") }
        case None: panic("typed handler not found")
    }
    match jvm_find_handler(table, 12, other) {
        case None: ()
        else: panic("wrong exception type matched a typed handler")
    }
    match jvm_find_handler(table, 25, exc) {
        case None: ()
        else: panic("outside-range handler matched")
    }
}
