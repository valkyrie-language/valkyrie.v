namespace document.markdown;

using std.diagnostic::{Diagnostic, Severity, Span, Error, new_span};

# markdown 产品装配适配器的诊断码表：渲染/绘图/排版/编号相关缺陷归上层适配器。
# 词法非法码位诊断归格式包 `std.data.text.markdown`，不在此重复定义。

unite MarkdownDiagnostic {
    WeaveMathMalformed
    WeaveMermaidUnsupported
    [constructor]
    WeaveDocumentError { code: utf8, detail: utf8 }
}

micro markdown_diagnostic_code(kind: MarkdownDiagnostic) -> utf8 {
    match kind {
        case WeaveMathMalformed: "markdown.weave.math_malformed"
        case WeaveMermaidUnsupported: "markdown.weave.mermaid_unsupported"
        case WeaveDocumentError(payload): payload.code
    }
}

micro markdown_diagnostic_severity(kind: MarkdownDiagnostic) -> Severity {
    match kind {
        case WeaveMathMalformed: Error
        case WeaveMermaidUnsupported: Error
        case WeaveDocumentError(_): Error
    }
}

micro markdown_diagnostic_message(kind: MarkdownDiagnostic) -> utf8 {
    match kind {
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
