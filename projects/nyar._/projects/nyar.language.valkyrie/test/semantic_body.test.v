namespace nyar.language.valkyrie.test;

using nyar.language.valkyrie;
using nyar.language.valkyrie.mir;
using std.types.{Some, None, Fine, Fail};

# Hold the definitions fixed while changing just one use. Changing the source
# parameters instead would also change LoadLocal and could hide a missing edge.
private micro pointer_evidence(mut ids: SemanticIdentities, mut body: MirFunction) -> i64 {
    let mut block: MirBlock = body.blocks⁅0⁆
    let ops: [MirInstruction] = block.instructions
    let original: BodyEvidence = semantic_body(ids, body).unwrap()
    if ops.length() != 6 || original.calls.length() != 0 { return -9 }
    let mut load: MirInstruction = ops⁅5⁆
    load.kind = PointerLoad { pointer: ops⁅1⁆.result }
    block.instructions = [ops⁅0⁆, ops⁅1⁆, ops⁅2⁆, ops⁅3⁆, ops⁅4⁆, load]
    body.blocks = [block]
    if semantic_body(ids, body).unwrap().digest == original.digest { return -10 }
    let mut store: MirInstruction = ops⁅3⁆
    store.kind = PointerStore { pointer: ops⁅1⁆.result, value: ops⁅2⁆.result }
    block.instructions = [ops⁅0⁆, ops⁅1⁆, ops⁅2⁆, store, ops⁅4⁆, ops⁅5⁆]
    body.blocks = [block]
    if semantic_body(ids, body).unwrap().digest == original.digest { return -11 }
    # Read the destination before the store so both values are available.
    block.instructions = [ops⁅0⁆, ops⁅1⁆, ops⁅2⁆, ops⁅4⁆, ops⁅5⁆, ops⁅3⁆]
    body.blocks = [block]
    let copy: BodyEvidence = semantic_body(ids, body).unwrap()
    store.kind = PointerStore { pointer: ops⁅0⁆.result, value: ops⁅5⁆.result }
    block.instructions = [ops⁅0⁆, ops⁅1⁆, ops⁅2⁆, ops⁅4⁆, ops⁅5⁆, store]
    body.blocks = [block]
    if semantic_body(ids, body).unwrap().digest == copy.digest { return -12 }
    let mut src: MirInstruction = ops⁅1⁆
    src.result = body.value_count
    body.value_count = body.value_count + 1 as u32
    load = ops⁅2⁆
    load.kind = PointerLoad { pointer: src.result }
    block.instructions = [ops⁅0⁆, src, load, ops⁅3⁆, ops⁅4⁆, ops⁅5⁆]
    body.blocks = [block]
    if semantic_body(ids, body).unwrap().digest != original.digest { return -15 }
    return 42
}

micro semantic_body_probe() -> i64 {
    let result: ValkyrieCompileResult = valkyrie_run_frontend([ValkyrieSourceUnit {
        package_name: "std", path: "source/main.v", source: r"""namespace std.primitive;
[primitive(integer.signed(64))] structure Word {}
micro first() -> Word { return 41 }
micro other() -> Word { return 42 }
micro call_a() -> Word { return first() }
micro call_b() -> Word { return other() }
micro transfer(dst: ◆Word, src: ◆Word) -> Word {
    dst.◆ = src.◇
    return dst.◇
}
micro empty_pointer() -> ◆Word { return 0 as ◆Word }
""" }])
    if !result.success || result.mir_modules.length() != 1 { return -1 }
    let functions: [MirFunction] = result.mir_modules⁅0⁆.functions
    if functions.length() != 6 { return -2 }
    let checked: ValkyrieVerifiedModules = ValkyrieVerifiedModules {
        origins: result.origins, type_hosts: result.type_hosts, roots: [], module_package_ids: result.module_package_ids,
        mir_modules: result.mir_modules, provider_candidates: result.provider_candidates,
        instances: result.instances, type_applications: result.type_applications
    }
    let mut ids: SemanticIdentities = semantic_identities(checked, ["source/main.v"]).unwrap()
    let pointers: i64 = pointer_evidence(ids, functions⁅4⁆)
    if pointers != 42 { return pointers }
    match functions⁅5⁆.blocks⁅0⁆.instructions⁅0⁆.kind {
        case ConstNullDataPointer: ()
        else: return -13
    }
    if semantic_body(ids, functions⁅5⁆).unwrap().calls.length() != 0 { return -14 }
    let first: BodyEvidence = semantic_body(ids, functions⁅0⁆).unwrap()
    let other: BodyEvidence = semantic_body(ids, functions⁅1⁆).unwrap()
    if first.digest == other.digest { return -3 }
    let left: BodyEvidence = semantic_body(ids, functions⁅2⁆).unwrap()
    let right: BodyEvidence = semantic_body(ids, functions⁅3⁆).unwrap()
    if left.digest == right.digest || left.calls.length() != 1 || right.calls.length() != 1 { return -4 }
    if left.calls⁅0⁆.index != functions⁅0⁆.declaration.index || right.calls⁅0⁆.index != functions⁅1⁆.declaration.index { return -5 }
    let mut changed: MirFunction = functions⁅0⁆
    let mut block: MirBlock = changed.blocks⁅0⁆
    if block.instructions.length() != 1 { return -6 }
    let mut op: MirInstruction = block.instructions⁅0⁆
    op.result = 7
    changed.symbol = "different"
    changed.value_count = 8
    block.instructions = [op]
    block.label = "renamed"
    block.id = MirBlockId { index: 5 }
    block.terminator = Return { value: 7 }
    changed.entry_block = Some(block.id)
    changed.blocks = [block]
    if semantic_body(ids, changed).unwrap().digest != first.digest { return -7 }
    changed.entry_block = None
    match semantic_body(ids, changed) {
        case Fine(_): return -8
        case Fail(_): return 42
    }
}

[test]
micro test_semantic_body() {
    if semantic_body_probe() != 42 { panic("body evidence lost a semantic difference or serialized temporary identities") }
}

[test]
micro test_recursive_pointer_evidence() {
    let source: utf8 = r"""namespace example;
structure Link { next: ◆Link }
structure Other { next: ◆Other }
micro select(a: ◆Link, b: ◆Other) -> ◆Link { return a }
"""
    let result: ValkyrieCompileResult = valkyrie_run_frontend([ValkyrieSourceUnit {
        package_name: "example", path: "source/main.v", source: source
    }])
    if !result.success || result.mir_modules.length() != 1 { panic("failed to check recursive pointer fixture") }
    let checked: ValkyrieVerifiedModules = ValkyrieVerifiedModules {
        origins: result.origins, type_hosts: result.type_hosts, roots: [], module_package_ids: result.module_package_ids,
        mir_modules: result.mir_modules, provider_candidates: result.provider_candidates,
        instances: result.instances, type_applications: result.type_applications
    }
    let mut ids: SemanticIdentities = semantic_identities(checked, ["source/main.v"]).unwrap()
    let body: MirFunction = result.mir_modules⁅0⁆.functions⁅0⁆
    let mut first: SemanticEncoding = SemanticEncoding::new()
    let mut second: SemanticEncoding = SemanticEncoding::new()
    ids.encode_type(first, body.params⁅0⁆.ty)
    ids.encode_type(second, body.params⁅1⁆.ty)
    if first.digest().unwrap() == second.digest().unwrap() { panic("pointee declaration identity was erased") }
    semantic_body(ids, body).unwrap()
}

[test]
micro test_class_reference_and_store_evidence() {
    let source: utf8 = r"""namespace example;
class Counter<T> { left:T, right:T }
class Link { next: Link }
micro pass(value: Link) -> Link { return value }
micro update(mut target: Counter<Link>, value: Link) -> Link {
    target.left = value
    return target.right
}
"""
    let result: ValkyrieCompileResult = valkyrie_run_frontend([ValkyrieSourceUnit {
        package_name: "example", path: "source/main.v", source: source
    }])
    if !result.success || result.mir_modules.length() != 1 { panic("failed to check reference fixture") }
    let checked: ValkyrieVerifiedModules = ValkyrieVerifiedModules {
        origins: result.origins, type_hosts: result.type_hosts, roots: [], module_package_ids: result.module_package_ids,
        mir_modules: result.mir_modules, provider_candidates: result.provider_candidates,
        instances: result.instances, type_applications: result.type_applications
    }
    let mut ids: SemanticIdentities = semantic_identities(checked, ["source/main.v"]).unwrap()
    let functions: [MirFunction] = result.mir_modules⁅0⁆.functions
    semantic_body(ids, functions⁅0⁆).unwrap()
    let mut body: MirFunction = functions⁅1⁆
    let original: BodyEvidence = semantic_body(ids, body).unwrap()
    let mut block: MirBlock = body.blocks⁅0⁆
    let mut i: usize = 0
    while i < block.instructions.length() {
        let mut op: MirInstruction = block.instructions⁅i⁆
        match op.kind {
            case FieldSet {object, field, value}:
                if field.index != 0 { panic("unexpected original field") }
                let mut other = field
                other.index = 1
                op.kind = FieldSet { object: object, field: other, value: value }
                block.instructions⁅i⁆ = op
                body.blocks⁅0⁆ = block
                if semantic_body(ids, body).unwrap().digest == original.digest { panic("field write was not recorded") }
                return
            else: ()
        }
        i = i + 1
    }
    panic("missing field write")
}
