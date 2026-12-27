namespace nyar.language.valkyrie.test;

using nyar.language.valkyrie;
using nyar.language.valkyrie.mir;
using std.types.{Some, None, Fine, Fail};

micro semantic_body_probe() -> i64 {
    let result: ValkyrieCompileResult = valkyrie_run_frontend([ValkyrieSourceUnit {
        package_name: "sample", path: "source/main.v", source: r"""namespace sample;
[primitive(integer.signed(64))] structure Word {}
micro first() -> Word { return 41 }
micro other() -> Word { return 42 }
micro call_a() -> Word { return first() }
micro call_b() -> Word { return other() }
""" }])
    if !result.success || result.mir_modules.length() != 1 { return -1 }
    let functions: [MirFunction] = result.mir_modules⁅0⁆.functions
    if functions.length() != 4 { return -2 }
    let checked: ValkyrieVerifiedModules = ValkyrieVerifiedModules {
        origins: result.origins, roots: [], module_package_ids: result.module_package_ids,
        mir_modules: result.mir_modules, provider_candidates: result.provider_candidates,
        instances: result.instances, type_applications: result.type_applications
    }
    let mut ids: SemanticIdentities = semantic_identities(checked, ["source/main.v"]).unwrap()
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
