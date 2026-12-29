namespace std.data.text.markdown;

# Markdown 词法类与结构类标签。词素原文不重复存放，按 `span` 从绑定快照切回（无损）。
# 同类连续字符合并为一个 token（`###`、``` ``` ```、`**` 等 run），
# 配对/闭合与否是 parser 的判断，不属于 kind。
# token 形态统一为 `std.data.text::DataToken<MarkdownTokenKind>`，不另设富 token 表；
# 结构节点为 `std.data.text::SyntaxNode<MarkdownTokenKind, MarkdownTokenKind>`。
[tag(MarkdownTokenKindTag)]
unite MarkdownTokenKind {
    Text
    Whitespace
    Newline

    Hash
    Backtick
    Tilde
    Asterisk
    Underscore
    Equals

    BracketOpen
    BracketClose
    ParenOpen
    ParenClose
    AngleOpen
    AngleClose
    Minus
    Plus
    Pipe
    Colon

    Illegal

    # ── CST 容器类（语法段产出；token 类不变）──
    NodeDocument
    NodeHeading
    NodeParagraph
    NodeTable
    NodeTableRow
    NodeList
    NodeListItem
    NodeFence
    NodeFootnoteDef
    NodeThematicBreak
}
