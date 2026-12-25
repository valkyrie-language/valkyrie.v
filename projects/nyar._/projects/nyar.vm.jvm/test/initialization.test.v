namespace nyar.vm.jvm;

using nyar.vm.jvm;

[test]
micro initialization_is_scoped_to_defining_loader() {
    let name: JvmBinaryNameId = JvmBinaryNameId { value: 4 }
    let a: JvmClassKey = JvmClassKey { loader: JvmDefiningLoaderId { value: 1 }, name: name }
    let b: JvmClassKey = JvmClassKey { loader: JvmDefiningLoaderId { value: 2 }, name: name }
    if jvm_same_class(a, b) { panic("different definitions") }
    let thread: JvmThreadId = JvmThreadId { value: 1 }
    let state: JvmInitialization = Initializing { owner: thread }
    match jvm_active_use(state, thread) {
        case ContinueUse: ()
        else: panic("recursive initialization")
    }
    match jvm_active_use(state, JvmThreadId { value: 2 }) {
        case WaitForOwner: ()
        else: panic("observed partial initialization")
    }
}
