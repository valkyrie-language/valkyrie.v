namespace std.data.text;

using std.collection::{HashMap};
using std.types::{Option, None};
using std.data.text;

structure TextLexerCacheEntry<Token, State> {
    anchor: usize
    fragment: LexerCacheFragment<Token, State>
}

structure TextBuilderCacheEntry<Result> {
    structural_key: u64
    result: Result
}

# Scoped to one document lineage and one set of grammar and build options.
# The total budget is measured in slots, split between the three stages.
# Collisions replace a slot; a key comparison prevents false hits.
class TextIncrementalCache<Token, State, Result> {
    _version: usize
    _lexer_capacity: usize
    _builder_capacity: usize
    _lexer: HashMap<u64, TextLexerCacheEntry<Token, State>>
    _parser: ParserRuleCache
    _builder: HashMap<u64, TextBuilderCacheEntry<Result>>
}

imply TextIncrementalCache<Token, State, Result> {
    micro new(version: usize, capacity: usize) -> Self {
        let parser_capacity: usize = capacity / 3
        let lexer_capacity: usize = (capacity - parser_capacity) / 2
        return Self {
            _version: version,
            _lexer_capacity: lexer_capacity,
            _builder_capacity: capacity - parser_capacity - lexer_capacity,
            _lexer: HashMap::new(0),
            _parser: ParserRuleCache::new(parser_capacity),
            _builder: HashMap::new(0)
        }
    }

    micro version(self) -> usize {
        return self._version
    }

    # A caller must identify the first changed token or boundary observation.
    # Without a lexical remapping proof, drop lexical candidates on edits.
    # Builder keys must identify immutable structural input and build options.
    micro advance_version(mut self, previous: usize, next: usize, first_changed_token: usize) -> bool {
        if previous != self._version || next <= previous {
            return false
        }
        self._lexer.clear()
        self._parser.invalidate(first_changed_token)
        self._version = next
        return true
    }

    micro entry_count(self) -> usize {
        return self._lexer.length() + self._parser.length() + self._builder.length()
    }
}

imply TextIncrementalCache<Token, State, Result>: LexerCache<Token, State> {
    micro lookup_lexer_fragment(self, anchor: usize) -> Option<LexerCacheFragment<Token, State>> {
        if self._lexer_capacity == 0 {
            return None
        }
        let candidate: Option<TextLexerCacheEntry<Token, State>> = self._lexer.get((anchor % self._lexer_capacity) as u64)
        if candidate.is_some() && candidate.unwrap().anchor == anchor {
            return Some(candidate.unwrap().fragment)
        }
        return None
    }

    micro store_lexer_fragment(mut self, anchor: usize, fragment: LexerCacheFragment<Token, State>) -> unit {
        if self._lexer_capacity > 0 {
            let slot: u64 = (anchor % self._lexer_capacity) as u64
            self._lexer.insert(slot, TextLexerCacheEntry { anchor: anchor, fragment: fragment })
        }
    }
}

imply TextIncrementalCache<Token, State, Result>: ParserCache {
    micro lookup_parser_rule(self, rule: ParserRuleIdentity, start: usize) -> Option<ParserCachedRule> {
        return self._parser.lookup_parser_rule(rule, start)
    }

    micro store_parser_rule(mut self, entry: ParserCachedRule) -> unit {
        self._parser.store_parser_rule(entry)
    }
}

# The key is an exact structural identity assigned by the builder's input
# owner within this scope. A digest alone cannot serve as this key.
imply TextIncrementalCache<Token, State, Result>: BuilderCache<u64, Result> {
    micro lookup_builder_result(self, key: u64) -> Option<Result> {
        if self._builder_capacity == 0 {
            return None
        }
        let candidate: Option<TextBuilderCacheEntry<Result>> = self._builder.get(key % (self._builder_capacity as u64))
        if candidate.is_some() && candidate.unwrap().structural_key == key {
            return Some(candidate.unwrap().result)
        }
        return None
    }

    micro store_builder_result(mut self, key: u64, result: Result) -> unit {
        if self._builder_capacity > 0 {
            let slot: u64 = key % (self._builder_capacity as u64)
            self._builder.insert(slot, TextBuilderCacheEntry { structural_key: key, result: result })
        }
    }
}
