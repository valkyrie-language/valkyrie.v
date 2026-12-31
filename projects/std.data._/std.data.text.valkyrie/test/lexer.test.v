namespace std.data.text.valkyrie.test;

using std.data.text.valkyrie;
using std.text::{encode_char_as_utf8};

[test]
micro lexer_preserves_unicode_lexemes_and_scalar_spans() -> unit {
    let quote: utf8 = encode_char_as_utf8('"')
    let quoted_text: utf8 = "r" ++ quote ++ "雪" ++ quote
    let source: utf8 = "# 😀\n`β😀` " ++ quoted_text ++ " === 1.5e-2"
    match test_lex_valkyrie(source) {
        case Fine(tokens):
            if tokens.length() != 5 { std::types::panic("expected four tokens and EOF") }
            let name: ValkyrieToken = tokens⁅0⁆
            let quoted: ValkyrieToken = tokens⁅1⁆
            let op: ValkyrieToken = tokens⁅2⁆
            let number: ValkyrieToken = tokens⁅3⁆
            let eof: ValkyrieToken = tokens⁅4⁆
            if valkyrie_token_text(name) != "β😀" || name.span.start != 4 || name.span.stop != 8 || name.line != 2 || name.column != 1 {
                std::types::panic("backtick identifier must retain UTF-8 text and scalar coordinates")
            }
            if valkyrie_token_raw_text(name) != "`β😀`" || !name.backtick {
                std::types::panic("backtick identifier must retain raw delimiters and ordinary-name identity")
            }
            if valkyrie_token_text(quoted) != quoted_text || quoted.span.start != 9 || quoted.span.stop != 13 || quoted.column != 6 {
                std::types::panic("prefixed quote must retain its original lexeme")
            }
            if valkyrie_token_text(op) != "===" || valkyrie_token_text(number) != "1.5e-2" || !valkyrie_token_is_float(number) {
                std::types::panic("lookahead must preserve compound punctuation and float syntax")
            }
            if !valkyrie_token_is_eof(eof) || eof.span.start != 24 || eof.span.stop != 24 {
                std::types::panic("EOF must report the final scalar position")
            }
        case Fail(error):
            std::types::panic("valid UTF-8 source must lex")
    }
}

[test]
micro lexer_exposes_trivia_and_recovers_after_illegal_unit() -> unit {
    let source: utf8 = "let x = 1 # note\n<# block #> ¥ after"
    let lexed: ValkyrieLexResult = test_lex_lossless(source)
    if lexed.diagnostics.length() != 1 || lexed.diagnostics⁅0⁆.code != "valkyrie.parse.lex_unknown" {
        std::types::panic("illegal unit must produce one structured diagnostic and scanning must continue")
    }
    let tokens: [ValkyrieToken] = lexed.tokens
    if tokens.length() == 0 {
        std::types::panic("lossless lexing must produce tokens")
    }
    let mut trivia_count: usize = 0
    let mut invalid_count: usize = 0
    let mut significant_count: usize = 0
    let mut saw_after: bool = false
    let mut previous_stop: usize = 0
    let mut index: usize = 0
    while index < tokens.length() {
        let token: ValkyrieToken = tokens⁅index⁆
        if token.span.start != previous_stop {
            std::types::panic("lossless tokens must cover the source without gaps or overlap")
        }
        previous_stop = token.span.stop
        if valkyrie_token_is_trivia(token) {
            trivia_count = trivia_count + 1
        }
        else {
            significant_count = significant_count + 1
        }
        if valkyrie_token_is_invalid(token) {
            invalid_count = invalid_count + 1
            if valkyrie_token_raw_text(token) != "¥" {
                std::types::panic("illegal unit token must retain its original source slice")
            }
        }
        if valkyrie_token_is_identifier(token) && valkyrie_token_text(token) == "after" {
            saw_after = true
        }
        index = index + 1
    }
    let eof: ValkyrieToken = tokens⁅tokens.length() - 1⁆
    if trivia_count == 0 || invalid_count != 1 || !saw_after || significant_count != 7 {
        std::types::panic("trivia and recovery tokens must remain queryable after an illegal unit")
    }
    if !valkyrie_token_is_eof(eof) || eof.span.start != source.length() {
        std::types::panic("EOF must close the lossless stream at the final scalar position")
    }

    let unclosed: ValkyrieLexResult = test_lex_lossless("<# open")
    if unclosed.diagnostics.length() != 1 || unclosed.diagnostics⁅0⁆.code != "valkyrie.parse.lex_block_comment" {
        std::types::panic("unterminated block comment must report a diagnostic")
    }
    let unclosed_tokens: [ValkyrieToken] = unclosed.tokens
    if unclosed_tokens.length() < 2 || !valkyrie_token_is_invalid(unclosed_tokens⁅0⁆) {
        std::types::panic("unterminated block comment must leave an invalid token before EOF")
    }
    if !valkyrie_token_is_eof(unclosed_tokens⁅unclosed_tokens.length() - 1⁆) {
        std::types::panic("unterminated input must still end with EOF")
    }

    let normalized: ValkyrieLexResult = test_lex_lossless("a∧b")
    let normalized_tokens: [ValkyrieToken] = normalized.tokens
    let and_token: ValkyrieToken = normalized_tokens⁅1⁆
    if valkyrie_token_text(and_token) != "&&" || valkyrie_token_raw_text(and_token) != "∧" {
        std::types::panic("normalized operator spelling must keep raw punctuation recoverable")
    }
}

[test]
micro lexeme_comparison_preserves_normalized_and_source_spellings() -> unit {
    let lexed: ValkyrieLexResult = test_lex_lossless("⸬ ∧ ∨ `雪😀` let letter")
    let tokens: [ValkyrieToken] = valkyrie_stream_significant_tokens(lexed)
    if tokens.length() != 7 || lexed.diagnostics.length() != 0 {
        std::types::panic("the fixture must contain six significant tokens and EOF")
    }
    if !valkyrie_token_has_spelling(tokens⁅0⁆, "::") || valkyrie_token_has_spelling(tokens⁅0⁆, "⸬")
        || !valkyrie_token_has_spelling(tokens⁅1⁆, "&&") || !valkyrie_token_has_spelling(tokens⁅2⁆, "||")
        || valkyrie_token_raw_text(tokens⁅0⁆) != "⸬" {
        std::types::panic("spelling predicates must normalize operator aliases while preserving raw text")
    }
    if !valkyrie_token_has_spelling(tokens⁅3⁆, "雪😀") || valkyrie_token_has_spelling(tokens⁅3⁆, "`雪😀`")
        || !valkyrie_token_has_spelling(tokens⁅4⁆, "let") || valkyrie_token_has_spelling(tokens⁅5⁆, "let")
        || !valkyrie_token_has_spelling(tokens⁅6⁆, "") || valkyrie_token_has_spelling(tokens⁅6⁆, "let") {
        std::types::panic("comparison must use the exact lexeme, excluding backticks and retaining empty EOF")
    }
}
