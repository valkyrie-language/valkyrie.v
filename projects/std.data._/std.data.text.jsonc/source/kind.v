namespace std.data.text.jsonc;

[tag(JsoncTokenKindTag)]
unite JsoncTokenKind {
    Whitespace
    LineComment
    BlockComment
    BraceOpen
    BraceClose
    BracketOpen
    BracketClose
    Comma
    Colon
    String
    Number
    LiteralTrue
    LiteralFalse
    LiteralNull
    Illegal
}
