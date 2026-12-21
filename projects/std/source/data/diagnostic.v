namespace std.data;

using std.data;

using std.diagnostic::{Diagnostic, Severity, Span, Error, new_span};

# std.data 包唯一诊断码表：变体决定稳定 code、严重度与展示文案。
enums DataDiagnostic {
    CstMalformedSpanToken
    CstMalformedSpanNode
    CstSpanEscape
}

micro std_data_diagnostic_code(kind: DataDiagnostic) -> utf8 {
    match kind {
        case CstMalformedSpanToken: "std.data.cst.malformed_span"
        case CstMalformedSpanNode: "std.data.cst.malformed_span"
        case CstSpanEscape: "std.data.cst.span_escape"
    }
}

micro std_data_diagnostic_severity(kind: DataDiagnostic) -> Severity {
    match kind {
        case CstMalformedSpanToken: Error
        case CstMalformedSpanNode: Error
        case CstSpanEscape: Error
    }
}

micro std_data_diagnostic_message(kind: DataDiagnostic) -> utf8 {
    match kind {
        case CstMalformedSpanToken: "span 形态非法：end 早于 start"
        case CstMalformedSpanNode: "节点 span 形态非法：end 早于 start"
        case CstSpanEscape: "子节点 span 越出父节点 span"
    }
}

micro std_data_diagnostic(kind: DataDiagnostic, span: Span) -> Diagnostic {
    return Diagnostic {
        code: std_data_diagnostic_code(kind),
        severity: std_data_diagnostic_severity(kind),
        message: std_data_diagnostic_message(kind),
        span: span,
        related: new_span(0, 0)
    }
}

micro std_data_diagnostic_related(kind: DataDiagnostic, span: Span, related: Span) -> Diagnostic {
    return Diagnostic {
        code: std_data_diagnostic_code(kind),
        severity: std_data_diagnostic_severity(kind),
        message: std_data_diagnostic_message(kind),
        span: span,
        related: related
    }
}
