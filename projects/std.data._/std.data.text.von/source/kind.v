namespace std.data.text.von;

# VON 词法类别标签。词素原文不重复存放，按 `span` 从绑定源快照切回（无损）。
# token 形态统一为 `std.data.text::DataToken<VonTokenKind>`，不另设富 token 表。
enums VonTokenKind {
    Identifier
    StringLiteral
    NumberLiteral
    BooleanLiteral
    LeftBrace
    RightBrace
    LeftBracket
    RightBracket
    Colon
    Comma
    EndOfFile
}
