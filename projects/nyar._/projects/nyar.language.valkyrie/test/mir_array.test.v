namespace nyar.language.valkyrie.test;

using nyar.language.valkyrie.hir.{DeclarationId};
using nyar.language.valkyrie.mir;
using nyar.language.valkyrie.type_table;

micro array_literal_probe() -> i64 {
    let mut table: TypeTable = type_table_new()
    let item: TypeId = type_table_intern(table, call_fixture_type(Nominal, 0, []))
    let other: TypeId = type_table_intern(table, call_fixture_type(Nominal, 1, []))
    let arguments: [u32] = [item.value]
    let array: TypeId = type_table_intern(table, call_fixture_type(Nominal, 2, arguments))
    let decoy: TypeId = type_table_intern(table, call_fixture_type(Nominal, 3, arguments))
    let syntax: TypeId = type_table_intern(table, call_fixture_type(ArraySyntax, 0, arguments))
    table.array_declarations.push(TypeDeclId { value: 2 })
    let checked: TypeTable = type_table_for_module(table)
    let mut remap: TypeRemap = TypeRemap::new(table, checked)
    let linked: TypeId = remap.transfer_closed(array).unwrap()
    if type_table_array_element(remap.destination, linked).is_none() { return -1 }

    let caller: DeclarationId = DeclarationId { index: 1 }
    let empty: [MirModule] = []
    let index: MirCallableIndex = mir_index_callables(empty).unwrap()
    let element: MirInstructionKind = ArrayLiteral { elements: [0] }
    let no_elements: MirInstructionKind = ArrayLiteral { elements: [] }
    if mir_verify_function(call_fixture(caller, item, array, element), table, index).code != "" { return -2 }
    if mir_verify_function(call_fixture(caller, item, syntax, no_elements), table, index).code != "" { return -3 }
    if mir_verify_function(call_fixture(caller, item, decoy, no_elements), table, index).code != "valkyrie.mir.array_literal_type" { return -4 }
    if mir_verify_function(call_fixture(caller, other, array, element), table, index).code != "valkyrie.mir.array_element_type" { return -5 }

    let missing: MirFunction = call_fixture(caller, item, array, ArrayLiteral { elements: [1] })
    if mir_verify_function(missing, table, index).code != "valkyrie.mir.array_element_type" { return -6 }
    let out_of_range: MirFunction = call_fixture(caller, item, array, ArrayLiteral { elements: [3] })
    if mir_verify_function(out_of_range, table, index).code != "valkyrie.mir.array_literal_out_of_range" { return -7 }
    return 42
}

[test]
micro test_array_literal_mir_checks_owner_and_values() {
    if array_literal_probe() != 42 { panic("incorrect MIR array literal verification") }
}
