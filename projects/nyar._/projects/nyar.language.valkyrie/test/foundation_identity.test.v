namespace nyar.language.valkyrie.test;

using nyar;
using nyar.language.valkyrie;
using nyar.language.valkyrie.hir;
using nyar.language.valkyrie.mir;
using nyar.language.valkyrie.type_table;
using std.data.text.valkyrie;
using std.types.{Fine, Fail};

micro foundation_fixture(package: utf8, source: utf8) -> ValkyrieCompileResult {
    return valkyrie_run_frontend([ValkyrieSourceUnit { package_name: package, path: "example.v", source: source }])
}

micro foundation_identity_probe() -> i64 {
    let fake: utf8 = r"namespace std.primitive; structure bool {} micro e():bool { return true }"
    if foundation_fixture("std", fake).error.code != "valkyrie.typecheck.literal_domain" { return -1 }
    let real: utf8 = r"namespace std.primitive; [primitive(logic.boolean())] structure Flag {} "
    let body: utf8 = r"micro e():Flag { return true }"
    if foundation_fixture("other", real ++ body).error.code != "valkyrie.typecheck.literal_domain" { return -2 }
    if foundation_fixture("std", real ++ r"[primitive(logic.boolean())] structure More {} " ++ body).error.code != "valkyrie.typecheck.literal_domain" { return -3 }
    let unit: ValkyrieSourceUnit = ValkyrieSourceUnit { package_name: "std", path: "facts.v", source: real ++ r"""
[primitive(core.unit_value())] structure Empty {}
[primitive(core.null_value())] structure Nil {}
[primitive(text.character())] structure Scalar {}
[primitive(text.utf8_value())] structure Letters {}
type Alias = Scalar;
micro run():Flag {
    let a: Empty = if true { } else { () }
    let b = null
    let c = 'x'
    let d = "hello"
    let e: Alias = "y"
    return true
}
""" }
    let parsed: ValkyrieModule = match test_parse_valkyrie(unit.path, unit.source) {
        case Fine(module): module
        case Fail(_): return -4
    }
    let mut analyzer: ValkyrieAnalyzer = ValkyrieAnalyzer::new([unit], [parsed])
    analyzer.configure_package_graph(["std"], [])
    if !analyzer.analyze() { return -5 }
    let mut facts: ValkyrieModuleAnnotation = analyzer.annotations()⁅0⁆
    let mut count: usize = 0
    let mut i: usize = 0
    while i < parsed.expressions.length() {
        let checked: bool = match parsed.expressions⁅i⁆.kind {
            case StringLiteral { value, quote, quote_prefix, template }: true
            case BoolLiteral { value }: true
            case NullLiteral | UnitLiteral: true
            else: false
        }
        if checked {
            let ty: ValkyrieCheckedType = facts.expr_types⁅i⁆
            if ty.identity.is_none() { return -6 }
            facts.expr_types⁅i⁆ = ValkyrieCheckedType { syntax: "erased", identity: ty.identity }
            count = count + 1
        }
        i = i + 1
    }
    if count != 7 { return -7 }
    let modules: [HirModule] = analyzer.build_hir_modules()
    if analyzer.failed() || modules.length() != 1 { return -8 }
    let hir: HirModule = modules⁅0⁆
    let mut chars: usize = 0
    let mut seen: usize = 0
    i = 0
    while i < hir.expressions.length() {
        let expr: HirExpr = hir.expressions⁅i⁆
        if facts.expr_types⁅i⁆.syntax != "erased" {
            i = i + 1
            continue
        }
        if analyzer.annotations()⁅0⁆.expr_types⁅i⁆.syntax != "erased" { return -20 }
        seen = seen + 1
        match expr.kind {
            case CharLiteral { value }:
                if !type_table_is_char(hir.types, expr.ty) { return -9 }
                chars = chars + 1
            case StringLiteral { value }: if !type_table_is_utf8(hir.types, expr.ty) { return -10 }
            case BoolLiteral { value }: if !type_table_is_bool(hir.types, expr.ty) { return -11 }
            case UnitLiteral: if !hir.types.unit_values.contains(type_model(hir.types, expr.ty)) { return -12 }
            case NullLiteral: if !hir.types.null_values.contains(type_model(hir.types, expr.ty)) { return -13 }
            else: return -21
        }
        i = i + 1
    }
    if chars != 2 || seen != 7 { return -14 }
    return 42
}

# Matching is independent of both a default boolean and the user's equality implementation.
micro literal_branch_probe() -> i64 {
    let compiled: ValkyrieCompileResult = foundation_fixture("sample", r"""namespace sample;
[primitive(logic.boolean())] structure Flag {}
imply Flag { infix `==`(self, other:Flag):Flag { match self { case true: return other else: return self } } }
micro same(x:Flag, y:Flag):Flag { return x == y }
""")
    if !compiled.success || compiled.hir_modules.length() != 1 || compiled.mir_modules.length() != 1 { return -15 }
    let hir: HirModule = compiled.hir_modules⁅0⁆
    if hir.match_patterns.length() != 1 || hir.match_patterns⁅0⁆.literal.is_none() { return -16 }
    match hir.match_patterns⁅0⁆.literal.unwrap() {
        case PatternBool { value }: if !value { return -17 }
        else: return -17
    }
    let mir: MirModule = compiled.mir_modules⁅0⁆
    let mut calls: usize = 0
    let mut branches: usize = 0
    let mut f: usize = 0
    while f < mir.functions.length() {
        let method: MirFunction = mir.functions⁅f⁆
        let mut b: usize = 0
        while b < method.blocks.length() {
            let block: MirBlock = method.blocks⁅b⁆
            match block.terminator {
                case LiteralBranch { value: subject, literal, then_target, else_target }:
                    if method.name != "==" { return -18 }
                    match literal {
                        case PatternBool { value }: if !value { return -18 }
                        else: return -18
                    }
                    branches = branches + 1
                else: ()
            }
            let mut i: usize = 0
            while i < block.instructions.length() {
                match block.instructions⁅i⁆.kind {
                    case InvokeDirect { declaration, arguments }:
                        if method.name != "same" || arguments.length() != 2 { return -19 }
                        calls = calls + 1
                    else: ()
                }
                i = i + 1
            }
            b = b + 1
        }
        f = f + 1
    }
    if calls != 1 || branches != 1 { return -20 }
    return 42
}

[test]
micro `foundation literals keep bound declarations after erasing display names`() {
    if foundation_identity_probe() != 42 { panic("foundation identity lost") }
}

[test]
micro `literal patterns inside equality do not call the operator recursively`() {
    if literal_branch_probe() != 42 { panic("pattern and equality were not independent") }
}

[test]
micro `an unsigned alias uses only declared infix equality`() {
    let types: utf8 = r"namespace sample; [primitive(integer.unsigned(64))] structure Word {} type Count = Word; "
    let invocation: utf8 = r"micro check(x:Count):Word { return x == 0 }"
    let ordinary: utf8 = r"imply Word { micro `==`(self, rhs:Self):Word { return self } } "
    let infix_body: utf8 = r"imply Word { infix `==`(self, rhs:Self):Word { return self } } "
    let explicit: utf8 = r"micro check(x:Count):Word { return x.`==`(0) }"
    if foundation_fixture("sample", types ++ invocation).error.code != "valkyrie.typecheck.unresolved_method" { panic("implicit equality") }
    if foundation_fixture("sample", types ++ ordinary ++ invocation).error.code != "valkyrie.typecheck.unresolved_method" { panic("ordinary equality") }
    if !foundation_fixture("sample", types ++ infix_body ++ invocation).success { panic("missing infix binding") }
    if !foundation_fixture("sample", types ++ infix_body ++ explicit).success { panic("missing explicit binding") }
}
