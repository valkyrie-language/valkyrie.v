namespace nyar.language.valkyrie.test;

using nyar.language.valkyrie;
using nyar.language.valkyrie.mir;
using nyar.language.valkyrie.type_table;
using nyar.language.valkyrie.hir.{DeclarationId};

# Both members have the same type. A duplicate must fail even when every
# individual operand has the correct identity and the total arity matches.
micro record_members_probe() -> i64 {
    let mut table: TypeTable = type_table_new()
    let field_type: TypeId = type_table_intern(table, call_fixture_type(Nominal, 0, []))
    let result: TypeId = type_table_intern(table, call_fixture_type(Nominal, 1, []))
    let declaration: TypeDeclId = TypeDeclId { value: 1 }
    let record: MirTypeDecl = MirTypeDecl {
        declaration: declaration, name: "Pair", namespace_name: "sample", kind: Structure,
        fields: [MirField { name: "x", ty: field_type, is_mutable: false }, MirField { name: "y", ty: field_type, is_mutable: false }],
        variants: [], variant_decls: [], member_values: []
    }
    let mut element: MirTypeDecl = record
    element.declaration = TypeDeclId { value: 0 }
    element.fields = []
    let types: [MirTypeDecl] = [element, record]
    let present: [bool] = [true, true]
    let x: TypeFieldId = TypeFieldId { declaration: declaration, index: 0 }
    let y: TypeFieldId = TypeFieldId { declaration: declaration, index: 1 }
    let caller: DeclarationId = DeclarationId { index: 2 }
    let valid: MirFunction = call_fixture(caller, field_type, result, StructNew { declaration: declaration, field_ids: [y, x], field_values: [0, 0] })
    if mir_verify_references(valid, table, types, present).code != "" { return -1 }
    let missing: MirFunction = call_fixture(caller, field_type, result, StructNew { declaration: declaration, field_ids: [y], field_values: [0] })
    if mir_verify_references(missing, table, types, present).code != "valkyrie.mir.struct_fields_invalid" { return -2 }
    let duplicate: MirFunction = call_fixture(caller, field_type, result, StructNew { declaration: declaration, field_ids: [x, x], field_values: [0, 0] })
    if mir_verify_references(duplicate, table, types, present).code != "valkyrie.mir.struct_fields_invalid" { return -3 }
    return 42
}

[test]
micro test_record_initializer_coverage() {
    if record_members_probe() != 42 { panic("invalid MIR field coverage") }
    let missing: ValkyrieCompileResult = valkyrie_run_frontend([ValkyrieSourceUnit {
        package_name: "sample", path: "sample.v", source: r"namespace sample; structure T {} structure P { a:T, b:T } micro make(x:T)->P { return P { a:x } }"
    }])
    if missing.success || missing.error.code != "valkyrie.typecheck.struct_field_count" { panic("missing initializer") }
    let duplicate: ValkyrieCompileResult = valkyrie_run_frontend([ValkyrieSourceUnit {
        package_name: "sample", path: "sample.v", source: r"namespace sample; structure T {} class P { a:T, b:T } micro make(x:T)->P { return P { a:x, a:x } }"
    }])
    if duplicate.success || duplicate.error.code != "valkyrie.typecheck.duplicate_struct_field" { panic("duplicate initializer") }
}
