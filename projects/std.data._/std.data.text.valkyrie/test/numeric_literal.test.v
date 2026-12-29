namespace std.data.text.valkyrie.test;

using std.data.text.valkyrie;
using std.types.{Fine, Fail};

micro number_syntax_probe() -> i64 {
    match test_lex_valkyrie("-1.25e-2_f24 12f80 34_f16 0xff32 0b1_0_u8 0x1e+2 0o7i8 1..2") {
        case Fail(_): return -1
        case Fine(tokens):
            if tokens.length() != 14 || valkyrie_token_text(tokens⁅0⁆) != "-" { return -2 }
            if !valkyrie_token_is_float(tokens⁅1⁆) || valkyrie_token_text(tokens⁅1⁆) != "1.25e-2_f24" { return -3 }
            if !valkyrie_token_is_float(tokens⁅2⁆) || valkyrie_token_text(tokens⁅2⁆) != "12f80" { return -4 }
            if !valkyrie_token_is_float(tokens⁅3⁆) || valkyrie_token_text(tokens⁅3⁆) != "34_f16" { return -5 }
            if !valkyrie_token_is_integer(tokens⁅4⁆) || valkyrie_token_text(tokens⁅4⁆) != "0xff32" { return -6 }
            if !valkyrie_token_is_integer(tokens⁅5⁆) || valkyrie_token_text(tokens⁅5⁆) != "0b1_0_u8" { return -7 }
            if valkyrie_token_text(tokens⁅6⁆) != "0x1e" || valkyrie_token_text(tokens⁅7⁆) != "+" || valkyrie_token_text(tokens⁅8⁆) != "2" { return -8 }
            if valkyrie_token_text(tokens⁅9⁆) != "0o7i8" || valkyrie_token_text(tokens⁅11⁆) != ".." || !valkyrie_token_is_eof(tokens⁅13⁆) { return -9 }
    }
    let source: utf8 = r'''micro sign() { return -1.25e+2f24 }
micro select(x: Number) { match x { case 2f24: return 1 else: return 0 } }'''
    match test_parse_valkyrie("numbers.v", source) {
        case Fail(_): return -10
        case Fine(module):
            if module.expressions.length() < 2 || module.patterns.length() == 0 { return -11 }
            match module.expressions⁅1⁆.kind {
                case PrefixCall { spelling, operator_span, operand }:
                    if spelling != "-" || operator_span.stop != operator_span.start + 1 { return -12 }
                    match module.expressions⁅operand as usize⁆.kind {
                        case FloatLiteral { value }:
                            if value != "1.25e+2f24" { return -13 }
                        else: return -14
                    }
                else: return -15
            }
            let pattern: ValkyriePattern = module.patterns⁅0⁆
            if !valkyrie_pattern_is_literal(pattern) || pattern.text != "2f24" { return -16 }
            match pattern.token_kind {
                case Float: return 42
                else: return -17
            }
    }
}

[test]
micro numeric_tokens_keep_exponent_and_suffix_in_expressions_and_patterns() {
    if number_syntax_probe() != 42 { panic("numeric token crossed a syntax boundary") }
}
