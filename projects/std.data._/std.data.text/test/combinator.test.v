namespace std.data.text;

using std.data.text;
using std.types::{Option, Some, None};

class ObservedParserCache {
    result: Option<ParserCachedRule>
    stores: usize
}

imply ObservedParserCache: ParserCache {
    micro lookup_parser_rule(self, rule: ParserRuleIdentity, start: usize) -> Option<ParserCachedRule> {
        if self.result.is_some() {
            let entry: ParserCachedRule = self.result.unwrap()
            if entry.rule.index == rule.index && entry.start == start {
                return self.result
            }
        }
        return None
    }

    micro store_parser_rule(mut self, entry: ParserCachedRule) -> unit {
        self.result = Some(entry)
        self.stores = self.stores + 1
    }
}

# 组合子语义回归：回溯、提交、空重复、未定义规则、最远错误与缓存命中。

structure TestParserToken {
    kind: utf8
    text: utf8
    start: usize
    stop: usize
}

micro test_token(kind: utf8, text: utf8, start: usize, stop: usize) -> TestParserToken {
    return TestParserToken { kind: kind, text: text, start: start, stop: stop }
}

micro test_token_spelling(token: TestParserToken) -> utf8 { return token.text }
micro test_token_length(token: TestParserToken) -> usize { return token.stop - token.start }
micro test_token_keyword(token: TestParserToken) -> bool { return token.kind == "word" }
micro test_token_symbol(token: TestParserToken) -> bool { return token.kind == "punct" }
micro test_token_end(token: TestParserToken) -> bool { return token.kind == "end" }
micro test_token_category(token: TestParserToken) -> usize { return 0 }

micro test_token_view(tokens: [TestParserToken]) -> ParserTokenView<TestParserToken> {
    return parser_token_view::<TestParserToken>(tokens, test_token_spelling, test_token_length, test_token_keyword, test_token_symbol, test_token_end)
}

[test]
micro test_choice_attempt_allows_fallback() -> unit {
    let mut builder: GrammarBuilder = GrammarBuilder::new()
    let a: i32 = builder.literal("a")
    let x: i32 = builder.literal("x")
    let b: i32 = builder.literal("b")
    let attempted: i32 = builder.attempt(builder.sequence([a, x]))
    let fallback: i32 = builder.sequence([a, b])
    let _root: ParserRuleIdentity = builder.rule("root", builder.choose([attempted, fallback]))
    let grammar: Grammar = builder.build()
    let tokens: [TestParserToken] = [test_token("literal", "a", 0, 1), test_token("literal", "b", 1, 2)]
    let result: ParseRunResult = run_parser_from(grammar, test_token_view(tokens), test_token_category, _root, 0)
    if !result.ok || result.next != 2 {
        std::types::panic("attempt must roll back and let later choice branch match")
    }
}

[test]
micro test_choice_commit_stops_fallback() -> unit {
    let mut builder: GrammarBuilder = GrammarBuilder::new()
    let a: i32 = builder.literal("a")
    let x: i32 = builder.literal("x")
    let b: i32 = builder.literal("b")
    let committed: i32 = builder.sequence([builder.commit(a), x])
    let fallback: i32 = builder.sequence([a, b])
    let _root: ParserRuleIdentity = builder.rule("root", builder.choose([committed, fallback]))
    let grammar: Grammar = builder.build()
    let tokens: [TestParserToken] = [test_token("literal", "a", 0, 1), test_token("literal", "b", 1, 2)]
    let result: ParseRunResult = run_parser_from(grammar, test_token_view(tokens), test_token_category, _root, 0)
    if result.ok || result.next != 0 {
        std::types::panic("commit failure must stop choice and roll back consumed tokens")
    }
}

[test]
micro test_many_rejects_empty_consumption() -> unit {
    let mut builder: GrammarBuilder = GrammarBuilder::new()
    let optional_a: i32 = builder.optional(builder.literal("a"))
    let _root: ParserRuleIdentity = builder.rule("root", builder.many(optional_a))
    let grammar: Grammar = builder.build()
    let result: ParseRunResult = run_parser_from(grammar, test_token_view([]), test_token_category, ParserRuleIdentity { index: 0 }, 0)
    if !result.ok {
        std::types::panic("many of non-consuming matcher must terminate successfully")
    }
    if result.diagnostics.length() == 0 || result.diagnostics⁅0⁆.code != "PARSE_REPETITION" {
        std::types::panic("empty repetition must record stable diagnostic")
    }
}

[test]
micro test_invalid_node_index_is_not_plain_mismatch() -> unit {
    let nodes: [ParserNode] = [parser_instruction_sequence([-1])]
    let rules: [ParserRule] = [ParserRule { name: "root", node: 0 }]
    let grammar: Grammar = Grammar { nodes: nodes, rules: rules }
    let result: ParseRunResult = run_parser_from(grammar, test_token_view([]), test_token_category, ParserRuleIdentity { index: 0 }, 0)
    if result.ok {
        std::types::panic("invalid node index must fail")
    }
    let mut found: bool = false
    let mut index: usize = 0
    while index < result.diagnostics.length() {
        if result.diagnostics⁅index⁆.code == "PARSE_INVALID_NODE" {
            found = true
        }
        index = index + 1
    }
    if !found {
        std::types::panic("invalid node index must record stable diagnostic")
    }
}

[test]
micro test_undefined_reference_is_rejected() -> unit {
    let mut builder: GrammarBuilder = GrammarBuilder::new()
    let _root: ParserRuleIdentity = builder.rule("root", builder.reference(ParserRuleIdentity { index: 42 }))
    let grammar: Grammar = builder.build()
    let result: ParseRunResult = run_parser_from(grammar, test_token_view([]), test_token_category, ParserRuleIdentity { index: 0 }, 0)
    if result.ok || result.diagnostics.length() == 0 || result.diagnostics⁅0⁆.code != "PARSE_RULE" {
        std::types::panic("undefined rule reference must fail with PARSE_RULE")
    }
}

[test]
micro test_failure_rolls_back_and_tracks_furthest() -> unit {
    let mut builder: GrammarBuilder = GrammarBuilder::new()
    let sequence_node: i32 = builder.sequence([builder.literal("a"), builder.literal("x")])
    let _root: ParserRuleIdentity = builder.rule("root", sequence_node)
    let grammar: Grammar = builder.build()
    let tokens: [TestParserToken] = [test_token("literal", "a", 0, 1), test_token("literal", "b", 1, 2)]
    let result: ParseRunResult = run_parser_from(grammar, test_token_view(tokens), test_token_category, _root, 0)
    if result.ok {
        std::types::panic("sequence with mismatching second literal must fail")
    }
    if result.next != 0 {
        std::types::panic("failed sequence must roll back consumed token")
    }
    if result.examined_end < 2 {
        std::types::panic("failure must record furthest examined token")
    }
    if result.diagnostics.length() == 0 || result.diagnostics⁅0⁆.code != "PARSE_UNEXPECTED" {
        std::types::panic("failed rule must record unexpected diagnostic")
    }
}

[test]
micro test_rule_cache_invalidation_after_edit_matches_full_parse() -> unit {
    let mut builder: GrammarBuilder = GrammarBuilder::new()
    let sequence_node: i32 = builder.sequence([builder.literal("a"), builder.literal("b")])
    let _root: ParserRuleIdentity = builder.rule("root", sequence_node)
    let grammar: Grammar = builder.build()
    let old_tokens: [TestParserToken] = [test_token("literal", "a", 0, 1), test_token("literal", "b", 1, 2)]
    let rule_cache: ParserRuleCache = ParserRuleCache::new(64)
    let old_result: ParseRunResult = run_parser_incremental_from(grammar, test_token_view(old_tokens), test_token_category, _root, rule_cache, 0)
    if !old_result.ok || old_result.next != 2 {
        std::types::panic("initial incremental parse must succeed")
    }
    rule_cache.invalidate(1)
    let new_tokens: [TestParserToken] = [test_token("literal", "a", 0, 1), test_token("literal", "c", 1, 2)]
    let incremental: ParseRunResult = run_parser_incremental_from(grammar, test_token_view(new_tokens), test_token_category, _root, rule_cache, 0)
    let full: ParseRunResult = run_parser_from(grammar, test_token_view(new_tokens), test_token_category, _root, 0)
    if incremental.ok || full.ok {
        std::types::panic("edited token stream must fail in both modes")
    }
    if incremental.next != full.next || incremental.examined_end != full.examined_end {
        std::types::panic("incremental result after invalidation must match full parse")
    }
}

[test]
micro test_delimited_rollback_on_invalid_separator() -> unit {
    let mut builder: GrammarBuilder = GrammarBuilder::new()
    let item: i32 = builder.literal("a")
    let comma: i32 = builder.literal(",")
    let separated: i32 = builder.separated_by(item, comma, false)
    let delimited: i32 = builder.delimited_by(separated, builder.literal("("), builder.literal(")"))
    let _root: ParserRuleIdentity = builder.rule("root", delimited)
    let grammar: Grammar = builder.build()
    let valid_tokens: [TestParserToken] = [
        test_token("literal", "(", 0, 1),
        test_token("literal", "a", 1, 2),
        test_token("literal", ",", 2, 3),
        test_token("literal", "a", 3, 4),
        test_token("literal", ")", 4, 5)
    ]
    let valid: ParseRunResult = run_parser_from(grammar, test_token_view(valid_tokens), test_token_category, _root, 0)
    if !valid.ok || valid.next != 5 {
        std::types::panic("delimited separated list must parse")
    }
    let invalid_tokens: [TestParserToken] = [
        test_token("literal", "(", 0, 1),
        test_token("literal", "a", 1, 2),
        test_token("literal", ",", 2, 3),
        test_token("literal", ")", 3, 4)
    ]
    let invalid: ParseRunResult = run_parser_from(grammar, test_token_view(invalid_tokens), test_token_category, _root, 0)
    if invalid.ok || invalid.next != 0 {
        std::types::panic("trailing separator without allow_trailing must roll back whole delimited node")
    }
}

[test]
micro test_expected_message_and_named_tree() -> unit {
    let mut builder: GrammarBuilder = GrammarBuilder::new()
    let pair: i32 = builder.named(ParserSyntaxKind { index: 1 }, builder.sequence([builder.literal("a"), builder.literal("b")]))
    let _root: ParserRuleIdentity = builder.rule("root", builder.expected(pair, "expected pair"))
    let grammar: Grammar = builder.build()
    let good_tokens: [TestParserToken] = [test_token("literal", "a", 0, 1), test_token("literal", "b", 1, 2)]
    let good: ParseRunResult = run_parser_from(grammar, test_token_view(good_tokens), test_token_category, _root, 0)
    if !good.ok || good.root.is_none() || good.root.unwrap().children.length() != 1 {
        std::types::panic("named pair must produce named root tree node")
    }
    let bad_tokens: [TestParserToken] = [test_token("literal", "a", 0, 1), test_token("literal", "c", 1, 2)]
    let bad: ParseRunResult = run_parser_from(grammar, test_token_view(bad_tokens), test_token_category, _root, 0)
    if bad.ok || bad.diagnostics.length() == 0 || bad.diagnostics⁅0⁆.code != "PARSE_EXPECTED" {
        std::types::panic("expected wrapper must emit PARSE_EXPECTED diagnostic")
    }
    if bad.diagnostics⁅0⁆.message != "expected pair" {
        std::types::panic("expected wrapper must keep custom message")
    }
}

[test]
micro test_lookahead_and_not_followed_by_do_not_consume() -> unit {
    let mut builder: GrammarBuilder = GrammarBuilder::new()
    let a: i32 = builder.literal("a")
    let b: i32 = builder.literal("b")
    let body: i32 = builder.sequence([builder.lookahead(a), a, builder.not_followed_by(b)])
    let _root: ParserRuleIdentity = builder.rule("root", body)
    let grammar: Grammar = builder.build()
    let ok_tokens: [TestParserToken] = [test_token("literal", "a", 0, 1)]
    let ok: ParseRunResult = run_parser_from(grammar, test_token_view(ok_tokens), test_token_category, _root, 0)
    if !ok.ok || ok.next != 1 {
        std::types::panic("lookahead and not_followed_by must not consume tokens")
    }
    let blocked_tokens: [TestParserToken] = [test_token("literal", "a", 0, 1), test_token("literal", "b", 1, 2)]
    let blocked: ParseRunResult = run_parser_from(grammar, test_token_view(blocked_tokens), test_token_category, _root, 0)
    if blocked.ok || blocked.next != 0 {
        std::types::panic("not_followed_by must reject matching suffix and roll back sequence")
    }
}

[test]
micro test_separated_trailing_policy() -> unit {
    let mut builder: GrammarBuilder = GrammarBuilder::new()
    let item: i32 = builder.literal("a")
    let comma: i32 = builder.literal(",")
    let strict_list: i32 = builder.separated_by(item, comma, false)
    let trailing_list: i32 = builder.separated_by(item, comma, true)
    let _strict_rule: ParserRuleIdentity = builder.rule("strict", strict_list)
    let _trailing_rule: ParserRuleIdentity = builder.rule("trailing", trailing_list)
    let grammar: Grammar = builder.build()
    let tokens: [TestParserToken] = [
        test_token("literal", "a", 0, 1),
        test_token("literal", ",", 1, 2),
        test_token("literal", "a", 2, 3),
        test_token("literal", ",", 3, 4)
    ]
    let strict: ParseRunResult = run_parser_from(grammar, test_token_view(tokens), test_token_category, _strict_rule, 0)
    if !strict.ok || strict.next != 3 {
        std::types::panic("strict separated list must stop before trailing separator")
    }
    let trailing: ParseRunResult = run_parser_from(grammar, test_token_view(tokens), test_token_category, _trailing_rule, 0)
    if !trailing.ok || trailing.next != 4 {
        std::types::panic("allow_trailing separated list must consume trailing separator")
    }
}

[test]
micro test_incremental_rule_cache_matches_full_parse() -> unit {
    let mut builder: GrammarBuilder = GrammarBuilder::new()
    let sequence_node: i32 = builder.sequence([builder.literal("a"), builder.literal("b")])
    let _root: ParserRuleIdentity = builder.rule("root", sequence_node)
    let grammar: Grammar = builder.build()
    let tokens: [TestParserToken] = [test_token("literal", "a", 0, 1), test_token("literal", "b", 1, 2)]
    let full: ParseRunResult = run_parser_from(grammar, test_token_view(tokens), test_token_category, _root, 0)
    let rule_cache: ParserRuleCache = ParserRuleCache::new(64)
    let first: ParseRunResult = run_parser_incremental_from(grammar, test_token_view(tokens), test_token_category, _root, rule_cache, 0)
    let second: ParseRunResult = run_parser_incremental_from(grammar, test_token_view(tokens), test_token_category, _root, rule_cache, 0)
    if !full.ok || !first.ok || !second.ok {
        std::types::panic("full and incremental parse must both succeed")
    }
    if rule_cache.length() != 1 || rule_cache.lookup_parser_rule(_root, 0).is_none() {
        std::types::panic("the successful rule must be indexed for reuse")
    }
    if full.next != second.next || green_tree_text_length(full.tree) != green_tree_text_length(second.tree) {
        std::types::panic("incremental rule_cache hit must match full parse result")
    }
}

[test]
micro test_parser_cache_can_be_replaced_or_disabled() -> unit {
    let mut builder: GrammarBuilder = GrammarBuilder::new()
    let root: ParserRuleIdentity = builder.rule("root", builder.sequence([builder.literal("a"), builder.eof()]))
    let grammar: Grammar = builder.build()
    let tokens: [TestParserToken] = [test_token("literal", "a", 0, 1)]
    let input: ParserTokenView<TestParserToken> = test_token_view(tokens)
    let cache: ObservedParserCache = ObservedParserCache { result: None, stores: 0 }
    let first: ParseRunResult = run_parser_incremental_from(grammar, input, test_token_category, root, cache, 0)
    let reused: ParseRunResult = run_parser_incremental_from(grammar, input, test_token_category, root, cache, 0)
    let full: ParseRunResult = run_parser_from(grammar, input, test_token_category, root, 0)
    if !first.ok || !reused.ok || !full.ok || cache.stores != 1 {
        std::types::panic("replacement cache must reuse the successful rule")
    }
    if reused.next != full.next || reused.examined_end != full.examined_end || reused.diagnostics.length() != full.diagnostics.length() {
        std::types::panic("reuse must preserve consumption, EOF observation and diagnostics")
    }
    if green_tree_text_length(reused.tree) != green_tree_text_length(full.tree) {
        std::types::panic("disabling the cache must preserve the resulting tree")
    }
}

[test]
micro test_rule_cache_invalidates_failed_alternative_observations() -> unit {
    let mut builder: GrammarBuilder = GrammarBuilder::new()
    let first: i32 = builder.literal("a")
    let second: i32 = builder.literal("b")
    let third: i32 = builder.literal("c")
    let longer: i32 = builder.sequence([first, second, third])
    let shorter: i32 = builder.sequence([first, second])
    let root: ParserRuleIdentity = builder.rule("root", builder.choose([longer, shorter]))
    let grammar: Grammar = builder.build()
    let cache: ParserRuleCache = ParserRuleCache::new(64)
    let before: [TestParserToken] = [test_token("literal", "a", 0, 1), test_token("literal", "b", 1, 2), test_token("literal", "d", 2, 3)]
    let initial: ParseRunResult = run_parser_incremental_from(grammar, test_token_view(before), test_token_category, root, cache, 0)
    if !initial.ok || initial.next != 2 || initial.examined_end != 3 || cache.length() != 1 {
        std::types::panic("the successful fallback must record the failed alternative's read")
    }
    cache.invalidate(2)
    if cache.length() != 0 {
        std::types::panic("editing the examined third token must invalidate the cached two-token result")
    }
    let after: [TestParserToken] = [test_token("literal", "a", 0, 1), test_token("literal", "b", 1, 2), test_token("literal", "c", 2, 3)]
    let incremental: ParseRunResult = run_parser_incremental_from(grammar, test_token_view(after), test_token_category, root, cache, 0)
    let full: ParseRunResult = run_parser_from(grammar, test_token_view(after), test_token_category, root, 0)
    if !incremental.ok || !full.ok || incremental.next != 3 || incremental.next != full.next {
        std::types::panic("changing examined input must allow the longer alternative to win")
    }
}

[test]
micro test_token_vocabulary_is_caller_defined() -> unit {
    let mut builder: GrammarBuilder = GrammarBuilder::new()
    let body: i32 = builder.sequence([builder.keyword("micro"), builder.symbol(";"), builder.eof()])
    let _root: ParserRuleIdentity = builder.rule("root", body)
    let grammar: Grammar = builder.build()
    let good_tokens: [TestParserToken] = [
        test_token("word", "micro", 0, 5),
        test_token("punct", ";", 5, 6)
    ]
    let good: ParseRunResult = run_parser_from(grammar, test_token_view(good_tokens), test_token_category, _root, 0)
    if !good.ok || good.next != 2 {
        std::types::panic("caller vocabulary must drive keyword symbol and eof matching")
    }
    let wrong_tokens: [TestParserToken] = [
        test_token("identifier", "micro", 0, 5),
        test_token("symbol", ";", 5, 6)
    ]
    let wrong: ParseRunResult = run_parser_from(grammar, test_token_view(wrong_tokens), test_token_category, _root, 0)
    if wrong.ok {
        std::types::panic("mismatched caller token kinds must be rejected")
    }
}
