namespace std.data.text.wit;

using std.diagnostic::{Diagnostic, Severity, Span, Error, new_span};

# wit 包唯一诊断码表；运行期文案以 `detail` 载荷承载。
unite WitDiagnostic {
    [constructor]
    WitDefect { detail: utf8 }
}

micro wit_diagnostic_code(kind: WitDiagnostic) -> utf8 {
    match kind {
        case WitDefect(_): "std.data.text.wit.defect"
    }
}

micro wit_diagnostic_severity(kind: WitDiagnostic) -> Severity {
    match kind {
        case WitDefect(_): Error
    }
}

micro wit_diagnostic_message(kind: WitDiagnostic) -> utf8 {
    match kind {
        case WitDefect(payload): payload.detail
    }
}

micro wit_diagnostic(kind: WitDiagnostic, span: Span) -> Diagnostic {
    return Diagnostic {
        code: wit_diagnostic_code(kind),
        severity: wit_diagnostic_severity(kind),
        message: wit_diagnostic_message(kind),
        span: span,
        related: new_span(0, 0)
    }
}

micro wit_diagnostic_related(kind: WitDiagnostic, span: Span, related: Span) -> Diagnostic {
    return Diagnostic {
        code: wit_diagnostic_code(kind),
        severity: wit_diagnostic_severity(kind),
        message: wit_diagnostic_message(kind),
        span: span,
        related: related
    }
}
