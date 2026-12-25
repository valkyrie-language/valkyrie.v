namespace nyar.vm.jvm;

using nyar.vm.jvm;
using std.collection.{ArrayList};
using std.types.{Result, Fine, Fail, Option, Some, None};

micro loader_flags() -> JvmAccessFlags {
    return JvmAccessFlags { is_public: true, is_final: false, is_static: false, is_abstract: false, is_synthetic: false }
}

micro loader_def(key: JvmClassKey) -> JvmClassDef {
    let methods: ArrayList<JvmMethodDef> = ArrayList::new(0)
    let fields: ArrayList<JvmFieldDef> = ArrayList::new(0)
    return JvmClassDef {
        key: key,
        superclass: None,
        interfaces: [],
        flags: loader_flags(),
        methods: methods.to_array(),
        fields: fields.to_array(),
    }
}

micro empty_proof() -> JvmVerifyProof {
    return JvmVerifyProof { method_count: 0, field_count: 0, errors: [] }
}

micro bad_proof() -> JvmVerifyProof {
    let mut errors: ArrayList<JvmVerifyError> = ArrayList::new(1)
    errors.push(JvmVerifyError { kind: MethodBodyMissing, member: None, detail: 0 })
    return JvmVerifyProof { method_count: 0, field_count: 0, errors: errors.to_array() }
}

[test]
micro same_name_different_defining_loader_isolated() {
    let mut repo: JvmClassRepository = JvmClassRepository::new()
    let name: JvmBinaryNameId = JvmBinaryNameId { value: 2 }
    let first: JvmClassKey = JvmClassKey { loader: JvmDefiningLoaderId { value: 1 }, name: name }
    let second: JvmClassKey = JvmClassKey { loader: JvmDefiningLoaderId { value: 2 }, name: name }

    match repo.define(loader_def(first), empty_proof()) {
        case Fine(_): ()
        case Fail(_): panic("first define failed")
    }
    match repo.define(loader_def(second), empty_proof()) {
        case Fine(_): ()
        case Fail(_): panic("second isolated define failed")
    }
    if repo.length() != 2 { panic("isolated classes must both be published") }
    if repo.lookup(first).is_none() || repo.lookup(second).is_none() { panic("isolated lookup lost") }
}

[test]
micro duplicate_definition_is_rejected_and_not_overwritten() {
    let mut repo: JvmClassRepository = JvmClassRepository::new()
    let key: JvmClassKey = JvmClassKey { loader: JvmDefiningLoaderId { value: 1 }, name: JvmBinaryNameId { value: 2 } }

    match repo.define(loader_def(key), empty_proof()) {
        case Fine(_): ()
        case Fail(_): panic("first define failed")
    }
    match repo.define(loader_def(key), empty_proof()) {
        case Fail(DuplicateDefinition): ()
        else: panic("duplicate define must be rejected")
    }
    if repo.length() != 1 { panic("duplicate define published a half entry") }
}

[test]
micro verify_rejected_class_is_not_published() {
    let mut repo: JvmClassRepository = JvmClassRepository::new()
    let key: JvmClassKey = JvmClassKey { loader: JvmDefiningLoaderId { value: 1 }, name: JvmBinaryNameId { value: 2 } }

    match repo.define(loader_def(key), bad_proof()) {
        case Fail(VerifyRejected): ()
        else: panic("bad proof must be rejected")
    }
    if repo.length() != 0 { panic("rejected verify left a half-published entry") }
}

micro loader_decode_ok(input: u8) -> Result<u16, i32> {
    return Fine(input as u16)
}

micro loader_verify_ok(data: u16) -> Result<JvmClassDef, i32> {
    let key: JvmClassKey = JvmClassKey { loader: JvmDefiningLoaderId { value: 1 }, name: JvmBinaryNameId { value: 2 } }
    return Fine(loader_def(key))
}

micro loader_prepare_ok(def: JvmClassDef) -> Result<JvmVerifyProof, i32> {
    return Fine(empty_proof())
}

micro loader_verify_fail(data: u16) -> Result<JvmClassDef, i32> {
    return Fail(7)
}

[test]
micro publish_runs_chain_and_stages_failure_without_half_entry() {
    let mut repo: JvmClassRepository = JvmClassRepository::new()
    let ok_pipeline: JvmLoadPipeline<u8, u16, i32> = JvmLoadPipeline {
        decode: micro(input: u8) -> Result<u16, i32> { return loader_decode_ok(input) },
        verify: micro(data: u16) -> Result<JvmClassDef, i32> { return loader_verify_ok(data) },
        prepare: micro(def: JvmClassDef) -> Result<JvmVerifyProof, i32> { return loader_prepare_ok(def) },
    }
    match ok_pipeline.publish(repo, 1 as u8) {
        case Fine(_): ()
        case Fail(_): panic("ok chain should publish")
    }
    if repo.length() != 1 { panic("successful publish must register one class") }

    let mut empty_repo: JvmClassRepository = JvmClassRepository::new()
    let fail_pipeline: JvmLoadPipeline<u8, u16, i32> = JvmLoadPipeline {
        decode: micro(input: u8) -> Result<u16, i32> { return loader_decode_ok(input) },
        verify: micro(data: u16) -> Result<JvmClassDef, i32> { return loader_verify_fail(data) },
        prepare: micro(def: JvmClassDef) -> Result<JvmVerifyProof, i32> { return loader_prepare_ok(def) },
    }
    match fail_pipeline.publish(empty_repo, 2 as u8) {
        case Fail(failure):
            match failure.stage {
                case Verify:
                    if failure.cause != 7 { panic("stage cause lost") }
                else: panic("failure must be attributed to Verify stage")
            }
        case Fine(_): panic("failing verify must not publish")
    }
    if empty_repo.length() != 0 { panic("failed chain left a half-published entry") }
}
