namespace std.data.text;

using std.data.{DataOutcome};
using std.data.text.{TextSource, DataToken, LexerCache, TokenStream};
using std.types::{Option};

# 源 -> token 流。token 不复制词素，按 span 从源切回（无损）。
# 产出是有序快照流 `TokenStream`，保留有效与 trivia 两个通道。
# 恢复语义：非法源单元产出格式侧的 Illegal/Error 类 token 并继续扫描，
# 同时登记诊断；不得停在第一个非法单元，也不得静默吞掉它。
trait Lexer {
    type TokenKind;
    type Settings;
    type State;
    type Cache: LexerCache<DataToken<Self::TokenKind>, Self::State>;

    micro lex(self, source: TextSource, settings: Settings, cache: Option<Cache>) -> DataOutcome<TokenStream<TokenKind>>
}
