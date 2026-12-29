namespace nyar.language.valkyrie.test;

using nyar;
using nyar.language.valkyrie;
using nyar.language.valkyrie.hir;
using nyar.language.valkyrie.mir;
using nyar.language.valkyrie.type_table;
using std.data.text.valkyrie;
using std.types.{Fine, Fail};

micro float_context(declarations: utf8, body: utf8) -> ValkyrieCompileResult {
    return valkyrie_run_frontend([
        ValkyrieSourceUnit { package_name: "sample", path: "app.v", source: "namespace sample; using std.primitive; " ++ body },
        ValkyrieSourceUnit { package_name: "std", path: "base.v", source: "namespace std.primitive; " ++ declarations }
    ])
}

micro checked_float_probe() -> i64 {
    let types: utf8 = r"""[primitive(floating.binary16())] structure Small {}
[primitive(floating.binary32())] structure f32 {}
[primitive(logic.boolean())] structure bool {}
"""
    let default_type: utf8 = r"[primitive(literal.floating_default(floating.binary64()))] structure Native {} "
    let another: utf8 = r"[primitive(literal.floating_default(floating.binary32()))] structure Other {} "
    let unconstrained: utf8 = r"micro f()->Native { let x = 0.1; return x }"
    if !float_context(types ++ default_type, unconstrained).success { return -1 }
    if float_context(types ++ default_type ++ another, unconstrained).success { return -2 }
    if float_context(types, r"micro f()->f32 { let x = 1.0; return x }").success { return -3 }
    if !float_context(types, r"micro f()->f32 { let x = 1.0f32; return x }").success { return -4 }
    if float_context(types, r"micro f()->Small { return 1.0f32 }").success { return -5 }
    if float_context(types, r"micro f()->Small { return 1.0f64 }").success { return -6 }
    if float_context(types, r"micro f()->Small { return 65520.0 }").error.code != "valkyrie.typecheck.float_literal_range" { return -7 }
    if float_context(types, r"micro f()->Small { return -0.0 }").success { return -8 }
    let compare: utf8 = r"imply Small { infix `==`(self, x:Small):bool{return true} } "
    if !float_context(types, compare ++ r"micro f(x:Small)->bool{return 1.0 == x}").success { return -9 }
    if float_context(types, compare ++ r"micro f(x:Small)->bool{return 1.0f32 == x}").success { return -10 }
    if float_context(types, r"micro f(x:Small)->Small {match x {case 1.0f32: return x else: return x}}").success { return -11 }
    return erased_float_probe(types)
}

# The two halfway values round toward even in opposite directions. The
# smallest subnormal and its half distinguish gradual underflow from flush.
micro erased_float_probe(types: utf8) -> i64 {
    let unit: ValkyrieSourceUnit = ValkyrieSourceUnit { package_name: "std", path: "float.v", source:
        "namespace std.primitive; " ++ types ++ r"""
imply Small { prefix `-`(self):Small{return self} }
[export] micro choose(x:Small):Small { match x { case 1.00048828125: return 1.00146484375 else: return x } }
[export] micro tiny():Small {return 5.9604644775390625e-8}
[export] micro negative():Small {return -2.98023223876953125e-8}
private micro unused():Small {return 65520.0}
""" }
    let parsed: ValkyrieModule = match test_parse_valkyrie(unit.path, unit.source) {
        case Fine(module): module
        case Fail(_): return -12
    }
    let mut analyzer: ValkyrieAnalyzer = ValkyrieAnalyzer::new([unit], [parsed])
    analyzer._demand = ValkyrieBodyDemand::from_package("std", LibraryExports)
    analyzer.configure_package_graph(["std"], [])
    if !analyzer.analyze() { return -13 }
    let mut source: ValkyrieModule = analyzer.modules()⁅0⁆
    let mut i: usize = 0
    while i < source.expressions.length() {
        let mut expression: ValkyrieExpression = source.expressions⁅i⁆
        match expression.kind {
            case FloatLiteral { value }: expression.kind = FloatLiteral { value: "erased" }
            else: ()
        }
        i = i + 1
    }
    source.patterns⁅0⁆.text = "erased"
    let modules: [HirModule] = analyzer.build_hir_modules()
    if analyzer.failed() || modules.length() != 1 { return -14 }
    let hir: HirModule = modules⁅0⁆
    let mut count: usize = 0
    i = 0
    while i < hir.expressions.length() {
        match hir.expressions⁅i⁆.kind {
            case FloatLiteral { value }: count = count + 1
            else: ()
        }
        i = i + 1
    }
    if count != 3 { return -15 }
    let lowered: MirLowerOutcome = mir_lower_hir_module(hir, type_table_for_module(hir.types))
    if !lowered.ok { return -16 }
    let mut constants: usize = 0
    let mut calls: usize = 0
    let mut seen: usize = 0
    let mut f: usize = 0
    while f < lowered.module.functions.length() {
        let method: MirFunction = lowered.module.functions⁅f⁆
        let mut block: usize = 0
        while block < method.blocks.length() {
            match method.blocks⁅block⁆.terminator {
                case LiteralBranch { value: subject, literal, then_target, else_target }:
                    match literal {
                        case PatternFloat { value }:
                            if value.format.precision != 11 || value.format.exponent_bits != 5
                                || value.bits.limbs⁅0⁆ != 15360 { return -20 }
                            seen = seen | 4
                        else: return -21
                    }
                else: ()
            }
            let mut index: usize = 0
            while index < method.blocks⁅block⁆.instructions.length() {
                let instruction: MirInstruction = method.blocks⁅block⁆.instructions⁅index⁆
                match instruction.kind {
                    case ConstFloat { value }:
                        if value.format.precision != 11 || value.format.exponent_bits != 5 { return -17 }
                        if value.bits.bit_length == 0 { seen = seen | 1 }
                        else if value.bits.limbs⁅0⁆ == 1 { seen = seen | 2 }
                        else if value.bits.limbs⁅0⁆ == 15362 { seen = seen | 8 }
                        else { return -18 }
                        constants = constants + 1
                    case InvokeDirect { declaration, arguments }: calls = calls + 1
                    else: ()
                }
                index = index + 1
            }
            block = block + 1
        }
        f = f + 1
    }
    if constants != 3 || calls != 1 || seen != 15 { return -19 }
    return 42
}

[test]
micro `floating literals and patterns use checked finite encodings`() {
    if checked_float_probe() != 42 { panic("floating literal facts were not preserved") }
}
