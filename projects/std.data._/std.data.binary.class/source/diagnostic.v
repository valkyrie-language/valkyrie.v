namespace std.data.binary.`class`;

using std.diagnostic::{Diagnostic, Severity, Span, Error, new_span};

# 二进制 class 缺陷诊断：code 固定，展示文案为运行期拼接，以载荷承载。
unite ClassDiagnostic {
    [constructor]
    ClassDefect { detail: utf8 }
}

micro class_diagnostic_code(kind: ClassDiagnostic) -> utf8 {
    match kind {
        case ClassDefect(_): "std.data.binary.class.defect"
    }
}

micro class_diagnostic_severity(kind: ClassDiagnostic) -> Severity {
    match kind {
        case ClassDefect(_): Error
    }
}

micro class_diagnostic_message(kind: ClassDiagnostic) -> utf8 {
    match kind {
        case ClassDefect(payload): payload.detail
    }
}

micro class_diagnostic(kind: ClassDiagnostic, span: Span) -> Diagnostic {
    return Diagnostic {
        code: class_diagnostic_code(kind),
        severity: class_diagnostic_severity(kind),
        message: class_diagnostic_message(kind),
        span: span,
        related: new_span(0, 0)
    }
}

micro class_diagnostic_related(kind: ClassDiagnostic, span: Span, related: Span) -> Diagnostic {
    return Diagnostic {
        code: class_diagnostic_code(kind),
        severity: class_diagnostic_severity(kind),
        message: class_diagnostic_message(kind),
        span: span,
        related: related
    }
}
