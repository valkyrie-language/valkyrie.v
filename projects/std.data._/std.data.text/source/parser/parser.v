namespace std.data.text;

using std.data.{DataOutcome};
using std.data.text.{DataCstNode, DataToken, ParserCache, TokenStream};
using std.types::{Option};

# token 流 -> CST。CST 保全部 token 与容器层次（trivia 不丢、可回写），
# 不做语义裁剪。输入是词法层产出的完整有序快照流（含 trivia 通道）。
# 恢复语义：按格式声明的同步点跳到安全边界，丢弃内容挂 `Poison`，
# 未闭合结构以 `Missing` 占位闭合；深度超限记 `Error` 诊断并对超深子树
# 挂 `Poison`，不得崩溃。
trait Parser {
    type TokenKind;
    type Settings;
    type Cache: ParserCache;

    micro parse(self, tokens: TokenStream<TokenKind>, settings: Settings, cache: Option<Cache>) -> DataOutcome<DataCstNode<TokenKind>>
}
