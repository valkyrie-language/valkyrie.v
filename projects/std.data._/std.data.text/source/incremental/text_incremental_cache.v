namespace std.data.text;

using std.data.text;

using std.collection.{HashMap, Equal};
using std.types.{Option, Some, None};
using std.data.text.{
    LexerCache,
    LexerCacheFragment,
    ParserCache,
    ParserCachedRule,
    ParserRuleIdentity,
    BuilderCache,
    TextEditMap,
    TextInsertionAffinity,
    BeforeInsertions,
    text_edit_map_offset,
    text_edit_map_range
};
using std.text.{utf8};
using std.diagnostic.{new_span};

# ---------- 三阶段独立增量缓存 ----------

# 三段（词法 / 语法 / 提取）各自持有自己的缓存事实，彼此不得互调。阶段以
# `Option<HashMap>` 显式启用：无缓存、单段、两段、三段共八种组合都可表达，
# 不要求提前计算下一阶段结果。关闭任一段不影响其它段与已交付的树/视图。
#
# 缓存只在结果完整提交后写入；取消或失败不发布负缓存或半成品。

structure TextLexerCacheEntry<Token, State> {
    anchor: usize
    fragment: LexerCacheFragment<Token, State>
}

structure TextBuilderCacheEntry<Ast> {
    structural_key: u64
    result: Ast
}

# 跨代复用的回退原因：不能证明旧结果在新输入上仍成立时，完整回退并记录原因，
# 不静默退化、不做前缀清空式保守失效。
enums RemapFallbackReason {
    UnknownPreviousGeneration
    MapRevisionMismatch
    GenerationNotAdvancing
    AnchorUnmapped
    RangeIntersectsEdit
}

micro remap_fallback_reason_text(reason: RemapFallbackReason) -> utf8 {
    match reason {
        case UnknownPreviousGeneration: "cache generation does not match the remap baseline"
        case MapRevisionMismatch: "edit map is not based on the previous snapshot revision"
        case GenerationNotAdvancing: "next generation must strictly follow the previous one"
        case AnchorUnmapped: "lexer anchor cannot be remapped across the edit"
        case RangeIntersectsEdit: "parser observed range intersects an edit and cannot be reused"
    }
}

structure CacheRemapResult {
    remapped: bool
    reason: utf8
}

# 语法缓存槽位：与 `ParserRuleCache` 同构，桶号按容量取模，条目数天然有界。
private micro text_incremental_parser_slot(
    rule: usize,
    start: usize,
    revision_generation: usize,
    context_fingerprint: usize,
    capacity: usize
) -> u64 {
    let rule_bucket: usize = rule % capacity
    let start_bucket: usize = start % capacity
    let generation_bucket: usize = revision_generation % capacity
    let fingerprint_bucket: usize = context_fingerprint % capacity
    return (rule_bucket * 31 + start_bucket * 17 + generation_bucket * 7 + fingerprint_bucket) as u64
}

# 词法条目重定位：锚点、已消费区间与已观察区间都必须整体落在编辑之外；
# 新代次写回条目本身，不能只记整体代次而留下旧锚点。
private micro text_incremental_remap_lexer_entry<Token, State>(
    entry: TextLexerCacheEntry<Token, State>,
    next_generation: usize,
    map: TextEditMap
) -> Option<TextLexerCacheEntry<Token, State>> {
    let fragment: LexerCacheFragment<Token, State> = entry.fragment
    match text_edit_map_offset(map, entry.anchor, BeforeInsertions) {
        case Some(mapped_anchor):
            match text_edit_map_range(map, fragment.consumed.start, fragment.consumed.end) {
                case Some(mapped_consumed):
                    match text_edit_map_range(map, fragment.examined.start, fragment.examined.end) {
                        case Some(mapped_examined):
                            let mapped: LexerCacheFragment<Token, State> = LexerCacheFragment {
                                revision_generation: next_generation,
                                entry_state: fragment.entry_state,
                                exit_state: fragment.exit_state,
                                tokens: fragment.tokens,
                                consumed: new_span(mapped_consumed.start, mapped_consumed.end),
                                examined: new_span(mapped_examined.start, mapped_examined.end),
                                observed_end_of_input: fragment.observed_end_of_input
                            }
                            return Some(TextLexerCacheEntry {
                                anchor: mapped_anchor,
                                fragment: mapped
                            })
                        case None:
                            return None
                    }
                case None:
                    return None
            }
        case None:
            return None
    }
}

# 语法条目重定位：起点与观察区间都可映射时，写回新起点、新区间与新修订代次。
private micro text_incremental_remap_parser_entry<K, N>(
    entry: ParserCachedRule<K, N>,
    next_generation: usize,
    map: TextEditMap
) -> Option<ParserCachedRule<K, N>> {
    match text_edit_map_range(map, entry.examined_start, entry.examined_end) {
        case Some(mapped_examined):
            match text_edit_map_range(map, entry.start, entry.start + entry.consumed) {
                case Some(mapped_body):
                    return Some(ParserCachedRule {
                        rule: entry.rule,
                        start: mapped_body.start,
                        consumed: entry.consumed,
                        examined_start: mapped_examined.start,
                        examined_end: mapped_examined.end,
                        observed_eof: entry.observed_eof,
                        revision_generation: next_generation,
                        context_fingerprint: entry.context_fingerprint,
                        subtree: entry.subtree
                    })
                case None:
                    return None
            }
        case None:
            return None
    }
}

class TextIncrementalCache<Token, State: Equal, K, N, Ast> {
    _generation: usize
    _capacity: usize
    _lexer: Option<HashMap<u64, TextLexerCacheEntry<Token, State>>>
    _parser: Option<HashMap<u64, ParserCachedRule<K, N>>>
    _builder: Option<HashMap<u64, TextBuilderCacheEntry<Ast>>>
}

imply TextIncrementalCache<Token, State, K, N, Ast> {
    micro new(generation: usize, capacity: usize) -> Self {
        return Self {
            _generation: generation,
            _capacity: capacity,
            _lexer: None,
            _parser: None,
            _builder: None
        }
    }

    micro generation(self) -> usize {
        return self._generation
    }

    micro enable_lexer(mut self) -> unit {
        if self._lexer.is_none() {
            let created: HashMap<u64, TextLexerCacheEntry<Token, State>> = HashMap::new(0)
            self._lexer = Some(created)
        }
    }

    micro enable_parser(mut self) -> unit {
        if self._parser.is_none() {
            let created: HashMap<u64, ParserCachedRule<K, N>> = HashMap::new(0)
            self._parser = Some(created)
        }
    }

    micro enable_builder(mut self) -> unit {
        if self._builder.is_none() {
            let created: HashMap<u64, TextBuilderCacheEntry<Ast>> = HashMap::new(0)
            self._builder = Some(created)
        }
    }

    micro entry_count(self) -> usize {
        let mut total: usize = 0
        match self._lexer {
            case Some(lexer): total = total + lexer.length()
            case None: ()
        }
        match self._parser {
            case Some(parser): total = total + parser.length()
            case None: ()
        }
        match self._builder {
            case Some(builder): total = total + builder.length()
            case None: ()
        }
        return total
    }

    private micro drop_all(mut self) -> unit {
        match self._lexer {
            case Some(lexer): lexer.clear()
            case None: ()
        }
        match self._parser {
            case Some(parser): parser.clear()
            case None: ()
        }
        match self._builder {
            case Some(builder): builder.clear()
            case None: ()
        }
    }

    # 显式编辑重定位：逐条把可复用的旧代条目映射并按新锚点/新代次写回；
    # 不能证明可复用的条目单独淘汰，其余条目保留，不做“任一失败清空全部”。
    # 只有全部旧条目都不可复用时返回 `remapped: false` 并带首个可观察原因。
    # 提取缓存以位置无关的结构键为身份，整体保留。
    micro remap_edit(mut self, previous_generation: usize, next_generation: usize, map: TextEditMap) -> CacheRemapResult {
        if previous_generation != self._generation {
            self.drop_all()
            self._generation = next_generation
            return CacheRemapResult { remapped: false, reason: remap_fallback_reason_text(UnknownPreviousGeneration) }
        }
        if map.base.generation != previous_generation {
            self.drop_all()
            self._generation = next_generation
            return CacheRemapResult { remapped: false, reason: remap_fallback_reason_text(MapRevisionMismatch) }
        }
        if next_generation <= previous_generation {
            self.drop_all()
            self._generation = next_generation
            return CacheRemapResult { remapped: false, reason: remap_fallback_reason_text(GenerationNotAdvancing) }
        }

        let mut dropped: usize = 0
        let mut kept: usize = 0
        let mut first_reason: utf8 = ""

        match self._lexer {
            case Some(lexer):
                let keys: [u64] = lexer.keys().to_array()
                let mut next_lexer: HashMap<u64, TextLexerCacheEntry<Token, State>> = HashMap::new(0)
                let mut index: usize = 0
                while index < keys.length() {
                    let entry: TextLexerCacheEntry<Token, State> = lexer.get(keys⁅index⁆).unwrap()
                    match text_incremental_remap_lexer_entry::<Token, State>(entry, next_generation, map) {
                        case Some(mapped):
                            if self._capacity > 0 {
                                let slot: u64 = (mapped.anchor % self._capacity) as u64
                                next_lexer.insert(slot, mapped)
                            }
                            kept = kept + 1
                        case None:
                            dropped = dropped + 1
                            if first_reason.length() == 0 {
                                first_reason = remap_fallback_reason_text(AnchorUnmapped)
                            }
                    }
                    index = index + 1
                }
                self._lexer = Some(next_lexer)
            case None: ()
        }

        match self._parser {
            case Some(parser):
                let keys: [u64] = parser.keys().to_array()
                let mut next_parser: HashMap<u64, ParserCachedRule<K, N>> = HashMap::new(0)
                let mut index: usize = 0
                while index < keys.length() {
                    let entry: ParserCachedRule<K, N> = parser.get(keys⁅index⁆).unwrap()
                    match text_incremental_remap_parser_entry::<K, N>(entry, next_generation, map) {
                        case Some(mapped):
                            if self._capacity > 0 {
                                let slot: u64 = text_incremental_parser_slot(
                                    mapped.rule.index,
                                    mapped.start,
                                    mapped.revision_generation,
                                    mapped.context_fingerprint,
                                    self._capacity
                                )
                                next_parser.insert(slot, mapped)
                            }
                            kept = kept + 1
                        case None:
                            dropped = dropped + 1
                            if first_reason.length() == 0 {
                                first_reason = remap_fallback_reason_text(RangeIntersectsEdit)
                            }
                    }
                    index = index + 1
                }
                self._parser = Some(next_parser)
            case None: ()
        }

        match self._builder {
            case Some(builder):
                kept = kept + builder.length()
            case None: ()
        }

        self._generation = next_generation
        if dropped > 0 && kept == 0 {
            return CacheRemapResult { remapped: false, reason: first_reason }
        }
        return CacheRemapResult { remapped: true, reason: "" }
    }
}

# 词法阶段缓存：查询锚点与进入状态必须同时一致；哈希只筛候选。
imply TextIncrementalCache<Token, State, K, N, Ast>: LexerCache<Token, State> {
    micro lookup_lexer_fragment(self, anchor: usize, entry_state: State) -> Option<LexerCacheFragment<Token, State>>
        where State: Equal
    {
        match self._lexer {
            case Some(lexer):
                if self._capacity == 0 {
                    return None
                }
                let slot: u64 = (anchor % self._capacity) as u64
                let candidate: Option<TextLexerCacheEntry<Token, State>> = lexer.get(slot)
                if candidate.is_some() && candidate.unwrap().anchor == anchor && candidate.unwrap().fragment.entry_state == entry_state {
                    return Some(candidate.unwrap().fragment)
                }
                return None
            case None:
                return None
        }
    }

    micro store_lexer_fragment(mut self, anchor: usize, fragment: LexerCacheFragment<Token, State>) -> unit {
        match self._lexer {
            case Some(lexer):
                if self._capacity > 0 {
                    let slot: u64 = (anchor % self._capacity) as u64
                    lexer.insert(slot, TextLexerCacheEntry { anchor: anchor, fragment: fragment })
                }
            case None: ()
        }
    }
}

# 语法阶段缓存：规则身份、起点、修订代次与上下文指纹同时复核；不依据哈希或单一位置命中。
imply TextIncrementalCache<Token, State, K, N, Ast>: ParserCache<K, N> {
    micro lookup_parser_rule(
        self,
        rule: ParserRuleIdentity,
        start: usize,
        revision_generation: usize,
        context_fingerprint: usize
    ) -> Option<ParserCachedRule<K, N>> {
        match self._parser {
            case Some(parser):
                if self._capacity == 0 {
                    return None
                }
                let slot: u64 = text_incremental_parser_slot(rule.index, start, revision_generation, context_fingerprint, self._capacity)
                let candidate: Option<ParserCachedRule<K, N>> = parser.get(slot)
                if candidate.is_some()
                    && candidate.unwrap().rule.index == rule.index
                    && candidate.unwrap().start == start
                    && candidate.unwrap().revision_generation == revision_generation
                    && candidate.unwrap().context_fingerprint == context_fingerprint {
                    return candidate
                }
                return None
            case None:
                return None
        }
    }

    micro store_parser_rule(mut self, entry: ParserCachedRule<K, N>) -> unit {
        match self._parser {
            case Some(parser):
                if self._capacity > 0 {
                    let slot: u64 = text_incremental_parser_slot(entry.rule.index, entry.start, entry.revision_generation, entry.context_fingerprint, self._capacity)
                    parser.insert(slot, entry)
                }
            case None: ()
        }
    }
}

# 提取阶段缓存：结构键由 Builder 侧分配；条目不携带可复用的绝对位置结论。
imply TextIncrementalCache<Token, State, K, N, Ast>: BuilderCache<u64, Ast> {
    micro lookup_builder_result(self, key: u64) -> Option<Ast> {
        match self._builder {
            case Some(builder):
                if self._capacity == 0 {
                    return None
                }
                let slot: u64 = key % (self._capacity as u64)
                let candidate: Option<TextBuilderCacheEntry<Ast>> = builder.get(slot)
                if candidate.is_some() && candidate.unwrap().structural_key == key {
                    return Some(candidate.unwrap().result)
                }
                return None
            case None:
                return None
        }
    }

    micro store_builder_result(mut self, key: u64, result: Ast) -> unit {
        match self._builder {
            case Some(builder):
                if self._capacity > 0 {
                    let slot: u64 = key % (self._capacity as u64)
                    builder.insert(slot, TextBuilderCacheEntry { structural_key: key, result: result })
                }
            case None: ()
        }
    }

    micro last_lookup_hit(self) -> bool {
        return false
    }

    micro last_miss_reason(self) -> utf8 {
        return "builder cache entry absent"
    }
}
