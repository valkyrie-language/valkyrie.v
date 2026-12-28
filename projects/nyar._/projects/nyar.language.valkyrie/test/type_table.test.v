namespace nyar.language.valkyrie.test;

using std.types.{Result, Fine, Fail, Some, None};
using std.text.{utf8};
using nyar.language.valkyrie.type_table;
using nyar.analysis.model;
using nyar.analysis.integer;
using nyar.analysis.integer.{integer_magnitude};

micro test_record(
    kind: TypeKind,
    children: [u32],
    labels: [u32],
    mutable: bool,
    parameter_index: u32,
    binder_kind: TypeBinderKind,
    binder_id: u32,
    declaration: TypeDeclId,
    display: utf8
) -> TypeRecord {
    return TypeRecord {
        kind: kind,
        child_ids: children,
        writable_params: [], tuple_labels: labels,
        mutable: mutable,
        parameter_index: parameter_index,
        binder_kind: binder_kind,
        binder_id: binder_id,
        unknown_token: 0,
        declaration: declaration,
        display: display
    }
}

micro test_nominal(mut table: TypeTable, declaration: u32, args: [u32], display: utf8) -> TypeId {
    return type_table_intern(table, test_record(
        Nominal,
        args,
        [],
        false,
        0,
        TypeDeclaration,
        declaration,
        TypeDeclId { value: declaration },
        display
    ))
}

micro test_parameter(mut table: TypeTable, binder_kind: TypeBinderKind, binder_id: u32, index: u32, display: utf8) -> TypeId {
    return type_table_intern(table, test_record(
        Parameter,
        [],
        [],
        false,
        index,
        binder_kind,
        binder_id,
        TypeDeclId { value: 0 },
        display
    ))
}

micro test_tuple(mut table: TypeTable, labels: [u32], children: [u32], display: utf8) -> TypeId {
    return type_table_intern(table, test_record(
        Tuple,
        children,
        labels,
        false,
        0,
        TypeDeclaration,
        0,
        TypeDeclId { value: 0 },
        display
    ))
}

[test]
micro `nominal type instances include generic arguments`() {
    let mut table: TypeTable = type_table_new()
    let i32_id: TypeId = test_nominal(table, 100, [], "i32")
    let utf8_id: TypeId = test_nominal(table, 101, [], "utf8")
    let box_i32: TypeId = test_nominal(table, 7, [i32_id.value], "Box<i32>")
    let box_utf8: TypeId = test_nominal(table, 7, [utf8_id.value], "Box<utf8>")
    let box_i32_again: TypeId = test_nominal(table, 7, [i32_id.value], "Box<i32>")
    if box_i32.value == box_utf8.value {
        panic("Box<i32> and Box<utf8> must not share TypeId")
    }
    if box_i32.value != box_i32_again.value {
        panic("same nominal declaration and arguments must share TypeId")
    }
}

[test]
micro `generic parameter identity uses binder not receiver or zero`() {
    let mut table: TypeTable = type_table_new()
    let first: TypeId = test_parameter(table, FunctionDeclaration, 11, 0, "T")
    let second: TypeId = test_parameter(table, FunctionDeclaration, 12, 0, "T")
    let second_index: TypeId = test_parameter(table, FunctionDeclaration, 11, 1, "T")
    if first.value == second.value {
        panic("different generic binders must not share TypeId")
    }
    if first.value == second_index.value {
        panic("different parameter index must not share TypeId")
    }
}

[test]
micro `tuple labels participate in identity`() {
    let mut table: TypeTable = type_table_new()
    let i32_id: TypeId = test_nominal(table, 100, [], "i32")
    let x_label: u32 = type_table_intern_tuple_label(table, "x")
    let y_label: u32 = type_table_intern_tuple_label(table, "y")
    let unnamed_label: u32 = type_table_intern_tuple_label(table, "")
    let named: TypeId = test_tuple(table, [x_label, y_label], [i32_id.value, i32_id.value], "(x:i32,y:i32)")
    let other_named: TypeId = test_tuple(table, [y_label, x_label], [i32_id.value, i32_id.value], "(y:i32,x:i32)")
    let unnamed: TypeId = test_tuple(table, [unnamed_label, unnamed_label], [i32_id.value, i32_id.value], "(i32,i32)")
    if named.value == other_named.value {
        panic("tuple label order must participate in TypeId")
    }
    if named.value == unnamed.value {
        panic("named tuple and unnamed tuple must not share TypeId")
    }
}

[test]
micro `unknown and error types are not merged`() {
    let mut table: TypeTable = type_table_new()
    let unknown_a: TypeId = type_table_intern(table, test_record(
        Unknown, [], [], false, 0, TypeDeclaration, 0, TypeDeclId { value: 0 }, "unknown"
    ))
    let unknown_b: TypeId = type_table_intern(table, test_record(
        Unknown, [], [], false, 0, TypeDeclaration, 0, TypeDeclId { value: 0 }, "unknown"
    ))
    let error_id: TypeId = type_table_error(table, "missing-expression-type")
    let unit_id: TypeId = type_table_intern(table, test_record(
        Unit, [], [], false, 0, TypeDeclaration, 0, TypeDeclId { value: 0 }, "unit"
    ))
    if unknown_a.value == unknown_b.value {
        panic("distinct inference variables must not be interned together")
    }
    if error_id.value == unit_id.value {
        panic("error type must remain distinct from unit")
    }
}

[test]
micro `invalid type child and record lookups fail explicitly`() {
    let mut table: TypeTable = type_table_new()
    let unit_id: TypeId = type_table_intern(table, test_record(
        Unit, [], [], false, 0, TypeDeclaration, 0, TypeDeclId { value: 0 }, "unit"
    ))
    match type_table_child(table, unit_id, 0) {
        case Fine(_):
            panic("out-of-range child lookup must fail")
        case Fail(_):
            ()
    }
    match type_table_record(table, TypeId { value: 99 }) {
        case Fine(_):
            panic("out-of-range record lookup must fail")
        case Fail(_):
            ()
    }
}

[test]
micro test_numeric_identity_ignores_display() -> unit {
    let mut table: TypeTable = type_table_new()
    let mut scope: ModelScope = ModelScope::new()
    let mut numbers: MagnitudeFacts = MagnitudeFacts::new()
    install_integer_models(scope, numbers, table.integers)
    let signed_id: ModelDeclarationId = scope.resolve("integer.signed", 1).unwrap()
    let width: AnalysisValueId = numbers.record(scope, integer_magnitude(10, [2,4]).unwrap())
    let model: AnalysisModelId = scope.apply(signed_id, [width]).unwrap()
    table.models.push(Some(model))
    table.models.push(Some(model))
    let first: TypeId = test_nominal(table, 0, [], "i24")
    let renamed: TypeId = test_nominal(table, 0, [], "renamed")
    let distinct: TypeId = test_nominal(table, 1, [], "i24")
    if first.value != renamed.value || first.value == distinct.value { panic("model or display replaced declaration identity") }
    if !type_table_is_integer(table, distinct) { panic("missing integer domain") }
    let domain: IntegerDomain = table.integers.lookup(type_model(table, first)).unwrap()
    if !domain.signed || domain.width != 24 { panic("wrong value domain") }
    let zero: AnalysisValueId = numbers.record(scope, integer_magnitude(10, [0]).unwrap())
    if scope.apply(signed_id, [zero]).is_some() { panic("zero width") }
    if scope.resolve("integer.unknown", 1).is_some() { panic("unknown constructor") }
    let mut other: ModelScope = ModelScope::new()
    let mut other_numbers: MagnitudeFacts = MagnitudeFacts::new()
    let other_facts: IntegerFacts = IntegerFacts::new()
    install_integer_models(other, other_numbers, other_facts)
    let other_id: ModelDeclarationId = other.resolve("integer.signed", 1).unwrap()
    let other_width: AnalysisValueId = other_numbers.record(other, integer_magnitude(10, [3]).unwrap())
    if other.apply(signed_id, [other_width]).is_some() || other.apply(other_id, [width]).is_some() { panic("foreign input") }
    let second: AnalysisModelId = other.apply(other_id, [other_width]).unwrap()
    if table.integers.lookup(Some(second)).is_some() || other.origin(model.value).is_some() { panic("cross-scope lookup") }
    if scope.origin(width).is_some() || !same_analysis_value(model.inputs⁅0⁆, width) { panic("lost model origin") }
    install_integer_models(scope, numbers, table.integers)
    if scope.resolve("integer.signed", 1).is_some() { panic("ambiguous constructor") }
}
