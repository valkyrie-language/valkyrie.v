namespace std.data.text;

using std.types.{Option, None};
using std.data.text.{SyntaxNode, ParserRuleIdentity, TokenSlotIndex};

# 一条已缓存规则的复用事实：规则身份、起点、消费与观察区间、EOF 事实、
# 修订代次与上下文指纹，以及与位置无关的结构子树。
# 复用前必须核对规则身份、起点、代次、设置指纹、进入状态、观察区间与 EOF 事实；
# 坐标单位全部是 token 槽位（不是 UTF-8 字节），缓存只做候选筛选。
structure ParserCachedRule<K, N> {
    rule: ParserRuleIdentity
    start: usize
    consumed: usize
    examined_start: usize
    examined_end: usize
    observed_eof: bool
    revision_generation: usize
    context_fingerprint: usize
    entry_state: usize
    subtree: SyntaxNode<K, N>
}

# 语法阶段规则结果缓存，作用域为同一文法实例与输入谱系。
# 各阶段缓存互不调用；实现可共享存储预算，但接口只暴露本阶段事实。
trait ParserCache<K, N> {
    micro lookup_parser_rule(self, rule: ParserRuleIdentity, start: usize, revision_generation: usize, context_fingerprint: usize) -> Option<ParserCachedRule<K, N>>
    micro store_parser_rule(mut self, entry: ParserCachedRule<K, N>) -> unit
}

# 观察与状态校验：核对规则起点、进入时的解析/词法状态、上下文指纹、token 槽位观察区间
# 合法性与 EOF 事实；不再拿外层累计 `examined_end` 或外层粘性 EOF 标志自证。
micro parser_rule_observations_still_valid<K, N>(
    entry: ParserCachedRule<K, N>,
    start: TokenSlotIndex,
    current_entry_state: usize,
    context_fingerprint: usize,
    stream_token_count: usize,
    stream_input_complete: bool
) -> bool {
    if entry.start != start.slot || entry.context_fingerprint != context_fingerprint {
        return false
    }
    if entry.entry_state != current_entry_state {
        return false
    }
    if entry.examined_start > entry.examined_end || start.slot + entry.consumed > stream_token_count {
        return false
    }
    if entry.observed_eof {
        # 记录过 EOF 的条目只有在当前流确实在观察槽位处终结（且非不完整截断误报）时才可复用。
        if entry.examined_end + 1 < stream_token_count {
            return false
        }
        if !stream_input_complete && start.slot + entry.consumed < entry.examined_end {
            return false
        }
    }
    return true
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
