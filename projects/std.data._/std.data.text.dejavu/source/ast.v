namespace std.data.text.dejavu;

using std.diagnostic.{Diagnostic, Span};

# dejavu 模板文档结构：文本/注释/代码标签与表达式句柄。
structure TemplateDocument {
    body: [TemplateSegment]
    expressions: [TemplateExpression]
    diagnostics: [Diagnostic]
}

enums TemplateSegmentKind {
    Text
    Comment
    CodeTag
    Expression
    Missing
}

structure TemplateSegment {
    kind: TemplateSegmentKind
    value: utf8
    expression: usize
    span: Span
}

structure TemplateExpression {
    text: utf8
    kind: TemplateExpressionKind
    span: Span
}

enums TemplateExpressionKind {
    Literal
    Name
    Binary
    Unary
    Pipe
    Test
    Call
    Member
    Index
    Object
    Group
}

micro template_empty_document() -> TemplateDocument {
    return TemplateDocument { body: [], expressions: [], diagnostics: [] }
}