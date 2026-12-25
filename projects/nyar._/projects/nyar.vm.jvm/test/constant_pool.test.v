namespace nyar.vm.jvm;

using nyar.vm.jvm;
using std.types.{Result, Fine, Fail, Option, Some, None};

micro cp_owner() -> JvmClassKey {
    return JvmClassKey { loader: JvmDefiningLoaderId { value: 1 }, name: JvmBinaryNameId { value: 2 } }
}

micro cp_public_flags() -> JvmAccessFlags {
    return JvmAccessFlags { is_public: true, is_final: false, is_static: false, is_abstract: false, is_synthetic: false }
}

micro cp_field_def(owner: JvmClassKey, descriptor: JvmDescriptorId) -> JvmFieldDef {
    return JvmFieldDef {
        id: JvmFieldId { value: 9 },
        owner: owner,
        signature: JvmFieldSignature { name: JvmMethodNameId { value: 11 }, descriptor: descriptor },
        flags: cp_public_flags(),
        static_slot: 0,
    }
}

micro cp_method_def(owner: JvmClassKey, descriptor: JvmDescriptorId, declared_interface: bool) -> JvmMethodDef {
    return JvmMethodDef {
        id: JvmMethodId { value: 3 },
        owner: owner,
        signature: JvmMethodSignature { name: JvmMethodNameId { value: 12 }, descriptor: descriptor },
        flags: cp_public_flags(),
        declared_interface: declared_interface,
        max_locals: 1,
        max_stack: 1,
    }
}

micro cp_sample_pool() -> JvmConstantPool {
    let mut pool: JvmConstantPool = JvmConstantPool::new()
    let owner: JvmClassKey = cp_owner()
    pool.push(ClassEntry { name: JvmBinaryNameId { value: 2 }, defining_loader: JvmDefiningLoaderId { value: 1 } })
    pool.push(FieldEntry { owner: owner, name: JvmMethodNameId { value: 11 }, descriptor: JvmDescriptorId { value: 21 } })
    pool.push(MethodEntry { owner: owner, name: JvmMethodNameId { value: 12 }, descriptor: JvmDescriptorId { value: 22 }, declared_interface: false })
    return pool
}

[test]
micro class_ref_checks_loader_and_bounds() {
    let pool: JvmConstantPool = cp_sample_pool()
    let loader: JvmDefiningLoaderId = JvmDefiningLoaderId { value: 1 }

    match jvm_resolve_class_ref(pool, JvmCpIndex { value: 1 }, loader) {
        case Fine(key):
            if !jvm_same_class(key, cp_owner()) { panic("resolved class identity lost") }
        case Fail(_): panic("class ref should resolve")
    }
    match jvm_resolve_class_ref(pool, JvmCpIndex { value: 0 }, loader) {
        case Fail(CpIndexOutOfRange): ()
        else: panic("index zero must be out of range")
    }
    match jvm_resolve_class_ref(pool, JvmCpIndex { value: 9 }, loader) {
        case Fail(CpIndexOutOfRange): ()
        else: panic("index beyond pool must be out of range")
    }
    match jvm_resolve_class_ref(pool, JvmCpIndex { value: 1 }, JvmDefiningLoaderId { value: 9 }) {
        case Fail(ClassOwnerLoaderMismatch): ()
        else: panic("different defining loader must mismatch")
    }
    match jvm_resolve_class_ref(pool, JvmCpIndex { value: 2 }, loader) {
        case Fail(CpEntryNotReference): ()
        else: panic("field entry cannot resolve as class")
    }
}

[test]
micro field_ref_checks_preconditions_and_signature() {
    let pool: JvmConstantPool = cp_sample_pool()
    let owner: JvmClassKey = cp_owner()
    let index: JvmCpIndex = JvmCpIndex { value: 2 }

    match jvm_resolve_field_ref(pool, index, None, true) {
        case Fail(MemberNotFound): ()
        else: panic("missing member must be MemberNotFound")
    }
    match jvm_resolve_field_ref(pool, index, Some(cp_field_def(owner, JvmDescriptorId { value: 21 })), false) {
        case Fail(ClassNotInitialized): ()
        else: panic("uninitialized target class must be rejected")
    }
    let wrong: JvmFieldDef = cp_field_def(owner, JvmDescriptorId { value: 77 })
    match jvm_resolve_field_ref(pool, index, Some(wrong), true) {
        case Fail(NameDescriptorMismatch): ()
        else: panic("descriptor mismatch must be classified")
    }
    let matched: JvmFieldDef = cp_field_def(owner, JvmDescriptorId { value: 21 })
    match jvm_resolve_field_ref(pool, index, Some(matched), true) {
        case Fine(resolved):
            if resolved.field.value != 9 { panic("resolved field identity lost") }
        case Fail(_): panic("matching field should resolve")
    }
    match jvm_resolve_field_ref(pool, JvmCpIndex { value: 1 }, None, true) {
        case Fail(CpEntryNotReference): ()
        else: panic("class entry cannot resolve as field")
    }
}

[test]
micro method_ref_checks_interface_kind() {
    let pool: JvmConstantPool = cp_sample_pool()
    let owner: JvmClassKey = cp_owner()
    let index: JvmCpIndex = JvmCpIndex { value: 3 }

    match jvm_resolve_method_ref(pool, index, None, true) {
        case Fail(MemberNotFound): ()
        else: panic("missing method must be MemberNotFound")
    }
    let iface: JvmMethodDef = cp_method_def(owner, JvmDescriptorId { value: 22 }, true)
    match jvm_resolve_method_ref(pool, index, Some(iface), true) {
        case Fail(InterfaceMethodMismatch): ()
        else: panic("interface kind mismatch must be classified")
    }
    let matched: JvmMethodDef = cp_method_def(owner, JvmDescriptorId { value: 22 }, false)
    match jvm_resolve_method_ref(pool, index, Some(matched), true) {
        case Fine(resolved):
            if resolved.method.value != 3 { panic("resolved method identity lost") }
        case Fail(_): panic("matching method should resolve")
    }
    match jvm_resolve_method_ref(pool, JvmCpIndex { value: 2 }, None, true) {
        case Fail(CpEntryNotReference): ()
        else: panic("field entry cannot resolve as method")
    }
}
