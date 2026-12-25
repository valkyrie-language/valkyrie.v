namespace std.data.text;

using std.collection::{HashMap};
using std.types::{Option, None};
using std.data.text;

class ParserRuleCache {
    _capacity: usize
    _entries: HashMap<u64, ParserCachedRule>
}

private micro parser_rule_cache_key(rule: usize, start: usize, capacity: usize) -> u64 {
    let position_bucket: usize = start % capacity
    let rule_bucket: usize = rule % capacity
    let distance_to_boundary: usize = capacity - rule_bucket
    if position_bucket >= distance_to_boundary {
        return (position_bucket - distance_to_boundary) as u64
    }
    return (position_bucket + rule_bucket) as u64
}

imply ParserRuleCache {
    micro new(capacity: usize) -> Self {
        return ParserRuleCache { _capacity: capacity, _entries: HashMap::new(0) }
    }

    micro length(self) -> usize {
        return self._entries.length()
    }

}

imply ParserRuleCache: ParserCache {
    micro lookup_parser_rule(self, rule: ParserRuleIdentity, start: usize) -> Option<ParserCachedRule> {
        if self._capacity == 0 {
            return None
        }
        let candidate: Option<ParserCachedRule> = self._entries.get(parser_rule_cache_key(rule.index, start, self._capacity))
        if candidate.is_some() {
            let entry: ParserCachedRule = candidate.unwrap()
            if entry.rule.index == rule.index && entry.start == start {
                return candidate
            }
        }
        return None
    }

    micro store_parser_rule(mut self, entry: ParserCachedRule) -> unit {
        let examined_length: usize = entry.examined_end - entry.start
        if self._capacity == 0 || examined_length > self._capacity {
            return
        }
        self._entries.insert(parser_rule_cache_key(entry.rule.index, entry.start, self._capacity), entry)
    }

}

imply ParserRuleCache {
    # An edit's beginning is the first changed token or lexical state. Keep
    # only entries that observed a strict prefix, including EOF lookahead.
    micro invalidate(mut self, edit_start: usize) -> unit {
        let entries = self._entries.values()
        self._entries.clear()
        let mut index: usize = 0
        while index < entries.length() {
            let entry: ParserCachedRule = entries.get_cardinal(index)
            if entry.start < edit_start && entry.examined_end <= edit_start {
                self.store_parser_rule(entry)
            }
            index = index + 1
        }
    }
}
