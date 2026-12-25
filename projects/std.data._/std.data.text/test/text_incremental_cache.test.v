namespace std.data.text;

using std.data.text;
using std.types::{Option};
using std.diagnostic::{new_span};

[test]
micro test_text_incremental_cache_shares_a_bounded_scope() -> unit {
    let mut cache: TextIncrementalCache<u32, u32, GreenNode> = TextIncrementalCache::new(4, 3)
    let fragment: LexerCacheFragment<u32, u32> = LexerCacheFragment {
        entry_state: 0,
        exit_state: 1,
        tokens: [9],
        consumed: new_span(0, 1),
        examined: new_span(0, 2),
        observed_end_of_input: false
    }
    cache.store_lexer_fragment(0, fragment)
    cache.store_lexer_fragment(1, fragment)
    if !(!cache.lookup_lexer_fragment(0).is_some()) {
        std::types::panic("cache invariant failed: !cache.lookup_lexer_fragment(0).is_some()")
    }
    if !(cache.lookup_lexer_fragment(1).is_some()) {
        std::types::panic("cache invariant failed: cache.lookup_lexer_fragment(1).is_some()")
    }

    let mut builder: GreenBuilder = GreenBuilder::new()
    let rule: ParserRuleIdentity = ParserRuleIdentity { index: 0 }
    builder.begin_rule(rule)
    builder.leaf(4)
    let node: GreenNode = builder.finish_node()
    cache.store_parser_rule(ParserCachedRule { rule: rule, start: 0, consumed: 1, examined_end: 1, subtree: node })
    cache.store_builder_result(0, node)
    let retained: Option<GreenNode> = cache.lookup_builder_result(0)
    if !(retained.is_some()) {
        std::types::panic("cache invariant failed: retained.is_some()")
    }
    if !(cache.entry_count() == 3) {
        std::types::panic("cache invariant failed: cache.entry_count() == 3")
    }

    if !(!cache.advance_version(3, 5, 1)) {
        std::types::panic("cache invariant failed: !cache.advance_version(3, 5, 1)")
    }
    if !(cache.advance_version(4, 5, 1)) {
        std::types::panic("cache invariant failed: cache.advance_version(4, 5, 1)")
    }
    if !(cache.version() == 5) {
        std::types::panic("cache invariant failed: cache.version() == 5")
    }
    if !(!cache.lookup_lexer_fragment(1).is_some()) {
        std::types::panic("cache invariant failed: !cache.lookup_lexer_fragment(1).is_some()")
    }
    if !(cache.lookup_parser_rule(rule, 0).is_some()) {
        std::types::panic("cache invariant failed: cache.lookup_parser_rule(rule, 0).is_some()")
    }
    if !(cache.lookup_builder_result(0).is_some()) {
        std::types::panic("cache invariant failed: cache.lookup_builder_result(0).is_some()")
    }
    if !(cache.advance_version(5, 6, 0)) {
        std::types::panic("cache invariant failed: cache.advance_version(5, 6, 0)")
    }
    if !(!cache.lookup_parser_rule(rule, 0).is_some()) {
        std::types::panic("cache invariant failed: !cache.lookup_parser_rule(rule, 0).is_some()")
    }

    cache.store_builder_result(1, node)
    if !(!cache.lookup_builder_result(0).is_some()) {
        std::types::panic("cache invariant failed: !cache.lookup_builder_result(0).is_some()")
    }
    if !(retained.unwrap().text_length == 4) {
        std::types::panic("cache invariant failed: retained.unwrap().text_length == 4")
    }
    let tree: GreenTree = builder.build()
    if !(green_tree_text_length(tree) == 4) {
        std::types::panic("cache invariant failed: green_tree_text_length(tree) == 4")
    }
}
