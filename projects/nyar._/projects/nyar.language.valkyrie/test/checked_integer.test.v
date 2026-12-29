namespace nyar.language.valkyrie.test;

using nyar;
using nyar.language.valkyrie;
using nyar.language.valkyrie.hir;
using nyar.language.valkyrie.mir;
using nyar.language.valkyrie.type_table;
using std.data.text.valkyrie;
using std.types.{Fine, Fail};

micro integer_suffix_fixture(source: utf8) -> ValkyrieCompileResult {
    return valkyrie_run_frontend([ValkyrieSourceUnit { package_name: "sample", path: "app.v", source: source }])
}

# Replace every spelling after analysis, including the unchecked body and
# the width attribute. Only the checked expression and pattern may emit.
micro checked_integer_probe() -> i64 {
    let body: utf8 = r"micro f()->i24 { return 8388607i24 }"
    let local: utf8 = r"namespace sample; [primitive(integer.signed(24))] structure i24 {} "
    if !integer_suffix_fixture(local ++ body).success { return -13 }
    if integer_suffix_fixture(r"namespace sample; structure i24 {} " ++ body).error.code != "valkyrie.typecheck.integer_domain" { return -14 }
    if integer_suffix_fixture(local ++ r"micro f()->i24 {return 8388608i24}").error.code != "valkyrie.typecheck.integer_literal_range" { return -15 }
    if !integer_suffix_fixture(r"namespace sample; [primitive(integer.signed(24))] structure Word {} type i24 = Word; " ++ body).success { return -16 }
    let unit: ValkyrieSourceUnit = ValkyrieSourceUnit { package_name: "std", path: "number.v", source: r"""namespace std.primitive;
[primitive(integer.unsigned(128))] structure Wide {}
[export] micro select(x:Wide):Wide { match x { case 7: return 18446744073709551616 else: return x } }
private micro unused():Wide { return 123 }
""" }
    let parsed: ValkyrieModule = match test_parse_valkyrie(unit.path, unit.source) {
        case Fine(module): module
        case Fail(_): return -1
    }
    let mut analyzer: ValkyrieAnalyzer = ValkyrieAnalyzer::new([unit], [parsed])
    analyzer._demand = ValkyrieBodyDemand::from_package("std", LibraryExports)
    analyzer.configure_package_graph(["std"], [])
    if !analyzer.analyze() { return -2 }
    let facts: ValkyrieModuleAnnotation = analyzer.annotations()⁅0⁆
    let mut source: ValkyrieModule = analyzer.modules()⁅0⁆
    let mut typed: usize = 0
    let mut skipped: usize = 0
    let mut i: usize = 0
    while i < source.expressions.length() {
        let mut expression: ValkyrieExpression = source.expressions⁅i⁆
        match expression.kind {
            case IntegerLiteral { value }:
                if facts.expr_types⁅i⁆.identity.is_some() {
                    if value != "18446744073709551616" { return -3 }
                    typed = typed + 1
                } else { skipped = skipped + 1 }
                expression.kind = IntegerLiteral { value: "erased" }
            else: ()
        }
        i = i + 1
    }
    if typed != 1 || skipped < 2 || source.patterns.length() != 1 { return -4 }
    source.patterns⁅0⁆.text = "erased"
    let modules: [HirModule] = analyzer.build_hir_modules()
    if analyzer.failed() || modules.length() != 1 { return -5 }
    let hir: HirModule = modules⁅0⁆
    i = 0
    while i < source.expressions.length() {
        let mut integer: bool = false
        match source.expressions⁅i⁆.kind {
            case IntegerLiteral { value }:
                if value != "erased" { return -6 }
                integer = true
            else: ()
        }
        if integer {
            match hir.expressions⁅i⁆.kind {
                case IntegerLiteral { value }:
                    if value.negative { return -17 }
                    if facts.expr_types⁅i⁆.identity.is_none() || value.magnitude.bit_length != 65 || value.magnitude.limbs⁅2⁆ != 1 { return -7 }
                case Missing: if facts.expr_types⁅i⁆.identity.is_some() { return -8 }
                else: return -9
            }
        }
        i = i + 1
    }
    let lowered: MirLowerOutcome = mir_lower_hir_module(hir, type_table_for_module(hir.types))
    if !lowered.ok { return -10 }
    let mut constants: usize = 0
    let mut wide: bool = false
    let mut pattern: bool = false
    let mut f: usize = 0
    while f < lowered.module.functions.length() {
        let method: MirFunction = lowered.module.functions⁅f⁆
        let mut block: usize = 0
        while block < method.blocks.length() {
            match method.blocks⁅block⁆.terminator {
                case LiteralBranch { value: subject, literal, then_target, else_target }:
                    match literal {
                        case PatternInteger { value }:
                            pattern = !value.negative && value.magnitude.bit_length == 3 && value.magnitude.limbs⁅0⁆ == 7
                        else: return -19
                    }
                else: ()
            }
            let mut index: usize = 0
            while index < method.blocks⁅block⁆.instructions.length() {
                let instruction: MirInstruction = method.blocks⁅block⁆.instructions⁅index⁆
                match instruction.kind {
                    case ConstInt { value }:
                        if value.negative { return -18 }
                        if instruction.ty.value != method.return_type.value { return -11 }
                        if value.magnitude.bit_length == 65 && value.magnitude.limbs⁅2⁆ == 1 { wide = true }
                        constants = constants + 1
                    case InvokeDirect { declaration, arguments }: return -20
                    else: ()
                }
                index = index + 1
            }
            block = block + 1
        }
        f = f + 1
    }
    if constants != 1 || !wide || !pattern { return -12 }
    return 42
}

[test]
micro `integer magnitudes survive erased spelling only in checked slots`() {
    if checked_integer_probe() != 42 { panic("checked integer facts were not preserved") }
}
