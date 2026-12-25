namespace nyar.vm.jvm;

using nyar.vm.jvm;
using std.collection.{ArrayList};
using std.types.{Result, Fine, Fail, Option, Some, None};

micro test_public_flags() -> JvmAccessFlags {
    return JvmAccessFlags { is_public: true, is_final: false, is_static: false, is_abstract: false, is_synthetic: false }
}

micro test_method_signature() -> JvmMethodSignature {
    return JvmMethodSignature { name: JvmMethodNameId { value: 10 }, descriptor: JvmDescriptorId { value: 20 } }
}

micro test_method(owner: JvmClassKey) -> JvmMethodDef {
    return JvmMethodDef {
        id: JvmMethodId { value: 1 },
        owner: owner,
        signature: test_method_signature(),
        flags: test_public_flags(),
        declared_interface: false,
        max_locals: 2,
        max_stack: 2,
    }
}

micro test_field(owner: JvmClassKey) -> JvmFieldDef {
    return JvmFieldDef {
        id: JvmFieldId { value: 9 },
        owner: owner,
        signature: JvmFieldSignature { name: JvmMethodNameId { value: 11 }, descriptor: JvmDescriptorId { value: 21 } },
        flags: test_public_flags(),
        static_slot: 0,
    }
}

micro test_class(owner: JvmClassKey) -> JvmClassDef {
    let mut methods: ArrayList<JvmMethodDef> = ArrayList::new(1)
    methods.push(test_method(owner))
    let mut fields: ArrayList<JvmFieldDef> = ArrayList::new(1)
    fields.push(test_field(owner))
    return JvmClassDef {
        key: owner,
        superclass: None,
        interfaces: [],
        flags: test_public_flags(),
        methods: methods.to_array(),
        fields: fields.to_array(),
    }
}

[test]
micro method_and_field_lookup_match_signature() {
    let owner: JvmClassKey = JvmClassKey { loader: JvmDefiningLoaderId { value: 1 }, name: JvmBinaryNameId { value: 2 } }
    let def: JvmClassDef = test_class(owner)

    let found: Option<JvmMethodDef> = jvm_find_method(def, test_method_signature())
    if found.is_none() { panic("declared method not found") }

    let missing: JvmMethodSignature = JvmMethodSignature { name: JvmMethodNameId { value: 33 }, descriptor: JvmDescriptorId { value: 20 } }
    if jvm_find_method(def, missing).is_some() { panic("unmatched signature resolved") }

    let field_sig: JvmFieldSignature = JvmFieldSignature { name: JvmMethodNameId { value: 11 }, descriptor: JvmDescriptorId { value: 21 } }
    if jvm_find_field(def, field_sig).is_none() { panic("declared field not found") }
}

[test]
micro method_body_limits_are_verified() {
    let owner: JvmClassKey = JvmClassKey { loader: JvmDefiningLoaderId { value: 1 }, name: JvmBinaryNameId { value: 2 } }
    let method: JvmMethodDef = test_method(owner)

    match jvm_verify_method_body(method, true, 2, 2) {
        case Fine(_): ()
        case Fail(_): panic("within limits should verify")
    }
    match jvm_verify_method_body(method, true, 3, 2) {
        case Fail(error):
            match error.kind {
                case LocalSlotOutOfRange: ()
                else: panic("wrong local slot error")
            }
        case Fine(_): panic("local slot overflow accepted")
    }
    match jvm_verify_method_body(method, true, 2, 3) {
        case Fail(error):
            match error.kind {
                case StackSlotOutOfRange: ()
                else: panic("wrong stack slot error")
            }
        case Fine(_): panic("stack slot overflow accepted")
    }
    match jvm_verify_method_body(method, false, 0, 0) {
        case Fail(error):
            match error.kind {
                case MethodBodyMissing: ()
                else: panic("wrong body missing error")
            }
        case Fine(_): panic("missing body accepted")
    }
}

[test]
micro superclass_self_reference_is_a_cycle() {
    let owner: JvmClassKey = JvmClassKey { loader: JvmDefiningLoaderId { value: 1 }, name: JvmBinaryNameId { value: 2 } }
    let methods: ArrayList<JvmMethodDef> = ArrayList::new(0)
    let fields: ArrayList<JvmFieldDef> = ArrayList::new(0)
    let cyclic: JvmClassDef = JvmClassDef {
        key: owner,
        superclass: Some(owner),
        interfaces: [],
        flags: test_public_flags(),
        methods: methods.to_array(),
        fields: fields.to_array(),
    }
    match jvm_verify_superclass(cyclic) {
        case Fail(error):
            match error.kind {
                case SuperclassCycle: ()
                else: panic("wrong cycle error")
            }
        case Fine(_): panic("self superclass accepted")
    }
}
