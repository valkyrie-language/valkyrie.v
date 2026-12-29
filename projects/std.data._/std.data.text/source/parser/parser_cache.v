namespace std.data.text;

using std.types.{Option, None};
using std.data.text.{SyntaxNode, ParserRuleIdentity};

# 一条已缓存规则的复用事实：规则身份、起点、消费与观察区间、EOF 事实、
# 修订代次与上下文指纹，以及与位置无关的结构子树。
# 复用前必须核对规则身份、起点、代次、设置指纹、观察区间与 EOF 事实；
# 缓存只做候选筛选，不替代观察校验，也不驱动词法。
structure ParserCachedRule<K, N> {
    rule: ParserRuleIdentity
    start: usize
    consumed: usize
    examined_start: usize
    examined_end: usize
    observed_eof: bool
    revision_generation: usize
    context_fingerprint: usize
    subtree: SyntaxNode<K, N>
}

# 语法阶段规则结果缓存，作用域为同一文法实例与输入谱系。
# 各阶段缓存互不调用；实现可共享存储预算，但接口只暴露本阶段事实。
trait ParserCache<K, N> {
    micro lookup_parser_rule(self, rule: ParserRuleIdentity, start: usize, revision_generation: usize, context_fingerprint: usize) -> Option<ParserCachedRule<K, N>>
    micro store_parser_rule(mut self, entry: ParserCachedRule<K, N>) -> unit
}

# 观察校验：新一次解析覆盖的观察区间必须不窄于缓存条目，且 EOF 事实一致。
# 区间被编辑映射重定位后，由增量层把新观察区间回传本核对，不做前缀失效。
micro parser_rule_observations_still_valid<K, N>(entry: ParserCachedRule<K, N>, examined_end: usize, observed_eof: bool) -> bool {
    if entry.observed_eof != observed_eof {
        return false
    }
    return entry.examined_end <= examined_end
}

structure DisabledParserCache<K, N> {
}

imply DisabledParserCache<K, N>: ParserCache<K, N> {
    micro lookup_parser_rule(self, rule: ParserRuleIdentity, start: usize, revision_generation: usize, context_fingerprint: usize) -> Option<ParserCachedRule<K, N>> {
        return None
    }

    micro store_parser_rule(mut self, entry: ParserCachedRule<K, N>) -> unit {
        return
    }
}
