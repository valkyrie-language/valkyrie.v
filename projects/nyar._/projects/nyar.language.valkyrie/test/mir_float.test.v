namespace nyar.language.valkyrie.test;

using nyar.analysis.integer.{IntegerMagnitude};
using nyar.analysis.floating.{BinaryConstant, FloatingDomain, install_floating_models};
using nyar.analysis.model.{ModelScope, ModelDeclarationId};
using nyar.language.valkyrie.hir.{HirModule, HirExpr, PatternFloat, empty_hir_module, hir_expr_float};
using nyar.language.valkyrie.mir;
using nyar.language.valkyrie.test.{integer_fixture_function, integer_fixture_type, literal_fixture_code};
using nyar.language.valkyrie.type_table;
using std.data.text.valkyrie.{ValkyrieSpan};
using std.types.{None};

micro float_fixture_code(table: TypeTable, index: MirCallableIndex, ty: TypeId, constant: BinaryConstant) -> utf8 {
    let instruction: MirInstructionKind = ConstFloat { value: constant }
    let failure: MirVerifyFailure = mir_verify_function(integer_fixture_function(ty, instruction), table, index)
    if failure.code != "" && (failure.span.start != 17 || failure.span.stop != 23) { return "wrong origin" }
    return failure.code
}

micro mir_float_probe() -> i64 {
    let mut table: TypeTable = type_table_new()
    let mut scope: ModelScope = ModelScope::new()
    install_floating_models(scope, table.floating)
    let binary: ModelDeclarationId = scope.resolve("floating.binary16", 0).unwrap()
    let brain: ModelDeclarationId = scope.resolve("floating.bfloat16", 0).unwrap()
    let quad: ModelDeclarationId = scope.resolve("floating.binary128", 0).unwrap()
    table.models.push(scope.apply(binary, []))
    table.models.push(scope.apply(brain, []))
    table.models.push(scope.apply(quad, []))
    table.models.push(None)
    let half: TypeId = integer_fixture_type(table, 0, [])
    let bfloat: TypeId = integer_fixture_type(table, 1, [])
    let wide: TypeId = integer_fixture_type(table, 2, [])
    let other: TypeId = integer_fixture_type(table, 3, [])
    let children: [u32] = [half.value]
    let applied: TypeId = integer_fixture_type(table, 0, children)
    let empty: [MirModule] = []
    let index: MirCallableIndex = mir_index_callables(empty).unwrap()
    let format: FloatingDomain = FloatingDomain { exponent_bits: 5, precision: 11 }
    let small: BinaryConstant = BinaryConstant { format: format, bits: IntegerMagnitude { limbs: [1], bit_length: 1 } }
    let max: BinaryConstant = BinaryConstant { format: format, bits: IntegerMagnitude { limbs: [31743], bit_length: 15 } }
    let infinity: BinaryConstant = BinaryConstant { format: format, bits: IntegerMagnitude { limbs: [31744], bit_length: 15 } }
    let nan: BinaryConstant = BinaryConstant { format: format, bits: IntegerMagnitude { limbs: [32256], bit_length: 15 } }
    let forged: BinaryConstant = BinaryConstant { format: format, bits: IntegerMagnitude { limbs: [15360], bit_length: 13 } }
    let negative_zero: BinaryConstant = BinaryConstant { format: format, bits: IntegerMagnitude { limbs: [32768], bit_length: 16 } }
    let oversized: BinaryConstant = BinaryConstant { format: format, bits: IntegerMagnitude { limbs: [65536], bit_length: 17 } }
    let invalid: utf8 = "valkyrie.mir.invalid_float_value"
    let wrong_type: utf8 = "valkyrie.mir.invalid_float_type"
    if float_fixture_code(table, index, half, small) != "" || float_fixture_code(table, index, half, max) != "" { return -1 }
    if float_fixture_code(table, index, half, infinity) != invalid || float_fixture_code(table, index, half, nan) != invalid { return -2 }
    if float_fixture_code(table, index, half, forged) != invalid || float_fixture_code(table, index, half, oversized) != invalid { return -3 }
    if float_fixture_code(table, index, applied, small) != wrong_type || float_fixture_code(table, index, other, small) != wrong_type { return -4 }
    # A finite encoding alone cannot identify the format: both types occupy 16 bits.
    let alt: BinaryConstant = BinaryConstant { format: FloatingDomain { exponent_bits: 8, precision: 8 }, bits: small.bits }
    if float_fixture_code(table, index, bfloat, alt) != "" || float_fixture_code(table, index, bfloat, small) != invalid { return -5 }
    if float_fixture_code(table, index, half, alt) != invalid { return -6 }
    if float_fixture_code(table, index, half, negative_zero) != "" { return -12 }

    # 1 + 2^-112: the low bit must survive both HIR routes without a host float.
    let wide_value: BinaryConstant = BinaryConstant {
        format: FloatingDomain { exponent_bits: 15, precision: 113 },
        bits: IntegerMagnitude { limbs: [1, 0, 0, 1073676288], bit_length: 126 }
    }
    if float_fixture_code(table, index, wide, wide_value) != "" { return -7 }
    let mut hir: HirModule = empty_hir_module("sample", "sample", 0)
    hir.types = table
    let span: ValkyrieSpan = ValkyrieSpan { start: 17, stop: 23 }
    hir.expressions = [HirExpr { kind: hir_expr_float(wide_value), ty: wide, span: span }]
    let mut lowerer: MirLowerer = MirLowerer::new(hir, type_table_for_module(table))
    let expr: u32 = lowerer.lower_expr(0)
    if lowerer.failed() || lowerer._instructions.length() != 1 || lowerer._instructions⁅0⁆.result != expr { return -8 }
    let subject: MirInstructionKind = ConstFloat { value: wide_value }
    if literal_fixture_code(table, index, wide, subject, PatternFloat { value: wide_value }) != "" { return -13 }
    if literal_fixture_code(table, index, wide, subject, PatternFloat { value: small }) != "valkyrie.mir.invalid_literal_pattern" { return -14 }
    let mut i: usize = 0
    while i < lowerer._instructions.length() {
        match lowerer._instructions⁅i⁆.kind {
            case ConstFloat { value }:
                if value.format.exponent_bits != 15 || value.format.precision != 113 { return -9 }
                if value.bits.bit_length != 126 || value.bits.limbs.length() != 4 || value.bits.limbs⁅0⁆ != 1 || value.bits.limbs⁅3⁆ != 1073676288 { return -10 }
            else: return -11
        }
        i = i + 1
    }
    return 42
}

[test]
micro `MIR retains the exact bound floating format and rejects nonfinite encodings`() {
    let result: i64 = mir_float_probe()
    if result != 42 { panic("floating verification failed: {result}") }
}
