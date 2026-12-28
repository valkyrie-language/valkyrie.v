namespace std.data.text.valkyrie;

using std.data.text.valkyrie;
using std.data.text;
using std.types::{Option, Some};
using std.text::{encode_char_as_utf8};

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

[test]
micro test_valkyrie_stream_cache_replays_only_unchanged_suffix() -> unit {
    let cache: TextIncrementalCache<ValkyrieToken, ValkyrieLexerCheckpoint, GreenNode> = TextIncrementalCache::new(192, 192)
    let enabled: Option<TextIncrementalCache<ValkyrieToken, ValkyrieLexerCheckpoint, GreenNode>> = Some(cache)
    let original: utf8 = "let a = 1 # note\n<# block #>\nlet b = 2"
    let first: ValkyrieLexResult = lex_valkyrie_stream_with_cache(original, enabled)
    if first.diagnostics.length() != 0 || !valkyrie_stream_is_partitioned(first) {
        std::types::panic("cached stream must keep a partitioned lossless token stream")
    }
    if first.stream.significant_slots.length() + first.stream.trivia_slots.length() != first.tokens.length() {
        std::types::panic("stream slots must account for every rich token")
    }
    if valkyrie_stream_trivia_tokens(first).length() == 0 {
        std::types::panic("trivia channel must preserve comments and whitespace")
    }

    let edited: utf8 = "let a = 2 # note\n<# block #>\nlet b = 2"
    let second: ValkyrieLexResult = lex_valkyrie_stream_with_cache(edited, enabled)
    let full: ValkyrieLexResult = lex_valkyrie_lossless(edited)
    if second.diagnostics.length() != 0 || !valkyrie_stream_is_partitioned(second) || second.tokens.length() != full.tokens.length() {
        std::types::panic("incremental stream must match a full lossless scan")
    }
    let incremental_significant: [ValkyrieToken] = valkyrie_stream_significant_tokens(second)
    let full_significant: [ValkyrieToken] = valkyrie_stream_significant_tokens(full)
    if incremental_significant.length() != full_significant.length() {
        std::types::panic("incremental significant channel must match a full scan")
    }
    let mut index: usize = 0
    while index < full_significant.length() {
        let actual: ValkyrieToken = incremental_significant⁅index⁆
        let expected: ValkyrieToken = full_significant⁅index⁆
        if valkyrie_token_text(actual) != valkyrie_token_text(expected)
            || actual.span.start != expected.span.start || actual.span.stop != expected.span.stop
            || actual.line != expected.line || actual.column != expected.column {
            std::types::panic("cached significant tokens must retain current-source spans and positions")
        }
        index = index + 1
    }
    let incremental_trivia: [ValkyrieToken] = valkyrie_stream_trivia_tokens(second)
    let full_trivia: [ValkyrieToken] = valkyrie_stream_trivia_tokens(full)
    if incremental_trivia.length() != full_trivia.length() {
        std::types::panic("incremental trivia channel must match a full scan")
    }
    index = 0
    while index < full_trivia.length() {
        let actual: ValkyrieToken = incremental_trivia⁅index⁆
        let expected: ValkyrieToken = full_trivia⁅index⁆
        if valkyrie_token_text(actual) != valkyrie_token_text(expected)
            || actual.span.start != expected.span.start || actual.span.stop != expected.span.stop {
            std::types::panic("cached trivia tokens must preserve current-source slices and spans")
        }
        index = index + 1
    }
    let suffix_text: utf8 = "let b = 2"
    let suffix_anchor: usize = edited.byte_length() - suffix_text.byte_length()
    let suffix: Option<LexerCacheFragment<ValkyrieToken, ValkyrieLexerCheckpoint>> = cache.lookup_lexer_fragment(suffix_anchor)
    if !suffix.is_some() || suffix.unwrap().entry_state.source != original {
        std::types::panic("unchanged suffix fragment must be replayed instead of rewritten")
    }
}

[test]
micro test_valkyrie_parser_consumes_stream_and_keeps_trivia() -> unit {
    let source: utf8 = r"# lead" ++ "\n" ++ r"micro run() -> i32 {" ++ "\n    # inside\n    return 1 # tail\n" ++ r"}" ++ "\n"
    let lexed: ValkyrieLexResult = lex_valkyrie_stream(source)
    if lexed.diagnostics.length() != 0 || !valkyrie_stream_is_partitioned(lexed) {
        std::types::panic("parser input must be a partitioned lossless stream")
    }
    let mut parser: ValkyrieParser = ValkyrieParser::new("stream.v", source, lexed)
    let module: ValkyrieModule = parser.parse_module()
    if parser.failed() || module.functions.length() != 1 || module.functions⁅0⁆.name.name != "run" {
        std::types::panic("parser must consume the significant channel of the stream")
    }
    let stream: TokenStream<ValkyrieTokenKind> = parser.token_stream()
    if stream.significant_slots.length() + stream.trivia_slots.length() != parser.rich_token_count() {
        std::types::panic("parser must retain both stream channels")
    }
    let trivia: [ValkyrieToken] = parser.trivia_tokens()
    if trivia.length() == 0 || valkyrie_token_text(trivia⁅0⁆) != "# lead" {
        std::types::panic("parser must keep leading trivia available for CST construction")
    }

    # 插值表达式在解析中临时替换词法流，结束后必须恢复外层双通道。
    let quote: utf8 = encode_char_as_utf8('"')
    let quoted: utf8 = quote ++ r"x{1 + 2}y" ++ quote
    let interpolation_source: utf8 = r"micro run() -> i32 {" ++ "\n    return " ++ quoted ++ "\n" ++ r"}"
    let cache: TextIncrementalCache<ValkyrieToken, ValkyrieLexerCheckpoint, GreenNode> = TextIncrementalCache::new(64, 64)
    let enabled: Option<TextIncrementalCache<ValkyrieToken, ValkyrieLexerCheckpoint, GreenNode>> = Some(cache)
    match parse_valkyrie_with_cache("interp.v", interpolation_source, enabled) {
        case Fine(module):
            if module.functions.length() != 1 {
                std::types::panic("cached parsing through interpolation must produce one function")
            }
        case Fail(diagnostic):
            std::types::panic("cached parsing through interpolation must succeed")
    }
}
