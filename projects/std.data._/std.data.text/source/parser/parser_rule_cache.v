namespace std.data.text;

using std.collection.{HashMap};
using std.data.text.{ParserCache, ParserCachedRule, ParserRuleIdentity};
using std.types.{Option, Some, None};

# 规则结果索引：条目身份含规则、起点、修订代次与上下文指纹；观察区间只用于
# 复用前核对，不作为前缀失效依据。
class ParserRuleCache<K, N> {
    _capacity: usize
    _entries: HashMap<u64, ParserCachedRule<K, N>>
}

private micro parser_rule_cache_key(rule: usize, start: usize, revision_generation: usize, context_fingerprint: usize, capacity: usize) -> u64 {
    let rule_bucket: usize = rule % capacity
    let start_bucket: usize = start % capacity
    let generation_bucket: usize = revision_generation % capacity
    let fingerprint_bucket: usize = context_fingerprint % capacity
    return (rule_bucket * 31 + start_bucket * 17 + generation_bucket * 7 + fingerprint_bucket) as u64
}

imply ParserRuleCache<K, N> {
    micro new(capacity: usize) -> Self {
        return ParserRuleCache { _capacity: capacity, _entries: HashMap::new(0) }
    }

    micro length(self) -> usize {
        return self._entries.length()
    }
}

imply ParserRuleCache<K, N>: ParserCache<K, N> {
    micro lookup_parser_rule(self, rule: ParserRuleIdentity, start: usize, revision_generation: usize, context_fingerprint: usize) -> Option<ParserCachedRule<K, N>> {
        if self._capacity == 0 {
            return None
        }
        let candidate: Option<ParserCachedRule<K, N>> = self._entries.get(parser_rule_cache_key(rule.index, start, revision_generation, context_fingerprint, self._capacity))
        if candidate.is_some() {
            let entry: ParserCachedRule<K, N> = candidate.unwrap()
            if entry.rule.index == rule.index && entry.start == start && entry.revision_generation == revision_generation && entry.context_fingerprint == context_fingerprint {
                return Some(entry)
            }
        }
        return None
    }

    micro store_parser_rule(mut self, entry: ParserCachedRule<K, N>) -> unit {
        if self._capacity == 0 {
            return
        }
        let examined_length: usize = entry.examined_end - entry.examined_start
        if examined_length > self._capacity {
            return
        }
        self._entries.insert(parser_rule_cache_key(entry.rule.index, entry.start, entry.revision_generation, entry.context_fingerprint, self._capacity), entry)
    }
}

imply ParserRuleCache<K, N> {
    # 观察区间与编辑区间 [changed_start, changed_end) 相交的条目失效；
    # 保存了 EOF 观察的条目在尾部编辑越过其观察末端时一并失效。
    # 未覆盖编辑区间的条目保留；复用时仍按观察区间与 EOF 事实重新核对，
    # 不做“仅按前缀保留”的保守失效，也不提前放弃后缀复用。
    micro invalidate_range(mut self, changed_start: usize, changed_end: usize) -> unit {
        let entries = self._entries.values()
        self._entries.clear()
        let mut index: usize = 0
        while index < entries.length() {
            let entry: ParserCachedRule<K, N> = entries.get_cardinal(index)
            let overlaps: bool = entry.examined_start < changed_end && entry.examined_end > changed_start
            let eof_broken: bool = entry.observed_eof && changed_end > entry.examined_end
            if !overlaps && !eof_broken {
                self.store_parser_rule(entry)
            }
            index = index + 1
        }
    }

    micro invalidate_all(mut self) -> unit {
        self._entries.clear()
    }
}
