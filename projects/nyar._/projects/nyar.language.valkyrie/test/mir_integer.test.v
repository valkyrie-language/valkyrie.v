namespace nyar.language.valkyrie.test;

using nyar.analysis.integer.{ExactInteger, IntegerMagnitude, nonnegative_integer};
using nyar.analysis.integer.{MagnitudeFacts, install_integer_models};
using nyar.analysis.model.{ModelScope, AnalysisValueId, ModelDeclarationId};
using nyar.language.valkyrie.hir.{SourceBody, DeclarationId, HirModule, HirExpr, HirPatternValue, PatternInteger, empty_hir_module, hir_expr_integer};
using nyar.language.valkyrie.mir;
using nyar.language.valkyrie.type_table;
using std.data.text.valkyrie.{ValkyrieSpan};
using std.types.{Fine, Fail, Some, None};

micro integer_fixture_type(mut table: TypeTable, slot: u32, children: [u32]) -> TypeId {
    return type_table_intern(table, TypeRecord {
        kind: Nominal, declaration: TypeDeclId { value: slot }, child_ids: children, writable_params: [], tuple_labels: [],
        mutable: false, parameter_index: 0, binder_kind: TypeDeclaration, binder_id: 0, unknown_token: 0, display: "same"
    })
}

micro integer_fixture_function(ty: TypeId, kind: MirInstructionKind) -> MirFunction {
    let span: ValkyrieSpan = ValkyrieSpan { start: 17, stop: 23 }
    let entry: MirBlockId = MirBlockId { index: 0 }
    let empty: utf8 = ""
    return MirFunction {
        implementation: SourceBody, declaration: DeclarationId { index: 7 },
        name: "f", symbol: "f", package_name: "sample", namespace_name: "sample", params: [], captures: [],
        local_count: 0, writable_locals: [], value_count: 1, entry_block: Some(entry), return_type: ty, is_exported: false, export_case: empty,
        blocks: [MirBlock { id: entry, label: "entry", span: span, terminator: Return { value: 0 }, instructions: [
            MirInstruction { result: 0, ty: ty, kind: kind, span: span }
        ] }]
    }
}

micro integer_fixture_code(table: TypeTable, index: MirCallableIndex, ty: TypeId, value: IntegerMagnitude) -> utf8 {
    return exact_fixture_code(table, index, ty, nonnegative_integer(value))
}

micro exact_fixture_code(table: TypeTable, index: MirCallableIndex, ty: TypeId, value: ExactInteger) -> utf8 {
    let instruction: MirInstructionKind = ConstInt { value: value }
    let failure: MirVerifyFailure = mir_verify_function(integer_fixture_function(ty, instruction), table, index)
    if failure.code != "" && (failure.span.start != 17 || failure.span.stop != 23) { return "wrong origin" }
    return failure.code
}

micro fixture_magnitude(words: [u32], bits: usize) -> IntegerMagnitude {
    return IntegerMagnitude { limbs: words, bit_length: bits }
}

micro check_integer_lowering(table: TypeTable, ty: TypeId, expected: ExactInteger) -> bool {
    let mut hir: HirModule = empty_hir_module("sample", "sample", 0)
    hir.types = table
    let span: ValkyrieSpan = ValkyrieSpan { start: 17, stop: 23 }
    hir.expressions = [HirExpr { kind: hir_expr_integer(expected), ty: ty, span: span }]
    let mut lowerer: MirLowerer = MirLowerer::new(hir, type_table_for_module(table))
    let expr: u32 = lowerer.lower_expr(0)
    if lowerer.failed() || lowerer._instructions.length() != 1 || lowerer._instructions⁅0⁆.result != expr { return false }
    let mut i: usize = 0
    while i < lowerer._instructions.length() {
        match lowerer._instructions⁅i⁆.kind {
            case ConstInt { value }:
                if value.negative != expected.negative || value.magnitude.bit_length != expected.magnitude.bit_length { return false }
                if value.magnitude.limbs.length() != expected.magnitude.limbs.length() { return false }
                let mut j: usize = 0
                while j < expected.magnitude.limbs.length() {
                    if value.magnitude.limbs⁅j⁆ != expected.magnitude.limbs⁅j⁆ { return false }
                    j = j + 1
                }
            else: return false
        }
        i = i + 1
    }
    return true
}

micro literal_fixture_code(table: TypeTable, index: MirCallableIndex, ty: TypeId, subject: MirInstructionKind, literal: HirPatternValue) -> utf8 {
    let mut method: MirFunction = integer_fixture_function(ty, subject)
    let entry: MirBlockId = method.entry_block.unwrap()
    method.blocks⁅0⁆.terminator = LiteralBranch { value: 0, literal: literal, then_target: entry, else_target: entry }
    let failure: MirVerifyFailure = mir_verify_function(method, table, index)
    if failure.code != "" && (failure.span.start != 17 || failure.span.stop != 23) { return "wrong origin" }
    return failure.code
}

micro check_signed_boundary(width: IntegerMagnitude, max: IntegerMagnitude, limit: IntegerMagnitude, overflow: IntegerMagnitude) -> bool {
    let mut table: TypeTable = type_table_new()
    let mut scope: ModelScope = ModelScope::new()
    let mut inputs: MagnitudeFacts = MagnitudeFacts::new()
    install_integer_models(scope, inputs, table.integers)
    let width_id: AnalysisValueId = inputs.record(scope, width)
    let signed_id: ModelDeclarationId = scope.resolve("integer.signed", 1).unwrap()
    let unsigned_id: ModelDeclarationId = scope.resolve("integer.unsigned", 1).unwrap()
    table.models.push(scope.apply(signed_id, [width_id]))
    table.models.push(scope.apply(unsigned_id, [width_id]))
    let signed_ty: TypeId = integer_fixture_type(table, 0, [])
    let unsigned_ty: TypeId = integer_fixture_type(table, 1, [])
    let empty: [MirModule] = []
    let index: MirCallableIndex = mir_index_callables(empty).unwrap()
    let invalid: utf8 = "valkyrie.mir.invalid_integer_value"
    let minimum: ExactInteger = ExactInteger { negative: true, magnitude: limit }
    let below: ExactInteger = ExactInteger { negative: true, magnitude: overflow }
    let negative_zero: ExactInteger = ExactInteger { negative: true, magnitude: fixture_magnitude([], 0) }
    let minus_one: ExactInteger = ExactInteger { negative: true, magnitude: fixture_magnitude([1], 1) }
    if integer_fixture_code(table, index, signed_ty, max) != "" { return false }
    if integer_fixture_code(table, index, signed_ty, limit) != invalid { return false }
    if integer_fixture_code(table, index, unsigned_ty, limit) != "" { return false }
    if exact_fixture_code(table, index, signed_ty, minus_one) != "" { return false }
    if exact_fixture_code(table, index, signed_ty, minimum) != "" { return false }
    if exact_fixture_code(table, index, unsigned_ty, minimum) != invalid { return false }
    if exact_fixture_code(table, index, signed_ty, below) != invalid { return false }
    if exact_fixture_code(table, index, signed_ty, negative_zero) != invalid { return false }
    let subject: MirInstructionKind = ConstInt { value: minimum }
    if literal_fixture_code(table, index, signed_ty, subject, PatternInteger { value: minimum }) != "" { return false }
    if literal_fixture_code(table, index, signed_ty, subject, PatternInteger { value: below }) != "valkyrie.mir.invalid_literal_pattern" { return false }
    return check_integer_lowering(table, signed_ty, minimum) && check_integer_lowering(table, signed_ty, nonnegative_integer(max))
}

micro mir_integer_probe() -> i64 {
    let mut table: TypeTable = type_table_new()
    let mut scope: ModelScope = ModelScope::new()
    let mut inputs: MagnitudeFacts = MagnitudeFacts::new()
    install_integer_models(scope, inputs, table.integers)
    let small: AnalysisValueId = inputs.record(scope, IntegerMagnitude { limbs: [8], bit_length: 4 })
    let large: AnalysisValueId = inputs.record(scope, IntegerMagnitude { limbs: [65], bit_length: 7 })
    let signed_id: ModelDeclarationId = scope.resolve("integer.signed", 1).unwrap()
    let unsigned_id: ModelDeclarationId = scope.resolve("integer.unsigned", 1).unwrap()
    table.models.push(scope.apply(signed_id, [small]))
    table.models.push(scope.apply(unsigned_id, [small]))
    table.models.push(scope.apply(unsigned_id, [large]))
    table.models.push(None)
    let a: TypeId = integer_fixture_type(table, 0, [])
    let b: TypeId = integer_fixture_type(table, 1, [])
    let wide: TypeId = integer_fixture_type(table, 2, [])
    let other: TypeId = integer_fixture_type(table, 3, [])
    let children: [u32] = [a.value]
    let applied: TypeId = integer_fixture_type(table, 0, children)
    let empty: [MirModule] = []
    let index: MirCallableIndex = mir_index_callables(empty).unwrap()
    let zero: IntegerMagnitude = IntegerMagnitude { limbs: [], bit_length: 0 }
    let max: IntegerMagnitude = IntegerMagnitude { limbs: [127], bit_length: 7 }
    let high: IntegerMagnitude = IntegerMagnitude { limbs: [128], bit_length: 8 }
    let large_value: IntegerMagnitude = IntegerMagnitude { limbs: [0, 0, 1], bit_length: 65 }
    let forged: IntegerMagnitude = IntegerMagnitude { limbs: [128], bit_length: 7 }
    let padded: IntegerMagnitude = IntegerMagnitude { limbs: [1, 0], bit_length: 33 }
    let invalid: utf8 = "valkyrie.mir.invalid_integer_value"
    let wrong_type: utf8 = "valkyrie.mir.invalid_integer_type"
    if integer_fixture_code(table, index, a, zero) != "" || integer_fixture_code(table, index, a, max) != "" { return -1 }
    if integer_fixture_code(table, index, a, high) != invalid || integer_fixture_code(table, index, b, high) != "" { return -2 }
    if integer_fixture_code(table, index, b, large_value) != invalid || integer_fixture_code(table, index, wide, large_value) != "" { return -3 }
    if integer_fixture_code(table, index, a, forged) != invalid || integer_fixture_code(table, index, wide, padded) != invalid { return -4 }
    if integer_fixture_code(table, index, other, zero) != wrong_type || integer_fixture_code(table, index, applied, max) != wrong_type { return -5 }

    let slot: TypeDeclId = TypeDeclId { value: 3 }
    let mut flags: MirTypeDecl = MirTypeDecl {
        declaration: slot, name: "Flags", namespace_name: "sample", kind: Flags,
        fields: [], variants: ["ZERO", "HIGH"], variant_decls: [], member_values: [zero, large_value]
    }
    let mut module: MirModule = mir_empty_module("sample", "sample")
    module.types = [flags]
    module.type_present = [true]
    module.type_table = table
    let slots: MirGlobalTypeSlots = mir_collect_global_type_slots([module], 4).unwrap()
    if slots.types⁅3⁆.member_values⁅1⁆.limbs⁅2⁆ != 1 || slots.type_present⁅2⁆ { return -6 }
    let read: MirInstructionKind = LoadFlag { member: FlagMemberId { declaration: slot, index: 1 } }
    if mir_verify_references(integer_fixture_function(other, read), table, slots.types, slots.type_present).code != "" { return -7 }
    let mismatch: MirVerifyFailure = mir_verify_references(integer_fixture_function(a, read), table, slots.types, slots.type_present)
    if mismatch.code != "valkyrie.mir.flag_owner_invalid" || mismatch.span.start != 17 { return -8 }
    match mir_collect_global_type_slots([module, module], 4) {
        case Fine(_): return -9
        case Fail(error): if error.code != "valkyrie.mir.duplicate_type_declaration" || error.module_index != 1 { return -10 }
    }
    match mir_collect_global_type_slots([module], 3) {
        case Fine(_): return -11
        case Fail(error): if error.code != "valkyrie.mir.invalid_type_declaration" { return -12 }
    }
    flags.member_values = [zero, forged]
    module.types = [flags]
    match mir_collect_global_type_slots([module], 4) {
        case Fine(_): return -13
        case Fail(error):
            if error.code != "valkyrie.mir.flag_value_invalid" || error.declaration.value != 3 || error.member.unwrap() != 1 { return -14 }
    }
    flags.member_values = [zero]
    module.types = [flags]
    match mir_collect_global_type_slots([module], 4) {
        case Fine(_): return -15
        case Fail(error): if error.code != "valkyrie.mir.flag_layout_invalid" { return -16 }
    }
    flags.kind = Enum
    module.types = [flags]
    match mir_collect_global_type_slots([module], 4) {
        case Fine(_): return -17
        case Fail(error): if error.code != "valkyrie.mir.flag_layout_invalid" { return -18 }
    }
    if !check_signed_boundary(fixture_magnitude([1], 1), zero, fixture_magnitude([1], 1), fixture_magnitude([2], 2)) { return -19 }
    if !check_signed_boundary(fixture_magnitude([3], 2), fixture_magnitude([3], 2), fixture_magnitude([4], 3), fixture_magnitude([5], 3)) { return -20 }
    if !check_signed_boundary(fixture_magnitude([24], 5), fixture_magnitude([8388607], 23),
        fixture_magnitude([8388608], 24), fixture_magnitude([8388609], 24)) { return -21 }
    if !check_signed_boundary(fixture_magnitude([65], 7), fixture_magnitude([4294967295, 4294967295], 64),
        large_value, fixture_magnitude([1, 0, 1], 65)) { return -22 }
    if !check_signed_boundary(high, fixture_magnitude([4294967295, 4294967295, 4294967295, 2147483647], 127),
        fixture_magnitude([0, 0, 0, 2147483648], 128), fixture_magnitude([1, 0, 0, 2147483648], 128)) { return -23 }
    let forged_negative: ExactInteger = ExactInteger { negative: true, magnitude: forged }
    if exact_fixture_code(table, index, a, forged_negative) != invalid { return -24 }
    return 42
}

[test]
micro `MIR verifies integer domains and all flag magnitudes before emission`() {
    let result: i64 = mir_integer_probe()
    if result != 42 { panic("integer verification failed: {result}") }
}
