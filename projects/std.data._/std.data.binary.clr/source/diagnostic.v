namespace std.data.binary.clr;

using std.diagnostic::{Diagnostic, Severity, Span, Error, new_span};

# 二进制 clr 缺陷诊断：code 固定，展示文案为运行期拼接，以载荷承载。
unite ClrDiagnostic {
    [constructor]
    ClrDefect { detail: utf8 }
}

micro clr_diagnostic_code(kind: ClrDiagnostic) -> utf8 {
    match kind {
        case ClrDefect(_): "std.data.binary.clr.defect"
    }
}

micro clr_diagnostic_severity(kind: ClrDiagnostic) -> Severity {
    match kind {
        case ClrDefect(_): Error
    }
}

micro clr_diagnostic_message(kind: ClrDiagnostic) -> utf8 {
    match kind {
        case ClrDefect(payload): payload.detail
    }
}

micro clr_diagnostic(kind: ClrDiagnostic, span: Span) -> Diagnostic {
    return Diagnostic {
        code: clr_diagnostic_code(kind),
        severity: clr_diagnostic_severity(kind),
        message: clr_diagnostic_message(kind),
        span: span,
        related: new_span(0, 0)
    }
}

micro clr_diagnostic_related(kind: ClrDiagnostic, span: Span, related: Span) -> Diagnostic {
    return Diagnostic {
        code: clr_diagnostic_code(kind),
        severity: clr_diagnostic_severity(kind),
        message: clr_diagnostic_message(kind),
        span: span,
        related: related
    }
}
