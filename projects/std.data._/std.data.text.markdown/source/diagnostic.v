namespace std.data.text.markdown;

using std.diagnostic::{Diagnostic, Severity, Span, Warning, new_span};

# markdown 格式包唯一诊断码表：只覆盖词法/结构文法缺陷。
# 渲染、绘图、排版、编号与产品组装相关诊断归上层 `document.markdown` 适配器。

unite MarkdownDiagnostic {
    LexIllegalCodePoint
}

micro markdown_diagnostic_code(kind: MarkdownDiagnostic) -> utf8 {
    match kind {
        case LexIllegalCodePoint: "markdown.lex.illegal_code_point"
    }
}

micro markdown_diagnostic_severity(kind: MarkdownDiagnostic) -> Severity {
    match kind {
        case LexIllegalCodePoint: Warning
    }
}

micro markdown_diagnostic_message(kind: MarkdownDiagnostic) -> utf8 {
    match kind {
        case LexIllegalCodePoint: "不可见控制字符"
    }
}

micro markdown_diagnostic(kind: MarkdownDiagnostic, span: Span) -> Diagnostic {
    return Diagnostic {
        code: markdown_diagnostic_code(kind),
        severity: markdown_diagnostic_severity(kind),
        message: markdown_diagnostic_message(kind),
        span: span,
        related: new_span(0, 0)
    }
}

micro markdown_diagnostic_related(kind: MarkdownDiagnostic, span: Span, related: Span) -> Diagnostic {
    return Diagnostic {
        code: markdown_diagnostic_code(kind),
        severity: markdown_diagnostic_severity(kind),
        message: markdown_diagnostic_message(kind),
        span: span,
        related: related
    }
}
