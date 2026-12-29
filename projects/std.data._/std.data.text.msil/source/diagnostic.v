namespace std.data.text.msil;

using std.diagnostic::{Diagnostic, Severity, Span, Error, new_span};

# msil 包唯一诊断码表；运行期文案以 `detail` 载荷承载。
unite MsilDiagnostic {
    [constructor]
    MsilDefect { detail: utf8 }
}

micro msil_diagnostic_code(kind: MsilDiagnostic) -> utf8 {
    match kind {
        case MsilDefect(_): "std.data.text.msil.defect"
    }
}

micro msil_diagnostic_severity(kind: MsilDiagnostic) -> Severity {
    match kind {
        case MsilDefect(_): Error
    }
}

micro msil_diagnostic_message(kind: MsilDiagnostic) -> utf8 {
    match kind {
        case MsilDefect(payload): payload
    }
}

micro msil_diagnostic(kind: MsilDiagnostic, span: Span) -> Diagnostic {
    return Diagnostic {
        code: msil_diagnostic_code(kind),
        severity: msil_diagnostic_severity(kind),
        message: msil_diagnostic_message(kind),
        span: span,
        related: new_span(0, 0)
    }
}

micro msil_diagnostic_related(kind: MsilDiagnostic, span: Span, related: Span) -> Diagnostic {
    return Diagnostic {
        code: msil_diagnostic_code(kind),
        severity: msil_diagnostic_severity(kind),
        message: msil_diagnostic_message(kind),
        span: span,
        related: related
    }
}

micro new_msil_diagnostic(message: utf8, start: usize, stop: usize) -> Diagnostic {
    return msil_diagnostic(MsilDefect { detail: message }, new_span(start, stop))
}
