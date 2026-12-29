namespace std.data.text.json5;

[tag(Json5TokenKindTag)]
unite Json5TokenKind {
    Whitespace
    LineComment
    BlockComment
    BraceOpen
    BraceClose
    BracketOpen
    BracketClose
    Comma
    Colon
    DoubleString
    SingleString
    Identifier
    Number
    LiteralTrue
    LiteralFalse
    LiteralNull
    Infinity
    NotANumber
    Illegal
}
