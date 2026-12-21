namespace std.data.text.von;

using std.data.text.von;

using std.diagnostic::{Diagnostic, Severity, Span, Error, new_span};

# von 包唯一诊断码表；运行期文案以 `detail` 载荷承载。
unite VonDiagnostic {
    [constructor]
    VonDefect { detail: utf8 }
}

micro von_diagnostic_code(kind: VonDiagnostic) -> utf8 {
    match kind {
        case VonDefect(_): "std.data.text.von.defect"
    }
}

micro von_diagnostic_severity(kind: VonDiagnostic) -> Severity {
    match kind {
        case VonDefect(_): Error
    }
}

micro von_diagnostic_message(kind: VonDiagnostic) -> utf8 {
    match kind {
        case VonDefect(payload): payload
    }
}

micro von_diagnostic(kind: VonDiagnostic, span: Span) -> Diagnostic {
    return Diagnostic {
        code: von_diagnostic_code(kind),
        severity: von_diagnostic_severity(kind),
        message: von_diagnostic_message(kind),
        span: span,
        related: new_span(0, 0)
    }
}

micro von_diagnostic_related(kind: VonDiagnostic, span: Span, related: Span) -> Diagnostic {
    return Diagnostic {
        code: von_diagnostic_code(kind),
        severity: von_diagnostic_severity(kind),
        message: von_diagnostic_message(kind),
        span: span,
        related: related
    }
}
