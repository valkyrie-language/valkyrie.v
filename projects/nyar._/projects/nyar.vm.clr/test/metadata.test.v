namespace nyar.vm.clr;

using nyar.vm.clr;
using std.types.{Option, Some, None};

micro sample_table() -> ClrMemberTable {
    let method: ClrMethodDefRow = ClrMethodDefRow {
        token: ClrToken { table: MethodDef, row: 1 },
        arity: 0,
        signature: ClrSignatureId { value: 3 },
        declaring_type: ClrToken { table: TypeDef, row: 1 }
    }
    let type_row: ClrTypeDefRow = ClrTypeDefRow {
        token: ClrToken { table: TypeDef, row: 1 },
        arity: 0,
        signature: ClrSignatureId { value: 4 }
    }
    let field_row: ClrFieldRow = ClrFieldRow {
        token: ClrToken { table: Field, row: 1 },
        signature: ClrSignatureId { value: 5 }
    }
    return ClrMemberTable { types: [type_row], methods: [method], fields: [field_row] }
}

[test]
micro member_lookup_is_by_table_and_row_not_name() {
    let table: ClrMemberTable = sample_table()
    match table.method(ClrToken { table: MethodDef, row: 1 }) {
        case Some(row): if row.token.row != 1 { panic("wrong method row") }
        case None: panic("method missing")
    }
    match table.method(ClrToken { table: MethodDef, row: 2 }) {
        case Some(_): panic("out of range row")
        case None: ()
    }
    match table.method(ClrToken { table: TypeDef, row: 1 }) {
        case Some(_): panic("wrong table kind")
        case None: ()
    }
    match table.type(ClrToken { table: TypeDef, row: 1 }) {
        case Some(row): if row.signature.value != 4 { panic("wrong type row") }
        case None: panic("type missing")
    }
    match table.field(ClrToken { table: Field, row: 1 }) {
        case Some(row): if row.signature.value != 5 { panic("wrong field row") }
        case None: panic("field missing")
    }
    if clr_token_valid(ClrToken { table: MethodDef, row: 0 }) { panic("zero row accepted") }
    if !clr_token_valid(ClrToken { table: MethodDef, row: 1 }) { panic("first row rejected") }
}
