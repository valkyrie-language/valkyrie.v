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

[test]
micro test_choice_attempt_allows_fallback() -> unit {
    let mut builder: GrammarBuilder = GrammarBuilder::new()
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
    let mut builder: GrammarBuilder = GrammarBuilder::new()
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
    let mut builder: GrammarBuilder = GrammarBuilder::new()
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
micro test_undefined_reference_is_rejected() -> unit {
    let mut builder: GrammarBuilder = GrammarBuilder::new()
    let _root: i32 = builder.rule("root", builder.reference("missing_rule"))
    let grammar: Grammar = builder.build()
    let result: ParseRunResult = run_parser(grammar, [], "root")
    if result.ok || result.diagnostics.length() == 0 || result.diagnostics⁅0⁆.code != "PARSE_RULE" {
        std::types::panic("undefined rule reference must fail with PARSE_RULE")
    }
}

[test]
micro test_failure_rolls_back_and_tracks_furthest() -> unit {
    let mut builder: GrammarBuilder = GrammarBuilder::new()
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
micro test_incremental_memo_matches_full_parse() -> unit {
    let mut builder: GrammarBuilder = GrammarBuilder::new()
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
