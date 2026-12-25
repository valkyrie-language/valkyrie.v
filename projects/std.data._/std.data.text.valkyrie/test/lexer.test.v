namespace std.data.text.valkyrie.test;

using std.data.text.valkyrie;
using std.text::{encode_char_as_utf8};

[test]
micro lexer_preserves_unicode_lexemes_and_scalar_spans() -> unit {
    let quote: utf8 = encode_char_as_utf8('"')
    let quoted_text: utf8 = "r" ++ quote ++ "雪" ++ quote
    let source: utf8 = "# 😀\n`β😀` " ++ quoted_text ++ " === 1.5e-2"
    match lex_valkyrie(source) {
        case Fine(tokens):
            if tokens.length() != 5 { std::types::panic("expected four tokens and EOF") }
            let name: ValkyrieToken = tokens⁅0⁆
            let quoted: ValkyrieToken = tokens⁅1⁆
            let op: ValkyrieToken = tokens⁅2⁆
            let number: ValkyrieToken = tokens⁅3⁆
            let eof: ValkyrieToken = tokens⁅4⁆
            if name.text != "β😀" || name.span.start != 4 || name.span.stop != 8 || name.line != 2 || name.column != 1 {
                std::types::panic("backtick identifier must retain UTF-8 text and scalar coordinates")
            }
            if quoted.text != quoted_text || quoted.span.start != 9 || quoted.span.stop != 13 || quoted.column != 6 {
                std::types::panic("prefixed quote must retain its original lexeme")
            }
            if op.text != "===" || number.text != "1.5e-2" || !valkyrie_token_is_float(number) {
                std::types::panic("lookahead must preserve compound punctuation and float syntax")
            }
            if !valkyrie_token_is_eof(eof) || eof.span.start != 24 || eof.span.stop != 24 {
                std::types::panic("EOF must report the final scalar position")
            }
        case Fail(error):
            std::types::panic("valid UTF-8 source must lex")
    }
}
