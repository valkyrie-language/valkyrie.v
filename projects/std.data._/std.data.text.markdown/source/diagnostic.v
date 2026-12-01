namespace std.data.text.markdown;

using std.diagnostic::{Diagnostic, Severity, Span, Error, Warning, new_span};

# markdown 包唯一诊断码表：变体决定稳定 code、严重度与展示文案。
# 同一 code 的不同文案拆为独立变体；运行期投影的文案以 `detail` 载荷承载。
unite MarkdownDiagnostic {
    LexIllegalCodePoint
    BuildBinarySource
    WeaveMathMalformed
    WeaveMermaidUnsupported
    [constructor]
    WeaveDocumentError { code: utf8, detail: utf8 }
}

micro markdown_diagnostic_code(kind: MarkdownDiagnostic) -> utf8 {
    match kind {
        case LexIllegalCodePoint: "markdown.lex.illegal_code_point"
        case BuildBinarySource: "markdown.build.binary_source"
        case WeaveMathMalformed: "markdown.weave.math_malformed"
        case WeaveMermaidUnsupported: "markdown.weave.mermaid_unsupported"
        case WeaveDocumentError(payload): payload.code
    }
}

micro markdown_diagnostic_severity(kind: MarkdownDiagnostic) -> Severity {
    match kind {
        case LexIllegalCodePoint: Warning
        case BuildBinarySource: Error
        case WeaveMathMalformed: Error
        case WeaveMermaidUnsupported: Error
        case WeaveDocumentError(_): Error
    }
}

micro markdown_diagnostic_message(kind: MarkdownDiagnostic) -> utf8 {
    match kind {
        case LexIllegalCodePoint: "不可见控制字符"
        case BuildBinarySource: "binary source is not markdown input"
        case WeaveMathMalformed: "math source failed to typeset"
        case WeaveMermaidUnsupported: "mermaid source is outside the supported subset"
        case WeaveDocumentError(payload): payload.detail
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
