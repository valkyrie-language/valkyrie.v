namespace std.data.text;

using std.data.text;
using std.data.text.{Builder, DataSettings, Grammar, GrammarBuilder, ParseRunResult, ParserCache, ParserCachedRule, ParserNode, ParserRule, ParserRuleCache, ParserRuleIdentity, ParserSyntaxKind, ParserTokenView, SyntaxBuilder, SyntaxNode, SyntaxTree};
using std.types::{Option, Some, None};

class ObservedParserCache<K, N> {
    result: Option<ParserCachedRule<K, N>>
    stores: usize
}

imply ObservedParserCache<K, N>: ParserCache<K, N> {
    micro lookup_parser_rule(self, rule: ParserRuleIdentity, start: usize, revision_generation: usize, context_fingerprint: usize) -> Option<ParserCachedRule<K, N>> {
        if self.result.is_some() {
            let entry: ParserCachedRule<K, N> = self.result.unwrap()
            if entry.rule.index == rule.index && entry.start == start && entry.revision_generation == revision_generation && entry.context_fingerprint == context_fingerprint {
                return self.result
            }
        }
        return None
    }

    micro store_parser_rule(mut self, entry: ParserCachedRule<K, N>) -> unit {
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
micro test_token_kind(token: TestParserToken) -> usize { return test_token_category(token) }

micro test_settings() -> DataSettings {
    return new_data_settings(64, 0)
}

micro test_token_view(tokens: [TestParserToken]) -> ParserTokenView<TestParserToken, usize> {
    return parser_token_view::<TestParserToken, usize>(
        tokens,
        test_token_kind,
        test_token_spelling,
        test_token_length,
        test_token_keyword,
        test_token_symbol,
        test_token_end,
        true
    )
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
    let settings: DataSettings = test_settings()
    let result: ParseRunResult<usize, ParserSyntaxKind> = run_parser_from(grammar, test_token_view(tokens), test_token_category, _root, settings, 0, data_settings_fingerprint(settings), 0)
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
    let settings: DataSettings = test_settings()
    let result: ParseRunResult<usize, ParserSyntaxKind> = run_parser_from(grammar, test_token_view(tokens), test_token_category, _root, settings, 0, data_settings_fingerprint(settings), 0)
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
    let settings: DataSettings = test_settings()
    let result: ParseRunResult<usize, ParserSyntaxKind> = run_parser_from(grammar, test_token_view([]), test_token_category, ParserRuleIdentity { index: 0 }, settings, 0, data_settings_fingerprint(settings), 0)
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
    let settings: DataSettings = test_settings()
    let result: ParseRunResult<usize, ParserSyntaxKind> = run_parser_from(grammar, test_token_view([]), test_token_category, ParserRuleIdentity { index: 0 }, settings, 0, data_settings_fingerprint(settings), 0)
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
    let settings: DataSettings = test_settings()
    let result: ParseRunResult<usize, ParserSyntaxKind> = run_parser_from(grammar, test_token_view([]), test_token_category, ParserRuleIdentity { index: 0 }, settings, 0, data_settings_fingerprint(settings), 0)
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
    let settings: DataSettings = test_settings()
    let result: ParseRunResult<usize, ParserSyntaxKind> = run_parser_from(grammar, test_token_view(tokens), test_token_category, _root, settings, 0, data_settings_fingerprint(settings), 0)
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
    let sequence_node: i32 = builder.named(ParserSyntaxKind { index: 1 }, builder.sequence([builder.literal("a"), builder.literal("b")]))
    let _root: ParserRuleIdentity = builder.rule("root", sequence_node)
    let grammar: Grammar = builder.build()
    let old_tokens: [TestParserToken] = [test_token("literal", "a", 0, 1), test_token("literal", "b", 1, 2)]
    let rule_cache: ParserRuleCache<usize, ParserSyntaxKind> = ParserRuleCache::new(64)
    let settings: DataSettings = test_settings()
    let fingerprint: usize = data_settings_fingerprint(settings)
    let old_result: ParseRunResult<usize, ParserSyntaxKind> = run_parser_incremental_from(grammar, test_token_view(old_tokens), test_token_category, _root, rule_cache, settings, 0, fingerprint, 0)
    if !old_result.ok || old_result.next != 2 {
        std::types::panic("initial incremental parse must succeed")
    }
    rule_cache.invalidate_range(1, 2)
    let new_tokens: [TestParserToken] = [test_token("literal", "a", 0, 1), test_token("literal", "c", 1, 2)]
    let incremental: ParseRunResult<usize, ParserSyntaxKind> = run_parser_incremental_from(grammar, test_token_view(new_tokens), test_token_category, _root, rule_cache, settings, 0, fingerprint, 0)
    let full: ParseRunResult<usize, ParserSyntaxKind> = run_parser_from(grammar, test_token_view(new_tokens), test_token_category, _root, settings, 0, fingerprint, 0)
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
    let settings: DataSettings = test_settings()
    let valid: ParseRunResult<usize, ParserSyntaxKind> = run_parser_from(grammar, test_token_view(valid_tokens), test_token_category, _root, settings, 0, data_settings_fingerprint(settings), 0)
    if !valid.ok || valid.next != 5 {
        std::types::panic("delimited separated list must parse")
    }
    let invalid_tokens: [TestParserToken] = [
        test_token("literal", "(", 0, 1),
        test_token("literal", "a", 1, 2),
        test_token("literal", ",", 2, 3),
        test_token("literal", ")", 3, 4)
    ]
    let invalid: ParseRunResult<usize, ParserSyntaxKind> = run_parser_from(grammar, test_token_view(invalid_tokens), test_token_category, _root, settings, 0, data_settings_fingerprint(settings), 0)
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
    let settings: DataSettings = test_settings()
    let good: ParseRunResult<usize, ParserSyntaxKind> = run_parser_from(grammar, test_token_view(good_tokens), test_token_category, _root, settings, 0, data_settings_fingerprint(settings), 0)
    let mut root_ok: bool = false
    if good.ok && good.tree.is_some() {
        match good.tree.unwrap().root {
            case Node(kind, text_length, children):
                if children.length() == 1 { root_ok = true }
            case Token(kind, text_length): ()
            case Missing(text_length, reason): ()
            case Poison(text_length, children, reason): ()
        }
    }
    if !root_ok {
        std::types::panic("named pair must produce named root tree node")
    }
    let bad_tokens: [TestParserToken] = [test_token("literal", "a", 0, 1), test_token("literal", "c", 1, 2)]
    let bad: ParseRunResult<usize, ParserSyntaxKind> = run_parser_from(grammar, test_token_view(bad_tokens), test_token_category, _root, settings, 0, data_settings_fingerprint(settings), 0)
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
    let settings: DataSettings = test_settings()
    let ok: ParseRunResult<usize, ParserSyntaxKind> = run_parser_from(grammar, test_token_view(ok_tokens), test_token_category, _root, settings, 0, data_settings_fingerprint(settings), 0)
    if !ok.ok || ok.next != 1 {
        std::types::panic("lookahead and not_followed_by must not consume tokens")
    }
    let blocked_tokens: [TestParserToken] = [test_token("literal", "a", 0, 1), test_token("literal", "b", 1, 2)]
    let blocked: ParseRunResult<usize, ParserSyntaxKind> = run_parser_from(grammar, test_token_view(blocked_tokens), test_token_category, _root, settings, 0, data_settings_fingerprint(settings), 0)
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
    let settings: DataSettings = test_settings()
    let strict: ParseRunResult<usize, ParserSyntaxKind> = run_parser_from(grammar, test_token_view(tokens), test_token_category, _strict_rule, settings, 0, data_settings_fingerprint(settings), 0)
    if !strict.ok || strict.next != 3 {
        std::types::panic("strict separated list must stop before trailing separator")
    }
    let trailing: ParseRunResult<usize, ParserSyntaxKind> = run_parser_from(grammar, test_token_view(tokens), test_token_category, _trailing_rule, settings, 0, data_settings_fingerprint(settings), 0)
    if !trailing.ok || trailing.next != 4 {
        std::types::panic("allow_trailing separated list must consume trailing separator")
    }
}

[test]
micro test_incremental_rule_cache_matches_full_parse() -> unit {
    let mut builder: GrammarBuilder = GrammarBuilder::new()
    let sequence_node: i32 = builder.named(ParserSyntaxKind { index: 1 }, builder.sequence([builder.literal("a"), builder.literal("b")]))
    let _root: ParserRuleIdentity = builder.rule("root", sequence_node)
    let grammar: Grammar = builder.build()
    let tokens: [TestParserToken] = [test_token("literal", "a", 0, 1), test_token("literal", "b", 1, 2)]
    let settings: DataSettings = test_settings()
    let fingerprint: usize = data_settings_fingerprint(settings)
    let full: ParseRunResult<usize, ParserSyntaxKind> = run_parser_from(grammar, test_token_view(tokens), test_token_category, _root, settings, 0, fingerprint, 0)
    let rule_cache: ParserRuleCache<usize, ParserSyntaxKind> = ParserRuleCache::new(64)
    let first: ParseRunResult<usize, ParserSyntaxKind> = run_parser_incremental_from(grammar, test_token_view(tokens), test_token_category, _root, rule_cache, settings, 0, fingerprint, 0)
    let second: ParseRunResult<usize, ParserSyntaxKind> = run_parser_incremental_from(grammar, test_token_view(tokens), test_token_category, _root, rule_cache, settings, 0, fingerprint, 0)
    if !full.ok || !first.ok || !second.ok {
        std::types::panic("full and incremental parse must both succeed")
    }
    if rule_cache.length() != 1 || rule_cache.lookup_parser_rule(_root, 0, 0, fingerprint).is_none() {
        std::types::panic("the successful rule must be indexed for reuse")
    }
    if full.next != second.next || syntax_node_length(full.tree.unwrap().root) != syntax_node_length(second.tree.unwrap().root) {
        std::types::panic("incremental rule_cache hit must match full parse result")
    }
}

[test]
micro test_parser_cache_can_be_replaced_or_disabled() -> unit {
    let mut builder: GrammarBuilder = GrammarBuilder::new()
    let root: ParserRuleIdentity = builder.rule("root", builder.named(ParserSyntaxKind { index: 1 }, builder.sequence([builder.literal("a"), builder.eof()])))
    let grammar: Grammar = builder.build()
    let tokens: [TestParserToken] = [test_token("literal", "a", 0, 1)]
    let input: ParserTokenView<TestParserToken, usize> = test_token_view(tokens)
    let settings: DataSettings = test_settings()
    let fingerprint: usize = data_settings_fingerprint(settings)
    let cache: ObservedParserCache<usize, ParserSyntaxKind> = ObservedParserCache { result: None, stores: 0 }
    let first: ParseRunResult<usize, ParserSyntaxKind> = run_parser_incremental_from(grammar, input, test_token_category, root, cache, settings, 0, fingerprint, 0)
    let reused: ParseRunResult<usize, ParserSyntaxKind> = run_parser_incremental_from(grammar, input, test_token_category, root, cache, settings, 0, fingerprint, 0)
    let full: ParseRunResult<usize, ParserSyntaxKind> = run_parser_from(grammar, input, test_token_category, root, settings, 0, fingerprint, 0)
    if !first.ok || !reused.ok || !full.ok || cache.stores != 1 {
        std::types::panic("replacement cache must reuse the successful rule")
    }
    if reused.next != full.next || reused.examined_end != full.examined_end || reused.diagnostics.length() != full.diagnostics.length() {
        std::types::panic("reuse must preserve consumption, EOF observation and diagnostics")
    }
    if syntax_node_length(reused.tree.unwrap().root) != syntax_node_length(full.tree.unwrap().root) {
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
    let cache: ParserRuleCache<usize, ParserSyntaxKind> = ParserRuleCache::new(64)
    let before: [TestParserToken] = [test_token("literal", "a", 0, 1), test_token("literal", "b", 1, 2), test_token("literal", "d", 2, 3)]
    let settings: DataSettings = test_settings()
    let fingerprint: usize = data_settings_fingerprint(settings)
    let initial: ParseRunResult<usize, ParserSyntaxKind> = run_parser_incremental_from(grammar, test_token_view(before), test_token_category, root, cache, settings, 0, fingerprint, 0)
    if !initial.ok || initial.next != 2 || initial.examined_end != 3 || cache.length() != 0 {
        std::types::panic("failed alternative observations must not cache a plain sequence without a named subtree")
    }
    cache.invalidate_range(2, 3)
    let after: [TestParserToken] = [test_token("literal", "a", 0, 1), test_token("literal", "b", 1, 2), test_token("literal", "c", 2, 3)]
    let incremental: ParseRunResult<usize, ParserSyntaxKind> = run_parser_incremental_from(grammar, test_token_view(after), test_token_category, root, cache, settings, 0, fingerprint, 0)
    let full: ParseRunResult<usize, ParserSyntaxKind> = run_parser_from(grammar, test_token_view(after), test_token_category, root, settings, 0, fingerprint, 0)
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
    let settings: DataSettings = test_settings()
    let good: ParseRunResult<usize, ParserSyntaxKind> = run_parser_from(grammar, test_token_view(good_tokens), test_token_category, _root, settings, 0, data_settings_fingerprint(settings), 0)
    if !good.ok || good.next != 2 {
        std::types::panic("caller vocabulary must drive keyword symbol and eof matching")
    }
    let wrong_tokens: [TestParserToken] = [
        test_token("identifier", "micro", 0, 5),
        test_token("symbol", ";", 5, 6)
    ]
    let wrong: ParseRunResult<usize, ParserSyntaxKind> = run_parser_from(grammar, test_token_view(wrong_tokens), test_token_category, _root, settings, 0, data_settings_fingerprint(settings), 0)
    if wrong.ok {
        std::types::panic("mismatched caller token kinds must be rejected")
    }
}

# 正前瞻必须以内部规则是否匹配决定成败，失败时也不得消费。
[test]
micro test_lookahead_fails_when_inner_rule_does_not_match() -> unit {
    let mut builder: GrammarBuilder = GrammarBuilder::new()
    let peek_a: i32 = builder.lookahead(builder.literal("a"))
    let _root: ParserRuleIdentity = builder.rule("root", peek_a)
    let grammar: Grammar = builder.build()
    let settings: DataSettings = test_settings()
    let matched: ParseRunResult<usize, ParserSyntaxKind> = run_parser_from(grammar, test_token_view([test_token("literal", "a", 0, 1)]), test_token_category, _root, settings, 0, data_settings_fingerprint(settings), 0)
    if !matched.ok || matched.next != 0 {
        std::types::panic("lookahead on a matching token must succeed without consuming")
    }
    let mismatched: ParseRunResult<usize, ParserSyntaxKind> = run_parser_from(grammar, test_token_view([test_token("literal", "b", 0, 1)]), test_token_category, _root, settings, 0, data_settings_fingerprint(settings), 0)
    if mismatched.ok || mismatched.next != 0 {
        std::types::panic("lookahead on a non-matching token must fail without consuming")
    }
}

# 合法递归：`Expression = "(" Expression ")" | Number` 对 `(((1)))` 必须通过，不误报左递归。
[test]
micro test_legal_nested_recursion_is_not_left_recursion() -> unit {
    let mut builder: GrammarBuilder = GrammarBuilder::new()
    let expr_ref: i32 = builder.reference(ParserRuleIdentity { index: 0 })
    let parenthesized: i32 = builder.sequence([builder.literal("("), expr_ref, builder.literal(")")])
    let expression: i32 = builder.choose([parenthesized, builder.literal("1")])
    let _root: ParserRuleIdentity = builder.rule("expression", expression)
    let grammar: Grammar = builder.build()
    let tokens: [TestParserToken] = [
        test_token("literal", "(", 0, 1),
        test_token("literal", "(", 1, 2),
        test_token("literal", "(", 2, 3),
        test_token("literal", "1", 3, 4),
        test_token("literal", ")", 4, 5),
        test_token("literal", ")", 5, 6),
        test_token("literal", ")", 6, 7)
    ]
    let settings: DataSettings = test_settings()
    let result: ParseRunResult<usize, ParserSyntaxKind> = run_parser_from(grammar, test_token_view(tokens), test_token_category, _root, settings, 0, data_settings_fingerprint(settings), 0)
    if !result.ok || result.next != 7 {
        std::types::panic("nested recursive expression must parse without a left recursion diagnostic")
    }
    let mut index: usize = 0
    while index < result.diagnostics.length() {
        if result.diagnostics⁅index⁆.code == "PARSE_LEFT_RECURSION" {
            std::types::panic("progress through parentheses is not left recursion")
        }
        index = index + 1
    }
}

# Optional 只允许普通不匹配收束；提交后的失败必须穿透 Optional 传播。
[test]
micro test_optional_only_absorbs_plain_mismatch() -> unit {
    let mut builder: GrammarBuilder = GrammarBuilder::new()
    let absent: i32 = builder.optional(builder.literal("a"))
    let _absent_root: ParserRuleIdentity = builder.rule("absent_ok", absent)
    let committed_tail: i32 = builder.optional(builder.sequence([builder.commit(builder.literal("a")), builder.literal("x")]))
    let _committed_root: ParserRuleIdentity = builder.rule("committed_fails", committed_tail)
    let grammar: Grammar = builder.build()
    let settings: DataSettings = test_settings()
    let fingerprint: usize = data_settings_fingerprint(settings)
    let plain: ParseRunResult<usize, ParserSyntaxKind> = run_parser_from(grammar, test_token_view([test_token("literal", "b", 0, 1)]), test_token_category, ParserRuleIdentity { index: 0 }, settings, 0, fingerprint, 0)
    if !plain.ok || plain.next != 0 {
        std::types::panic("optional must absorb plain mismatch and consume nothing")
    }
    let committed: ParseRunResult<usize, ParserSyntaxKind> = run_parser_from(grammar, test_token_view([test_token("literal", "a", 0, 1), test_token("literal", "b", 1, 2)]), test_token_category, ParserRuleIdentity { index: 1 }, settings, 0, fingerprint, 0)
    if committed.ok {
        std::types::panic("optional must not swallow a committed failure")
    }
}

# 未终结的空输入：前瞻等待更多输入而非成功或失败；Optional 也不得把等待收束成缺席。
micro test_open_token_view(tokens: [TestParserToken]) -> ParserTokenView<TestParserToken, usize> {
    return parser_token_view::<TestParserToken, usize>(
        tokens,
        test_token_kind,
        test_token_spelling,
        test_token_length,
        test_token_keyword,
        test_token_symbol,
        test_token_end,
        false
    )
}

[test]
micro test_lookahead_distinguishes_open_and_complete_empty_input() -> unit {
    let mut builder: GrammarBuilder = GrammarBuilder::new()
    let peek_a: i32 = builder.lookahead(builder.literal("a"))
    let _root: ParserRuleIdentity = builder.rule("root", peek_a)
    let grammar: Grammar = builder.build()
    let settings: DataSettings = test_settings()
    let fingerprint: usize = data_settings_fingerprint(settings)
    let open_input: ParseRunResult<usize, ParserSyntaxKind> = run_parser_from(grammar, test_open_token_view([]), test_token_category, _root, settings, 0, fingerprint, 0)
    if open_input.ok || open_input.next != 0 || open_input.observed_eof {
        std::types::panic("lookahead on open empty input must wait without consuming or observing EOF")
    }
    match open_input.failure {
        case Some(failure):
            match failure.kind {
                case NeedMoreInput: ()
                else: std::types::panic("open empty input must report NeedMoreInput")
            }
        case None:
            std::types::panic("waiting result must carry a failure kind")
    }
    let complete_input: ParseRunResult<usize, ParserSyntaxKind> = run_parser_from(grammar, test_token_view([]), test_token_category, _root, settings, 0, fingerprint, 0)
    if complete_input.ok || complete_input.next != 0 {
        std::types::panic("lookahead on complete empty input must fail without consuming")
    }
    match complete_input.failure {
        case Some(failure):
            match failure.kind {
                case Mismatch: ()
                else: std::types::panic("complete empty input must report plain Mismatch")
            }
        case None:
            std::types::panic("mismatch result must carry a failure kind")
    }
}

[test]
micro test_optional_propagates_waiting_input() -> unit {
    let mut builder: GrammarBuilder = GrammarBuilder::new()
    let opt: i32 = builder.optional(builder.literal("a"))
    let _root: ParserRuleIdentity = builder.rule("root", opt)
    let grammar: Grammar = builder.build()
    let settings: DataSettings = test_settings()
    let result: ParseRunResult<usize, ParserSyntaxKind> = run_parser_from(grammar, test_open_token_view([]), test_token_category, _root, settings, 0, data_settings_fingerprint(settings), 0)
    if result.ok {
        std::types::panic("optional must not absorb waiting-for-input as absence")
    }
    match result.failure {
        case Some(failure):
            match failure.kind {
                case NeedMoreInput: ()
                else: std::types::panic("optional must keep NeedMoreInput visible")
            }
        case None:
            std::types::panic("waiting result must carry a failure kind")
    }
}
