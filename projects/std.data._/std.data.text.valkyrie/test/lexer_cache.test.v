namespace std.data.text.valkyrie;

using std.data.text.valkyrie;
using std.data.text;
using std.types::{Option, Some};

[test]
micro test_valkyrie_lexer_cache_checks_multiline_comment_observations() -> unit {
    let cache: TextIncrementalCache<ValkyrieToken, ValkyrieLexerCheckpoint, GreenNode> = TextIncrementalCache::new(192, 192)
    let enabled: Option<TextIncrementalCache<ValkyrieToken, ValkyrieLexerCheckpoint, GreenNode>> = Some(cache)
    let original: utf8 = "<#\ninside\n#>\noutside"
    match lex_valkyrie_with_cache(original, enabled) {
        case Fine(tokens):
            if tokens.length() != 2 || valkyrie_token_text(tokens⁅0⁆) != "outside" {
                std::types::panic("the multiline comment must hide its contents")
            }
        case Fail(diagnostic):
            std::types::panic("the original source must scan")
    }
    if !cache.lookup_lexer_fragment(0).is_some() {
        std::types::panic("the production scanner must record the comment checkpoint")
    }
    let suffix_text: utf8 = "outside"
    let suffix_anchor: usize = original.byte_length() - suffix_text.byte_length()

    # Submit a changed snapshot while old candidates are still in the cache.
    let edited: utf8 = "  \ninside\n#>\noutside"
    match lex_valkyrie_with_cache(edited, enabled) {
        case Fine(incremental):
            match lex_valkyrie(edited) {
                case Fine(full):
                    if incremental.length() != 3 || incremental.length() != full.length() || valkyrie_token_text(incremental⁅0⁆) != "inside" {
                        std::types::panic("editing the opener must expose the comment contents")
                    }
                    let mut index: usize = 0
                    while index < full.length() {
                        let actual: ValkyrieToken = incremental⁅index⁆
                        let expected: ValkyrieToken = full⁅index⁆
                        if valkyrie_token_text(actual) != valkyrie_token_text(expected) || actual.span.start != expected.span.start || actual.span.stop != expected.span.stop
                            || actual.line != expected.line || actual.column != expected.column
                            || valkyrie_token_is_identifier(actual) != valkyrie_token_is_identifier(expected) {
                            std::types::panic("cached tokens must have the same text and source positions as a full scan")
                        }
                        index = index + 1
                    }
                case Fail(diagnostic):
                    std::types::panic("the edited source must scan in batch mode")
            }
        case Fail(diagnostic):
            std::types::panic("the edited source must scan with a cache")
    }
    let suffix: Option<LexerCacheFragment<ValkyrieToken, ValkyrieLexerCheckpoint>> = cache.lookup_lexer_fragment(suffix_anchor)
    if !suffix.is_some() || suffix.unwrap().entry_state.source != original {
        std::types::panic("the unchanged suffix checkpoint must be reused without storing a new fragment")
    }
}

[test]
micro test_valkyrie_lexer_cache_invalidates_end_of_input_lookahead() -> unit {
    let cache: TextIncrementalCache<ValkyrieToken, ValkyrieLexerCheckpoint, GreenNode> = TextIncrementalCache::new(1, 24)
    let enabled: Option<TextIncrementalCache<ValkyrieToken, ValkyrieLexerCheckpoint, GreenNode>> = Some(cache)
    match lex_valkyrie_with_cache("=", enabled) {
        case Fine(tokens):
            if tokens.length() != 2 || valkyrie_token_text(tokens⁅0⁆) != "=" {
                std::types::panic("expected a single equals token")
            }
        case Fail(diagnostic):
            std::types::panic("a single equals sign must scan")
    }
    match lex_valkyrie_with_cache("===", enabled) {
        case Fine(tokens):
            if tokens.length() != 2 || valkyrie_token_text(tokens⁅0⁆) != "===" || tokens⁅0⁆.span.stop != 3 {
                std::types::panic("the observed end of input must invalidate the single equals token")
            }
        case Fail(diagnostic):
            std::types::panic("a triple equals sign must scan")
    }
}
