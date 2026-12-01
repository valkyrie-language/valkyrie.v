namespace std.data.binary.jar;

using std.diagnostic::{Diagnostic, Severity, Span, Error, new_span};

# 二进制 jar 缺陷诊断：code 固定，展示文案为运行期拼接，以载荷承载。
unite JarDiagnostic {
    [constructor]
    JarDefect { detail: utf8 }
}

micro jar_diagnostic_code(kind: JarDiagnostic) -> utf8 {
    match kind {
        case JarDefect(_): "std.data.binary.jar.defect"
    }
}

micro jar_diagnostic_severity(kind: JarDiagnostic) -> Severity {
    match kind {
        case JarDefect(_): Error
    }
}

micro jar_diagnostic_message(kind: JarDiagnostic) -> utf8 {
    match kind {
        case JarDefect(payload): payload.detail
    }
}

micro jar_diagnostic(kind: JarDiagnostic, span: Span) -> Diagnostic {
    return Diagnostic {
        code: jar_diagnostic_code(kind),
        severity: jar_diagnostic_severity(kind),
        message: jar_diagnostic_message(kind),
        span: span,
        related: new_span(0, 0)
    }
}

micro jar_diagnostic_related(kind: JarDiagnostic, span: Span, related: Span) -> Diagnostic {
    return Diagnostic {
        code: jar_diagnostic_code(kind),
        severity: jar_diagnostic_severity(kind),
        message: jar_diagnostic_message(kind),
        span: span,
        related: related
    }
}
