namespace std.data.parser;

# 组合子语义回归：回溯、提交、空重复、未定义规则、最远错误与缓存命中。

micro test_token(kind: utf8, text: utf8, start: usize, stop: usize) -> ParseToken {
    return ParseToken {
        kind: kind,
        text: text,
        start: start,
        stop: stop
    }
}

micro test_vocabulary() -> ParseVocabulary {
    return ParseVocabulary {
        eof_kind: "eof",
        keyword_kind: "identifier",
        symbol_kind: "symbol"
    }
}

[test]
micro test_choice_attempt_allows_fallback() -> unit {
    let mut builder: GrammarBuilder = GrammarBuilder::new(test_vocabulary())
    let a: i32 = builder.literal("a")
    let x: i32 = builder.literal("x")
    let b: i32 = builder.literal("b")
    let attempted: i32 = builder.attempt(builder.sequence([a, x]))
    let fallback: i32 = builder.sequence([a, b])
    let _root: i32 = builder.rule("root", builder.choose([attempted, fallback]))
    let grammar: Grammar = builder.build()
    let tokens: [ParseToken] = [test_token("literal", "a", 0, 1), test_token("literal", "b", 1, 2)]
    let result: ParseRunResult = run_parser(grammar, tokens, "root")
    if !result.ok || result.next != 2 {
        std::types::panic("attempt must roll back and let later choice branch match")
    }
}

[test]
micro test_choice_commit_stops_fallback() -> unit {
    let mut builder: GrammarBuilder = GrammarBuilder::new(test_vocabulary())
    let a: i32 = builder.literal("a")
    let x: i32 = builder.literal("x")
    let b: i32 = builder.literal("b")
    let committed: i32 = builder.sequence([builder.commit(a), x])
    let fallback: i32 = builder.sequence([a, b])
    let _root: i32 = builder.rule("root", builder.choose([committed, fallback]))
    let grammar: Grammar = builder.build()
    let tokens: [ParseToken] = [test_token("literal", "a", 0, 1), test_token("literal", "b", 1, 2)]
    let result: ParseRunResult = run_parser(grammar, tokens, "root")
    if result.ok || result.next != 0 {
        std::types::panic("commit failure must stop choice and roll back consumed tokens")
    }
}

[test]
micro test_many_rejects_empty_consumption() -> unit {
    let mut builder: GrammarBuilder = GrammarBuilder::new(test_vocabulary())
    let optional_a: i32 = builder.optional(builder.literal("a"))
    let _root: i32 = builder.rule("root", builder.many(optional_a))
    let grammar: Grammar = builder.build()
    let result: ParseRunResult = run_parser(grammar, [], "root")
    if !result.ok {
        std::types::panic("many of non-consuming matcher must terminate successfully")
    }
    if result.diagnostics.length() == 0 || result.diagnostics⁅0⁆.code != "PARSE_REPETITION" {
        std::types::panic("empty repetition must record stable diagnostic")
    }
}

[test]
micro test_invalid_node_index_is_not_plain_mismatch() -> unit {
    let nodes: [ParserNode] = [pn_sequence([-1])]
    let rules: [ParserRule] = [ParserRule { name: "root", node: 0 }]
    let grammar: Grammar = Grammar { nodes: nodes, rules: rules, vocabulary: test_vocabulary() }
    let result: ParseRunResult = run_parser(grammar, [], "root")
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
    let mut builder: GrammarBuilder = GrammarBuilder::new(test_vocabulary())
    let _root: i32 = builder.rule("root", builder.reference("missing_rule"))
    let grammar: Grammar = builder.build()
    let result: ParseRunResult = run_parser(grammar, [], "root")
    if result.ok || result.diagnostics.length() == 0 || result.diagnostics⁅0⁆.code != "PARSE_RULE" {
        std::types::panic("undefined rule reference must fail with PARSE_RULE")
    }
}

[test]
micro test_failure_rolls_back_and_tracks_furthest() -> unit {
    let mut builder: GrammarBuilder = GrammarBuilder::new(test_vocabulary())
    let sequence_node: i32 = builder.sequence([builder.literal("a"), builder.literal("x")])
    let _root: i32 = builder.rule("root", sequence_node)
    let grammar: Grammar = builder.build()
    let tokens: [ParseToken] = [test_token("literal", "a", 0, 1), test_token("literal", "b", 1, 2)]
    let result: ParseRunResult = run_parser(grammar, tokens, "root")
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
micro test_memo_invalidation_after_edit_matches_full_parse() -> unit {
    let mut builder: GrammarBuilder = GrammarBuilder::new(test_vocabulary())
    let sequence_node: i32 = builder.sequence([builder.literal("a"), builder.literal("b")])
    let _root: i32 = builder.rule("root", sequence_node)
    let grammar: Grammar = builder.build()
    let old_tokens: [ParseToken] = [test_token("literal", "a", 0, 1), test_token("literal", "b", 1, 2)]
    let memo: MemoTable = MemoTable::new()
    let old_result: ParseRunResult = run_parser_incremental(grammar, old_tokens, "root", memo)
    if !old_result.ok || old_result.next != 2 {
        std::types::panic("initial incremental parse must succeed")
    }
    invalidate_memo(memo, 1, 1, 1)
    let new_tokens: [ParseToken] = [test_token("literal", "a", 0, 1), test_token("literal", "c", 1, 2)]
    let incremental: ParseRunResult = run_parser_incremental(grammar, new_tokens, "root", memo)
    let full: ParseRunResult = run_parser(grammar, new_tokens, "root")
    if incremental.ok || full.ok {
        std::types::panic("edited token stream must fail in both modes")
    }
    if incremental.next != full.next || incremental.examined_end != full.examined_end {
        std::types::panic("incremental result after invalidation must match full parse")
    }
}

[test]
micro test_delimited_rollback_on_invalid_separator() -> unit {
    let mut builder: GrammarBuilder = GrammarBuilder::new(test_vocabulary())
    let item: i32 = builder.literal("a")
    let comma: i32 = builder.literal(",")
    let separated: i32 = builder.separated_by(item, comma, false)
    let delimited: i32 = builder.delimited_by(separated, builder.literal("("), builder.literal(")"))
    let _root: i32 = builder.rule("root", delimited)
    let grammar: Grammar = builder.build()
    let valid_tokens: [ParseToken] = [
        test_token("literal", "(", 0, 1),
        test_token("literal", "a", 1, 2),
        test_token("literal", ",", 2, 3),
        test_token("literal", "a", 3, 4),
        test_token("literal", ")", 4, 5)
    ]
    let valid: ParseRunResult = run_parser(grammar, valid_tokens, "root")
    if !valid.ok || valid.next != 5 {
        std::types::panic("delimited separated list must parse")
    }
    let invalid_tokens: [ParseToken] = [
        test_token("literal", "(", 0, 1),
        test_token("literal", "a", 1, 2),
        test_token("literal", ",", 2, 3),
        test_token("literal", ")", 3, 4)
    ]
    let invalid: ParseRunResult = run_parser(grammar, invalid_tokens, "root")
    if invalid.ok || invalid.next != 0 {
        std::types::panic("trailing separator without allow_trailing must roll back whole delimited node")
    }
}

[test]
micro test_expected_message_and_named_tree() -> unit {
    let mut builder: GrammarBuilder = GrammarBuilder::new(test_vocabulary())
    let pair: i32 = builder.named("pair", builder.sequence([builder.literal("a"), builder.literal("b")]))
    let _root: i32 = builder.rule("root", builder.expected(pair, "expected pair"))
    let grammar: Grammar = builder.build()
    let good_tokens: [ParseToken] = [test_token("literal", "a", 0, 1), test_token("literal", "b", 1, 2)]
    let good: ParseRunResult = run_parser(grammar, good_tokens, "root")
    if !good.ok || good.root < 0 || good.tree.nodes⁅good.root as usize⁆.kind != "root" {
        std::types::panic("named pair must produce named root tree node")
    }
    let bad_tokens: [ParseToken] = [test_token("literal", "a", 0, 1), test_token("literal", "c", 1, 2)]
    let bad: ParseRunResult = run_parser(grammar, bad_tokens, "root")
    if bad.ok || bad.diagnostics.length() == 0 || bad.diagnostics⁅0⁆.code != "PARSE_EXPECTED" {
        std::types::panic("expected wrapper must emit PARSE_EXPECTED diagnostic")
    }
    if bad.diagnostics⁅0⁆.message != "expected pair" {
        std::types::panic("expected wrapper must keep custom message")
    }
}

[test]
micro test_lookahead_and_not_followed_by_do_not_consume() -> unit {
    let mut builder: GrammarBuilder = GrammarBuilder::new(test_vocabulary())
    let a: i32 = builder.literal("a")
    let b: i32 = builder.literal("b")
    let body: i32 = builder.sequence([builder.lookahead(a), a, builder.not_followed_by(b)])
    let _root: i32 = builder.rule("root", body)
    let grammar: Grammar = builder.build()
    let ok_tokens: [ParseToken] = [test_token("literal", "a", 0, 1)]
    let ok: ParseRunResult = run_parser(grammar, ok_tokens, "root")
    if !ok.ok || ok.next != 1 {
        std::types::panic("lookahead and not_followed_by must not consume tokens")
    }
    let blocked_tokens: [ParseToken] = [test_token("literal", "a", 0, 1), test_token("literal", "b", 1, 2)]
    let blocked: ParseRunResult = run_parser(grammar, blocked_tokens, "root")
    if blocked.ok || blocked.next != 0 {
        std::types::panic("not_followed_by must reject matching suffix and roll back sequence")
    }
}

[test]
micro test_separated_trailing_policy() -> unit {
    let mut builder: GrammarBuilder = GrammarBuilder::new(test_vocabulary())
    let item: i32 = builder.literal("a")
    let comma: i32 = builder.literal(",")
    let strict_list: i32 = builder.separated_by(item, comma, false)
    let trailing_list: i32 = builder.separated_by(item, comma, true)
    let _strict_rule: i32 = builder.rule("strict", strict_list)
    let _trailing_rule: i32 = builder.rule("trailing", trailing_list)
    let grammar: Grammar = builder.build()
    let tokens: [ParseToken] = [
        test_token("literal", "a", 0, 1),
        test_token("literal", ",", 1, 2),
        test_token("literal", "a", 2, 3),
        test_token("literal", ",", 3, 4)
    ]
    let strict: ParseRunResult = run_parser(grammar, tokens, "strict")
    if !strict.ok || strict.next != 3 {
        std::types::panic("strict separated list must stop before trailing separator")
    }
    let trailing: ParseRunResult = run_parser(grammar, tokens, "trailing")
    if !trailing.ok || trailing.next != 4 {
        std::types::panic("allow_trailing separated list must consume trailing separator")
    }
}

[test]
micro test_incremental_memo_matches_full_parse() -> unit {
    let mut builder: GrammarBuilder = GrammarBuilder::new(test_vocabulary())
    let sequence_node: i32 = builder.sequence([builder.literal("a"), builder.literal("b")])
    let _root: i32 = builder.rule("root", sequence_node)
    let grammar: Grammar = builder.build()
    let tokens: [ParseToken] = [test_token("literal", "a", 0, 1), test_token("literal", "b", 1, 2)]
    let full: ParseRunResult = run_parser(grammar, tokens, "root")
    let memo: MemoTable = MemoTable::new()
    let first: ParseRunResult = run_parser_incremental(grammar, tokens, "root", memo)
    let second: ParseRunResult = run_parser_incremental(grammar, tokens, "root", memo)
    if !full.ok || !first.ok || !second.ok {
        std::types::panic("full and incremental parse must both succeed")
    }
    if full.next != second.next || full.tree.nodes.length() != second.tree.nodes.length() {
        std::types::panic("incremental memo hit must match full parse result")
    }
}

[test]
micro test_token_vocabulary_is_caller_defined() -> unit {
    let vocabulary: ParseVocabulary = ParseVocabulary {
        eof_kind: "end",
        keyword_kind: "word",
        symbol_kind: "punct"
    }
    let mut builder: GrammarBuilder = GrammarBuilder::new(vocabulary)
    let body: i32 = builder.sequence([builder.keyword("micro"), builder.symbol(";"), builder.eof()])
    let _root: i32 = builder.rule("root", body)
    let grammar: Grammar = builder.build()
    let good_tokens: [ParseToken] = [
        test_token("word", "micro", 0, 5),
        test_token("punct", ";", 5, 6)
    ]
    let good: ParseRunResult = run_parser(grammar, good_tokens, "root")
    if !good.ok || good.next != 2 {
        std::types::panic("caller vocabulary must drive keyword symbol and eof matching")
    }
    let wrong_tokens: [ParseToken] = [
        test_token("identifier", "micro", 0, 5),
        test_token("symbol", ";", 5, 6)
    ]
    let wrong: ParseRunResult = run_parser(grammar, wrong_tokens, "root")
    if wrong.ok {
        std::types::panic("mismatched caller token kinds must be rejected")
    }
}
