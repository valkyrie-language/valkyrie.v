namespace std.data.text;

using std.types.{Option, None};
using std.diagnostic.{Span};

# 词法阶段复用片段：锚点、进入/退出状态、已观察区间与 EOF 事实一起保存。
# 命中后复用前必须由词法层核对：修订代次、进入状态、观察区间与 EOF 事实仍然成立；
# 片段本身不决定文法，也不反向生成身份。
structure LexerCacheFragment<Token, State> {
    revision_generation: usize
    entry_state: State
    exit_state: State
    tokens: [Token]
    consumed: Span
    examined: Span
    observed_end_of_input: bool
}

trait LexerCache<Token, State> {
    # 按锚点与进入状态查找候选；状态不等价或观察区间失效时返回 None，由调用方重扫。
    micro lookup_lexer_fragment(self, anchor: usize, entry_state: State) -> Option<LexerCacheFragment<Token, State>>
    micro store_lexer_fragment(mut self, anchor: usize, fragment: LexerCacheFragment<Token, State>) -> unit
}
