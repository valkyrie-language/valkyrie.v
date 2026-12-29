namespace std.data.text.mermaid;

using std.diagnostic::{Diagnostic, Severity, Span, Error, Warning, new_span};

# mermaid 格式包诊断码表：只登记词法/语法缺陷；产品装配诊断归
# `document.mermaid` 适配器。变体决定稳定 code、严重度与展示文案。

enums MermaidDiagnostic {

    LexMalformedArrowMissingHead
    LexMalformedArrowMissingBody
    LexLoneAngleBracket
    LexMalformedArrowDashRunWithoutHead
    LexMalformedArrowSequenceWithoutSecondHead
    LexLoneDashOutsideArrow
    LexLoneArrowHead

    ParseUnexpectedStatement
}

micro mermaid_diagnostic_code(kind: MermaidDiagnostic) -> utf8 {
    match kind {
        case LexMalformedArrowMissingHead: "mermaid.lex.malformed_arrow"
        case LexMalformedArrowMissingBody: "mermaid.lex.malformed_arrow"
        case LexLoneAngleBracket: "mermaid.lex.malformed_arrow"
        case LexMalformedArrowDashRunWithoutHead: "mermaid.lex.malformed_arrow"
        case LexMalformedArrowSequenceWithoutSecondHead: "mermaid.lex.malformed_arrow"
        case LexLoneDashOutsideArrow: "mermaid.lex.malformed_arrow"
        case LexLoneArrowHead: "mermaid.lex.malformed_arrow"
        case ParseUnexpectedStatement: "mermaid.parse.unexpected_statement"
    }
}

micro mermaid_diagnostic_severity(kind: MermaidDiagnostic) -> Severity {
    match kind {
        case LexMalformedArrowMissingHead: Warning
        case LexMalformedArrowMissingBody: Warning
        case LexLoneAngleBracket: Warning
        case LexMalformedArrowDashRunWithoutHead: Warning
        case LexMalformedArrowSequenceWithoutSecondHead: Warning
        case LexLoneDashOutsideArrow: Warning
        case LexLoneArrowHead: Warning
        case ParseUnexpectedStatement: Error
    }
}

micro mermaid_diagnostic_message(kind: MermaidDiagnostic) -> utf8 {
    match kind {
        case LexMalformedArrowMissingHead: "bidirectional arrow misses its head"
        case LexMalformedArrowMissingBody: "bidirectional arrow misses its body"
        case LexLoneAngleBracket: "lone angle bracket"
        case LexMalformedArrowDashRunWithoutHead: "dash run without its arrow head"
        case LexMalformedArrowSequenceWithoutSecondHead: "sequence arrow misses its second head"
        case LexLoneDashOutsideArrow: "lone dash outside an arrow"
        case LexLoneArrowHead: "lone arrow head"
        case ParseUnexpectedStatement: "statement outside the supported mermaid subset"
    }
}

micro mermaid_diagnostic(kind: MermaidDiagnostic, span: Span) -> Diagnostic {
    return Diagnostic {
        code: mermaid_diagnostic_code(kind),
        severity: mermaid_diagnostic_severity(kind),
        message: mermaid_diagnostic_message(kind),
        span: span,
        related: new_span(0, 0)
    }
}

micro mermaid_diagnostic_related(kind: MermaidDiagnostic, span: Span, related: Span) -> Diagnostic {
    return Diagnostic {
        code: mermaid_diagnostic_code(kind),
        severity: mermaid_diagnostic_severity(kind),
        message: mermaid_diagnostic_message(kind),
        span: span,
        related: related
    }
}
