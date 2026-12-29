namespace std.data.text.dejavu;

# 空白控制级别（单侧可剥离宽度阶梯）。
# marker 拼写：`none` 无 marker，`ws` ↔ `_`，`nl` ↔ `-`，`ws_nl` ↔ `~`，`all` ↔ `=`。
unite TemplateTrim {
    TrimNone
    TrimWhitespace
    TrimNewline
    TrimWhitespaceNewline
    TrimAll
}

# 词法类别 K：无负载变体的拼写按 span 从快照切回；`CodeOpen`/`CodeClose`
# 仅带 trim 级别负载，不带文本。
[tag(TemplateTokenKindTag)]
unite TemplateTokenKind {
    # ── 文本区 token ──
    Text
    Trimmed
    Comment
    CodeEscape

    # ── 定界 token ──
    [constructor]
    CodeOpen { trim: TemplateTrim }
    [constructor]
    CodeClose { trim: TemplateTrim }

    # ── 代码区 token ──
    CodeWhitespace
    Identifier
    Number
    String

    LiteralTrue
    LiteralFalse
    LiteralNull

    KeywordIf
    KeywordElse
    KeywordEnd
    KeywordLoop
    KeywordIn
    KeywordBreak
    KeywordContinue
    KeywordIs
    KeywordNot
    KeywordExtends
    KeywordBlock
    KeywordSuper
    KeywordInclude
    KeywordWith
    KeywordOnly
    KeywordWithout
    KeywordContext
    KeywordPartial
    KeywordMacro
    KeywordCall
    KeywordFrom
    KeywordImport
    KeywordAs

    Pipe
    Or
    And
    EqualEqual
    BangEqual
    LessEqual
    GreaterEqual
    Less
    Greater
    Plus
    Minus
    Star
    Slash
    Percent
    Bang
    Dot
    Comma
    Assign
    ParenOpen
    ParenClose
    BracketOpen
    BracketClose
    BraceOpen
    BraceClose
    Colon

    Illegal
}

# CST 容器类别 N：与词法类别 K 分离；节点只存相对宽度，范围由视图累计。
[tag(TemplateNodeKindTag)]
unite TemplateNodeKind {
    NodeRoot
    NodeInterpolation
    NodeIf
    NodeElseIf
    NodeElse
    NodeLoop
    NodeBreak
    NodeContinue
    NodeExtends
    NodeBlock
    NodeSuper
    NodeInclude
    NodePartial
    NodeMacro
    NodeCall
    NodeImport
    NodeUnsupported
    NodeExpressionBinary
    NodeExpressionUnary
    NodeExpressionPipe
    NodeExpressionTest
    NodeExpressionCall
    NodeExpressionMember
    NodeExpressionIndex
    NodeExpressionObject
    NodeExpressionObjectEntry
    NodeExpressionGroup
}

# 带负载变体的谓词（unite 相等比较只适用于无负载变体）。
micro template_kind_is_code_open(kind: TemplateTokenKind) -> bool {
    match kind {
        case CodeOpen(payload):
            return true
        else:
            return false
    }
}
