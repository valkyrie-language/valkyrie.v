namespace std.data.text.wat;

using std.diagnostic::{Diagnostic, Severity, Span, Error, new_span};

# wat 包唯一诊断码表；运行期文案以 `detail` 载荷承载。
unite WatDiagnostic {
    [constructor]
    WatDefect { detail: utf8 }
}

micro wat_diagnostic_code(kind: WatDiagnostic) -> utf8 {
    match kind {
        case WatDefect(_): "std.data.text.wat.defect"
    }
}

micro wat_diagnostic_severity(kind: WatDiagnostic) -> Severity {
    match kind {
        case WatDefect(_): Error
    }
}

micro wat_diagnostic_message(kind: WatDiagnostic) -> utf8 {
    match kind {
        case WatDefect(payload): payload.detail
    }
}

micro wat_diagnostic(kind: WatDiagnostic, span: Span) -> Diagnostic {
    return Diagnostic {
        code: wat_diagnostic_code(kind),
        severity: wat_diagnostic_severity(kind),
        message: wat_diagnostic_message(kind),
        span: span,
        related: new_span(0, 0)
    }
}

micro wat_diagnostic_related(kind: WatDiagnostic, span: Span, related: Span) -> Diagnostic {
    return Diagnostic {
        code: wat_diagnostic_code(kind),
        severity: wat_diagnostic_severity(kind),
        message: wat_diagnostic_message(kind),
        span: span,
        related: related
    }
}
