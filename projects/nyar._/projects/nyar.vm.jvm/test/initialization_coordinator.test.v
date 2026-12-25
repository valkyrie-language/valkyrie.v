namespace nyar.vm.jvm;

using nyar.vm.jvm;
using std.types.{Result, Fine, Fail, Option, Some, None};

micro coordinator_sample_key() -> JvmClassKey {
    return JvmClassKey { loader: JvmDefiningLoaderId { value: 7 }, name: JvmBinaryNameId { value: 3 } }
}

[test]
micro coordinator_recursive_owner_continues_and_waiter_rechecks() {
    let mut coordinator: JvmInitializationCoordinator = JvmInitializationCoordinator::new()
    let key: JvmClassKey = coordinator_sample_key()
    let t1: JvmThreadId = JvmThreadId { value: 1 }
    let t2: JvmThreadId = JvmThreadId { value: 2 }

    match coordinator.action(key, t1) {
        case ClaimInitialization: ()
        else: panic("fresh class must offer claim")
    }
    match coordinator.claim(key, t1) {
        case Fine(_): ()
        case Fail(_): panic("owner claim failed")
    }
    match coordinator.action(key, t2) {
        case WaitForOwner: ()
        else: panic("other thread must wait for owner")
    }
    match coordinator.claim(key, t2) {
        case Fail(AlreadyOwned): ()
        else: panic("second claim must be rejected while owner initializes")
    }
    match coordinator.complete(key) {
        case Fine(_): ()
        case Fail(_): panic("complete failed")
    }
    match coordinator.action(key, t2) {
        case ContinueUse: ()
        else: panic("woken waiter must recheck and continue use")
    }
}

[test]
micro failed_class_state_is_permanent_and_keeps_first_cause() {
    let mut coordinator: JvmInitializationCoordinator = JvmInitializationCoordinator::new()
    let key: JvmClassKey = coordinator_sample_key()
    let t1: JvmThreadId = JvmThreadId { value: 5 }

    match coordinator.claim(key, t1) {
        case Fine(_): ()
        case Fail(_): panic("claim before failure failed")
    }
    coordinator.fail(key, 11)

    match coordinator.action(key, t1) {
        case RejectFailedClass: ()
        else: panic("failed class must be rejected")
    }
    match coordinator.claim(key, t1) {
        case Fail(FailedClass): ()
        else: panic("failed class cannot be re-claimed")
    }

    coordinator.fail(key, 42)
    match coordinator.failure_of(key) {
        case Some(cause):
            if cause != 11 { panic("first failure cause was overwritten") }
            else: ()
        case None: panic("failure cause lost")
    }
    match coordinator.complete(key) {
        case Fail(FailedClass): ()
        else: panic("failed class cannot complete")
    }
}

[test]
micro superclass_must_be_initialized_before_self() {
    let ready: bool = jvm_superclass_initialized(Initialized)
    if !ready { panic("initialized superclass should be ready") }
    let pending: bool = jvm_superclass_initialized(Linked)
    if pending { panic("linked superclass must block self initialization") }
    let failed: bool = jvm_superclass_initialized(Erroneous)
    if failed { panic("erroneous superclass must block self initialization") }
}
