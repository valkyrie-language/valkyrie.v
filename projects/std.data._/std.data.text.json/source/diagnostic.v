namespace std.data.text.json;

using std.diagnostic.{Diagnostic, Severity, Span, Error, new_span};

# JSON 家族唯一诊断码表；运行期文案以 `detail` 载荷承载。
unite JsonDiagnostic {
    [constructor]
    JsonDefect { detail: utf8 }
}

micro json_diagnostic_code(kind: JsonDiagnostic) -> utf8 {
    match kind {
        case JsonDefect(_): "std.data.text.json.defect"
    }
}

micro json_diagnostic_severity(kind: JsonDiagnostic) -> Severity {
    match kind {
        case JsonDefect(_): Error
    }
}

micro json_diagnostic_message(kind: JsonDiagnostic) -> utf8 {
    match kind {
        case JsonDefect(payload): payload
    }
}

micro json_diagnostic(kind: JsonDiagnostic, span: Span) -> Diagnostic {
    return Diagnostic {
        code: json_diagnostic_code(kind),
        severity: json_diagnostic_severity(kind),
        message: json_diagnostic_message(kind),
        span: span,
        related: new_span(0, 0)
    }
}
