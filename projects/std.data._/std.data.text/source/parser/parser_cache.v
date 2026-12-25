namespace std.data.text;

using std.types::{Option, None};
using std.data.text;

# A successful rule and its observed input boundary. The subtree is the
# current runtime's position-independent representation of its output.
structure ParserCachedRule {
    rule: ParserRuleIdentity
    start: usize
    consumed: usize
    examined_end: usize
    subtree: GreenNode
}

# A cache is scoped to one grammar and input lineage. The parser credits only
# observations known to remain valid; the cache itself does not drive lexing.
trait ParserCache {
    micro lookup_parser_rule(self, rule: ParserRuleIdentity, start: usize) -> Option<ParserCachedRule>
    micro store_parser_rule(mut self, entry: ParserCachedRule) -> unit
}

structure DisabledParserCache {
}

imply DisabledParserCache: ParserCache {
    micro lookup_parser_rule(self, rule: ParserRuleIdentity, start: usize) -> Option<ParserCachedRule> {
        return None
    }

    micro store_parser_rule(mut self, entry: ParserCachedRule) -> unit {
        return
    }
}
