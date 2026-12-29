namespace std.data.text;

using std.data.{DataOutcome};
using std.data.text.{ParserCache, TokenStream, SyntaxTree};
using std.types.{Option};

# 词法流 -> 无损结构树。树保存全部 token 与容器层次（trivia 不丢、可回写），
# 不做语义裁剪。输入是词法层产出的完整有序快照流（含 trivia 通道）。
# 恢复语义：按格式声明的同步点跳到安全边界，跳过内容挂 `Poison`，
# 未闭合结构以 `Missing` 占位闭合；深度或预算超限记 `Error` 诊断并对超深子树
# 挂 `Poison`，不得崩溃。
trait Parser {
    type TokenKind;
    type SyntaxKind;
    type Settings;
    type Cache: ParserCache<TokenKind, SyntaxKind>;

    micro parse(self, tokens: TokenStream<TokenKind>, settings: Settings, cache: Option<Cache>) -> DataOutcome<SyntaxTree<TokenKind, SyntaxKind>>
}
