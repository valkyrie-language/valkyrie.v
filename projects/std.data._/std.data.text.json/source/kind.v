namespace std.data.text.json;

# Token kinds over the shared `TextSource`. The literal spelling is recovered
# from the source span; the kind never carries the decoded text.
[tag(JsonTokenKindTag)]
unite JsonTokenKind {
    Whitespace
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

# Syntax node kinds for the retained JSON CST. The three family variants share
# this node-kind vocabulary; variant-specific trivia stays outside the value
# tree.
[tag(JsonSyntaxKindTag)]
unite JsonSyntaxKind {
    JsonRoot
    JsonObject
    JsonMember
    JsonArray
    JsonString
    JsonNumber
    JsonBoolean
    JsonNull
}
