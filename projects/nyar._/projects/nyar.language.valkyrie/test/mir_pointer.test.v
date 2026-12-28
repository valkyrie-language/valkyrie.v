namespace nyar.language.valkyrie.test;

using nyar.language.valkyrie.hir;
using nyar.language.valkyrie.mir;
using nyar.language.valkyrie.type_table;
using std.data.text.valkyrie.{ValkyrieSpan};
using std.types.{Some, None};

micro pointer_fixture_type(
    kind: TypeKind,
    children: [u32],
    mutable: bool
) -> TypeRecord {
    return TypeRecord {
        kind: kind,
        child_ids: children,
        writable_params: [], tuple_labels: [],
        mutable: mutable,
        parameter_index: 0,
        binder_kind: TypeDeclaration,
        binder_id: 0,
        unknown_token: 0,
        declaration: TypeDeclId { value: 0 },
        display: "same display"
    }
}

micro verify_pointer_fixture(table: TypeTable, pointer_ty: TypeId, value_ty: TypeId, result_ty: TypeId, access: MirInstructionKind) -> MirVerifyFailure {
    let span: ValkyrieSpan = ValkyrieSpan { start: 0, stop: 0 }
    let instructions: [MirInstruction] = [
        MirInstruction { result: 0, ty: pointer_ty, kind: LoadLocal { local: LocalId { owner: DeclarationId { index: 0 }, index: 0 }, ty: pointer_ty }, span: span },
        MirInstruction { result: 1, ty: value_ty, kind: LoadLocal { local: LocalId { owner: DeclarationId { index: 0 }, index: 1 }, ty: value_ty }, span: span },
        MirInstruction { result: 2, ty: result_ty, kind: access, span: span }
    ]
    let function: MirFunction = MirFunction {
        implementation: SourceBody,
        declaration: DeclarationId { index: 0 },
        symbol: "fixture",
        name: "fixture",
        package_name: "fixture",
        namespace_name: "fixture",
        local_count: 2,
        writable_locals: [],
        captures: [],
        params: [
            MirParam { local: LocalId { owner: DeclarationId { index: 0 }, index: 0 }, ty: pointer_ty, is_mutable: false, is_self: false },
            MirParam { local: LocalId { owner: DeclarationId { index: 0 }, index: 1 }, ty: value_ty, is_mutable: false, is_self: false }
        ],
        return_type: result_ty,
        entry_block: Some(MirBlockId { index: 0 }),
        blocks: [MirBlock { id: MirBlockId { index: 0 }, label: "entry", instructions: instructions, terminator: Return { value: 2 }, span: span }],
        value_count: 3,
        is_exported: false,
        export_case: ""
    }
    let empty: [MirModule] = []
    return mir_verify_function(function, table, mir_index_callables(empty).unwrap())
}

[test]
micro `MIR pointer permission and pointee checks use structural types`() {
    let mut table: TypeTable = type_table_new()
    let mut nominal: TypeRecord = pointer_fixture_type(Nominal, [], false)
    let integer: TypeId = type_table_intern(table, nominal)
    nominal.declaration = TypeDeclId { value: 1 }
    let boolean: TypeId = type_table_intern(table, nominal)
    let pointee: [u32] = [integer.value]
    let readable: TypeId = type_table_intern(table, pointer_fixture_type(Pointer, pointee, false))
    let writable: TypeId = type_table_intern(table, pointer_fixture_type(Pointer, pointee, true))
    let load: MirInstructionKind = PointerLoad { pointer: 0 }
    let store: MirInstructionKind = PointerStore { pointer: 0, value: 1 }
    if verify_pointer_fixture(table, readable, integer, integer, load).code != "" {
        panic("read-only pointer must permit a matching load")
    }
    if verify_pointer_fixture(table, writable, integer, integer, store).code != "" {
        panic("mutable pointer must permit a matching store")
    }
    if verify_pointer_fixture(table, integer, integer, integer, load).code != "valkyrie.mir.pointer_read_permission" {
        panic("scalar must not be usable as a pointer")
    }
    if verify_pointer_fixture(table, readable, integer, integer, store).code != "valkyrie.mir.pointer_write_permission" {
        panic("read-only pointer must reject a store")
    }
    if verify_pointer_fixture(table, readable, integer, boolean, load).code != "valkyrie.mir.pointer_pointee_type_mismatch" {
        panic("load type must match pointee identity")
    }
    if verify_pointer_fixture(table, writable, boolean, integer, store).code != "valkyrie.mir.pointer_pointee_type_mismatch" {
        panic("stored value type must match pointee identity")
    }
}
