namespace nyar.language.valkyrie.test;

using nyar.language.valkyrie.hir;
using nyar.language.valkyrie.mir;
using nyar.language.valkyrie.type_table;
using std.data.text.valkyrie.{ValkyrieSpan};
using std.types.{Some, None, Fine, Fail, Option};

micro call_fixture_type(kind: TypeKind, owner: u32, children: [u32]) -> TypeRecord {
    return TypeRecord {
        kind: kind, declaration: TypeDeclId { value: owner }, child_ids: children,
        writable_params: [], tuple_labels: [], mutable: false, parameter_index: 0, binder_kind: TypeDeclaration,
        binder_id: 0, unknown_token: 0, display: "same display"
    }
}

micro call_fixture(id: DeclarationId, input: TypeId, output: TypeId, body: MirInstructionKind) -> MirFunction {
    let span: ValkyrieSpan = ValkyrieSpan { start: 0, stop: 1 }
    let local: LocalId = LocalId { owner: id, index: 0 }
    let empty: utf8 = ""
    let entry: MirBlockId = MirBlockId { index: 0 }
    return MirFunction {
        implementation: SourceBody, declaration: id, symbol: "same", name: "same", package_name: "sample", namespace_name: "sample",
        local_count: 1, writable_locals: [], captures: [], params: [MirParam { local: local, ty: input, is_mutable: false, is_self: false }],
        return_type: output, entry_block: Some(entry), value_count: 3, is_exported: false, export_case: empty,
        blocks: [MirBlock { id: entry, label: "entry", span: span, terminator: Return { value: 2 }, instructions: [
            MirInstruction { result: 0, ty: input, kind: LoadLocal { local: local, ty: input }, span: span },
            MirInstruction { result: 2, ty: output, kind: body, span: span }
        ] }]
    }
}

micro mir_call_probe() -> i64 {
    let mut table: TypeTable = type_table_new()
    let a: TypeId = type_table_intern(table, call_fixture_type(Nominal, 0, []))
    let b: TypeId = type_table_intern(table, call_fixture_type(Nominal, 1, []))
    let forward: [u32] = [a.value, b.value]
    let reverse: [u32] = [b.value, a.value]
    let signature: TypeId = type_table_intern(table, call_fixture_type(TypeKind::Function, 0, forward))
    let mut writable: TypeRecord = call_fixture_type(TypeKind::Function, 0, forward)
    writable.writable_params = [0_u32]
    let editing: TypeId = type_table_intern(table, writable)
    if editing.value == signature.value { return -22 }
    writable.writable_params = [1_u32]
    let invalid: TypeId = type_table_intern(table, writable)
    if type_table_function(table, invalid).is_some() { return -23 }
    let other: TypeId = type_table_intern(table, call_fixture_type(TypeKind::Function, 0, reverse))
    let target: DeclarationId = DeclarationId { index: 8 }
    let caller: DeclarationId = DeclarationId { index: 9 }
    let invoke: MirInstructionKind = InvokeDirect { declaration: target, arguments: [0] }
    let mut module: MirModule = mir_empty_module("sample", "sample")
    module.type_table = table
    module.functions = [call_fixture(target, a, b, invoke)]
    let index: MirCallableIndex = mir_index_callables([module]).unwrap()
    let mut source: TypeTable = type_table_for_module(table)
    let source_b: TypeId = type_table_intern(source, call_fixture_type(Nominal, 1, []))
    let source_a: TypeId = type_table_intern(source, call_fixture_type(Nominal, 0, []))
    let source_pair: [u32] = [source_a.value, source_b.value]
    let callback: TypeId = type_table_intern(source, call_fixture_type(TypeKind::Function, 0, source_pair))
    let mut editable: TypeRecord = call_fixture_type(TypeKind::Function, 0, source_pair)
    editable.writable_params = [0_u32]
    let editor: TypeId = type_table_intern(source, editable)
    let x: u32 = type_table_intern_tuple_label(source, "x")
    let y: u32 = type_table_intern_tuple_label(table, "y")
    let mut pair: TypeRecord = call_fixture_type(Tuple, 0, source_pair)
    pair.tuple_labels = [x, 0]
    let named: TypeId = type_table_intern(source, pair)
    let mut mapping: TypeRemap = TypeRemap::new(source, table)
    if mapping.transfer(callback).unwrap().value != signature.value { return -14 }
    if mapping.transfer(editor).unwrap().value != editing.value { return -24 }
    let mapped: TypeId = mapping.transfer(named).unwrap()
    let record: TypeRecord = type_table_record(mapping.destination, mapped).unwrap()
    if record.child_ids⁅0⁆ != a.value || record.child_ids⁅1⁆ != b.value { return -15 }
    if record.tuple_labels⁅0⁆ == y || record.tuple_labels⁅1⁆ != 0 { return -16 }
    if mapping.destination.tuple_label_names⁅(record.tuple_labels⁅0⁆ as usize) - 1⁆ != "x" { return -17 }
    if mapping.transfer(named).unwrap().value != mapped.value || mapping.transfer(TypeId { value: 99 }).is_some() { return -18 }
    if source.records⁅named.value as usize⁆.tuple_labels⁅0⁆ != x { return -19 }
    if mir_verify_function(call_fixture(caller, a, b, invoke), table, index).code != "" { return -1 }
    if mir_verify_function(call_fixture(caller, b, b, invoke), table, index).code != "valkyrie.mir.invalid_direct_target" { return -2 }
    if mir_verify_function(call_fixture(caller, a, a, invoke), table, index).code != "valkyrie.mir.invalid_direct_target" { return -3 }
    let hole: MirInstructionKind = InvokeDirect { declaration: target, arguments: [1] }
    if mir_verify_function(call_fixture(caller, a, b, hole), table, index).code != "valkyrie.mir.invalid_direct_target" { return -4 }
    let env: MirInstructionKind = Closure { declaration: target, captures: [] }
    if mir_verify_function(call_fixture(caller, a, signature, env), table, index).code != "" { return -5 }
    if mir_verify_function(call_fixture(caller, a, editing, env), table, index).code != "valkyrie.mir.invalid_closure_environment" { return -25 }
    if mir_verify_function(call_fixture(caller, a, other, env), table, index).code != "valkyrie.mir.invalid_closure_environment" { return -6 }
    let values: [Option<TypeId>] = [Some(signature), Some(a), Some(b), None]
    if !mir_indirect_bound(table, 0, values, [1], b) { return -7 }
    if mir_indirect_bound(table, 0, values, [2], b) || mir_indirect_bound(table, 0, values, [1], a) { return -8 }
    if mir_indirect_bound(table, 0, values, [3], b) || mir_indirect_bound(table, 8, values, [1], b) { return -9 }
    match mir_index_callables([module, module]) {
        case Fine(_): return -10
        case Fail(error): if error.code != "valkyrie.mir.duplicate_callable" { return -11 }
    }
    let mut missing: MirFunction = call_fixture(target, a, b, invoke)
    missing.blocks = []
    missing.entry_block = None
    module.functions = [missing]
    match mir_index_callables([module]) {
        case Fine(_): return -12
        case Fail(error): if error.code != "valkyrie.mir.invalid_implementation" { return -13 }
    }
    let mut forged: MirFunction = call_fixture(target, a, b, invoke)
    forged.implementation = ContractSource
    if mir_valid_callable_source(forged) { return -18 }
    if mir_verify_function(forged, table, index).code != "valkyrie.mir.invalid_implementation" { return -19 }
    missing.value_count = 0
    missing.implementation = ContractSource
    if !mir_valid_callable_source(missing) { return -20 }
    let span: ValkyrieSpan = ValkyrieSpan { start: 3, stop: 4 }
    missing.implementation = ImportedC { binding: ForeignCImport { library: "lib", symbol: "", span: span } }
    if mir_valid_callable_source(missing) { return -21 }
    missing.implementation = ImportedC { binding: ForeignCImport { library: "lib", symbol: "run", span: span } }
    if !mir_valid_callable_source(missing) { return -22 }
    return 42
}

[test]
micro `linked calls check identity, defined values and unique executable declarations`() {
    if mir_call_probe() != 42 { panic("call verification failed") }
}
