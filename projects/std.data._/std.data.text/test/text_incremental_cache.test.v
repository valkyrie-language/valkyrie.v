namespace std.data.text;

using std.data.{new_data_source_identity, new_data_revision};
using std.data.text.{
    Builder,
    Lexer,
    Parser,
    TextIncrementalCache,
    LexerCacheFragment,
    ParserCachedRule,
    ParserRuleIdentity,
    SyntaxNode,
    TextEditMap,
    new_text_edit,
    text_edit_map_new,
    new_syntax_token
};
using std.diagnostic.{new_span};
using std.types.{Option};

# 三阶段独立缓存 + 显式 remap 复用/回退的最小验证。
# 八组合通过启用位表达：无缓存、单段、两段、三段；各段 lookup/store 互不调用。

micro probe_fragment() -> LexerCacheFragment<u32, u32> {
    return probe_fragment_at(0, 0, 1)
}

micro probe_fragment_at(generation: usize, start: usize, stop: usize) -> LexerCacheFragment<u32, u32> {
    return LexerCacheFragment {
        revision_generation: generation,
        entry_state: 0,
        exit_state: 1,
        tokens: [9],
        consumed: new_span(start, stop),
        examined: new_span(start, stop),
        observed_end_of_input: false
    }
}

micro probe_rule_entry() -> ParserCachedRule<usize, usize> {
    return probe_rule_entry_at(0, 0, 1)
}

micro probe_rule_entry_at(generation: usize, start: usize, length: usize) -> ParserCachedRule<usize, usize> {
    let subtree: SyntaxNode<usize, usize> = new_syntax_token::<usize, usize>(7, length)
    return ParserCachedRule {
        rule: ParserRuleIdentity { index: 7 },
        start: start,
        consumed: length,
        examined_start: start,
        examined_end: start + length,
        observed_eof: false,
        revision_generation: generation,
        context_fingerprint: 3,
        entry_state: 0,
        subtree: subtree
    }
}

[test]
micro test_incremental_cache_stages_enable_independently() -> unit {
    let mut cache: TextIncrementalCache<u32, u32, usize, usize, u64> = TextIncrementalCache::new(0, 8)

    # 未启用任何阶段：三段查询均未命中，不写入条目。
    if cache.lookup_lexer_fragment(0, 0).is_some() {
        panic("disabled lexer cache must miss")
    }
    if cache.lookup_parser_rule(ParserRuleIdentity { index: 7 }, 0, 0, 3).is_some() {
        panic("disabled parser cache must miss")
    }
    if cache.lookup_builder_result(0).is_some() {
        panic("disabled builder cache must miss")
    }
    if cache.entry_count() != 0 {
        panic("disabled cache must hold no entries")
    }

    cache.enable_lexer()
    cache.enable_parser()
    cache.enable_builder()

    cache.store_lexer_fragment(0, probe_fragment())
    cache.store_parser_rule(probe_rule_entry())
    cache.store_builder_result(3, 42)

    if !cache.lookup_lexer_fragment(0, 0).is_some() {
        panic("stored lexer fragment must hit on anchor and entry state")
    }
    if cache.lookup_lexer_fragment(0, 1).is_some() {
        panic("different entry state must miss")
    }
    if cache.lookup_lexer_fragment(1, 0).is_some() {
        panic("unrelated anchor must miss")
    }
    if !cache.lookup_parser_rule(ParserRuleIdentity { index: 7 }, 0, 0, 3).is_some() {
        panic("stored parser rule must hit on identity, start, generation and fingerprint")
    }
    if cache.lookup_parser_rule(ParserRuleIdentity { index: 7 }, 0, 0, 4).is_some() {
        panic("different context fingerprint must miss")
    }
    let retained: Option<u64> = cache.lookup_builder_result(3)
    if !retained.is_some() || retained.unwrap() != 42 {
        panic("stored builder result must hit on structural key")
    }
    if cache.lookup_builder_result(4).is_some() {
        panic("unrelated structural key must miss")
    }
    if cache.entry_count() != 3 {
        panic("enabled stages must hold exactly their entries")
    }
}

# 旧输入 `AA BBB CCC` → 新输入 `XXXX AA BBB CCC`：BBB 与 CCC 都被头插移动，
# 其词法与语法条目必须在新锚点/新代次上真实可查，旧锚点不得再命中。
[test]
micro test_incremental_cache_remap_reuses_moved_suffix_after_head_insertion() -> unit {
    let mut cache: TextIncrementalCache<u32, u32, usize, usize, u64> = TextIncrementalCache::new(0, 16)
    cache.enable_lexer()
    cache.enable_parser()
    cache.store_lexer_fragment(3, probe_fragment_at(0, 3, 6))
    cache.store_lexer_fragment(7, probe_fragment_at(0, 7, 10))
    cache.store_parser_rule(probe_rule_entry_at(0, 3, 3))
    cache.store_parser_rule(probe_rule_entry_at(0, 7, 3))

    let identity = new_data_source_identity(41, "probe.md")
    let map: Option<TextEditMap> = text_edit_map_new(
        new_data_revision(identity, 0),
        10,
        [new_text_edit(0, 0, "XXXX ")]
    )
    if map.is_none() {
        panic("head insertion edit must build a map")
    }
    let result = cache.remap_edit(0, 1, map.unwrap())
    if !result.remapped {
        panic("moved suffix entries must remap across a head insertion: " ++ result.reason)
    }
    if cache.generation() != 1 {
        panic("remap must advance to the next generation")
    }

    let moved_bbb: Option<LexerCacheFragment<u32, u32>> = cache.lookup_lexer_fragment(8, 0)
    if moved_bbb.is_none() {
        panic("BBB lexer fragment must be reusable at its moved anchor 8")
    }
    if moved_bbb.unwrap().revision_generation != 1 {
        panic("remapped fragment must carry the new generation")
    }
    if moved_bbb.unwrap().consumed.start != 8 || moved_bbb.unwrap().consumed.end != 11 {
        panic("remapped consumed span must follow the head insertion")
    }
    if moved_bbb.unwrap().examined.end != 11 {
        panic("remapped examined span must follow the head insertion")
    }
    if cache.lookup_lexer_fragment(12, 0).is_none() {
        panic("CCC lexer fragment must be reusable at its moved anchor 12")
    }
    if cache.lookup_lexer_fragment(3, 0).is_some() {
        panic("stale anchor must not remain queryable after remap")
    }

    # token 槽位坐标的语法条目不得由字节 map 假映射：语法段显式淘汰，旧新锚点均不命中。
    if cache.lookup_parser_rule(ParserRuleIdentity { index: 7 }, 8, 1, 3).is_some()
        || cache.lookup_parser_rule(ParserRuleIdentity { index: 7 }, 12, 1, 3).is_some() {
        panic("token-slot parser entries must be explicitly evicted rather than byte-mapped")
    }
}

# 替换只触及 BBB：BBB 条目淘汰，CCC 条目保留并迁移，不得清空全部。
[test]
micro test_incremental_cache_remap_drops_only_unmapped_entries() -> unit {
    let mut cache: TextIncrementalCache<u32, u32, usize, usize, u64> = TextIncrementalCache::new(0, 16)
    cache.enable_lexer()
    cache.store_lexer_fragment(3, probe_fragment_at(0, 3, 6))
    cache.store_lexer_fragment(7, probe_fragment_at(0, 7, 10))

    let identity = new_data_source_identity(41, "probe.md")
    let map: Option<TextEditMap> = text_edit_map_new(
        new_data_revision(identity, 0),
        10,
        [new_text_edit(3, 4, "X")]
    )
    if map.is_none() {
        panic("mid replacement edit must build a map")
    }
    let result = cache.remap_edit(0, 1, map.unwrap())
    if !result.remapped {
        panic("surviving entries must count as a successful remap: " ++ result.reason)
    }
    if cache.lookup_lexer_fragment(3, 0).is_some() {
        panic("touched BBB entry must be dropped")
    }
    if cache.lookup_lexer_fragment(7, 0).is_none() {
        panic("untouched CCC entry must survive and keep its anchor")
    }
    if cache.entry_count() != 1 {
        panic("only the touched entry may be dropped")
    }
}

[test]
micro test_incremental_cache_remap_falls_back_on_unknown_generation() -> unit {
    let mut cache: TextIncrementalCache<u32, u32, usize, usize, u64> = TextIncrementalCache::new(0, 8)
    cache.enable_lexer()
    cache.store_lexer_fragment(0, probe_fragment())

    let identity = new_data_source_identity(41, "probe.md")
    let map: Option<TextEditMap> = text_edit_map_new(
        new_data_revision(identity, 5),
        2,
        [new_text_edit(2, 2, "c")]
    )
    let result = cache.remap_edit(5, 6, map.unwrap())
    if result.remapped {
        panic("unknown previous generation must fall back")
    }
    if result.reason.length() == 0 {
        panic("fallback must carry an observable reason")
    }
    if cache.entry_count() != 0 {
        panic("fallback must drop all entries")
    }
}

[test]
micro test_incremental_cache_remap_falls_back_when_anchor_intersects_edit() -> unit {
    let mut cache: TextIncrementalCache<u32, u32, usize, usize, u64> = TextIncrementalCache::new(0, 8)
    cache.enable_lexer()
    cache.store_lexer_fragment(0, probe_fragment())

    let identity = new_data_source_identity(41, "probe.md")
    # 替换覆盖锚点 0 所在区间：锚点无法映射到新代，必须整缓存回退。
    let map: Option<TextEditMap> = text_edit_map_new(
        new_data_revision(identity, 0),
        2,
        [new_text_edit(0, 1, "x")]
    )
    let result = cache.remap_edit(0, 1, map.unwrap())
    if result.remapped {
        panic("anchor intersecting a replacement must fall back")
    }
    if cache.entry_count() != 0 {
        panic("fallback must drop all entries")
    }
}


[test]
micro test_incremental_cache_parser_only_unit_fallback_records_reason() -> unit {
    let mut cache: TextIncrementalCache<u32, u32, usize, usize, u64> = TextIncrementalCache::new(0, 8)
    cache.enable_parser()
    cache.store_parser_rule(probe_rule_entry())
    let identity = new_data_source_identity(41, "probe.md")
    let map: Option<TextEditMap> = text_edit_map_new(new_data_revision(identity, 0), 10, [new_text_edit(0, 0, "X")])
    let result = cache.remap_edit(0, 1, map.unwrap())
    if result.remapped || result.reason.length() == 0 {
        panic("parser-only byte-map remap must fall back with a recorded unit-mismatch reason")
    }
    if cache.lookup_parser_rule(ParserRuleIdentity { index: 7 }, 0, 1, 3).is_some() {
        panic("fell-back parser entries must not remain queryable")
    }
}

[test]
micro test_incremental_cache_all_eight_stage_combinations() -> unit {
    let mut mask: usize = 0
    while mask < 8 {
        let mut cache: TextIncrementalCache<u32, u32, usize, usize, u64> = TextIncrementalCache::new(0, 16)
        if mask % 2 == 1 { cache.enable_lexer() }
        if (mask / 2) % 2 == 1 { cache.enable_parser() }
        if (mask / 4) % 2 == 1 { cache.enable_builder() }
        cache.store_lexer_fragment(0, probe_fragment())
        cache.store_parser_rule(probe_rule_entry())
        cache.store_builder_result(3, 42)
        if (cache.lookup_lexer_fragment(0, 0).is_some()) != (mask % 2 == 1) {
            panic("lexer cache enable bit mismatch across eight combinations")
        }
        if (cache.lookup_parser_rule(ParserRuleIdentity { index: 7 }, 0, 0, 3).is_some()) != ((mask / 2) % 2 == 1) {
            panic("parser cache enable bit mismatch across eight combinations")
        }
        if (cache.lookup_builder_result(3).is_some()) != ((mask / 4) % 2 == 1) {
            panic("builder cache enable bit mismatch across eight combinations")
        }
        mask = mask + 1
    }
}
