namespace std.data.text.mermaid;

using std.diagnostic::{Diagnostic, Severity, Span, Error, Warning, new_span};

# mermaid 包唯一诊断码表：变体决定稳定 code、严重度与展示文案。
# 同一 code 的不同文案拆为独立变体。
enums MermaidDiagnostic {
    LexBinarySource
    LexMalformedArrowMissingHead
    LexMalformedArrowMissingBody
    LexLoneAngleBracket
    LexMalformedArrowDashRunWithoutHead
    LexMalformedArrowSequenceWithoutSecondHead
    LexLoneDashOutsideArrow
    LexLoneArrowHead
    BuildBinarySource
    BuildEmptyDiagram
    BuildUnsupportedHeaderEmpty
    BuildUnsupportedHeaderSubset
    BuildMalformedCstRoot
    BuildMalformedStatement
    BuildMalformedParticipant
    BuildMalformedNote
    BuildMalformedMessage
    ParseUnexpectedStatement
}

micro mermaid_diagnostic_code(kind: MermaidDiagnostic) -> utf8 {
    match kind {
        case LexBinarySource: "mermaid.lex.binary_source"
        case LexMalformedArrowMissingHead: "mermaid.lex.malformed_arrow"
        case LexMalformedArrowMissingBody: "mermaid.lex.malformed_arrow"
        case LexLoneAngleBracket: "mermaid.lex.malformed_arrow"
        case LexMalformedArrowDashRunWithoutHead: "mermaid.lex.malformed_arrow"
        case LexMalformedArrowSequenceWithoutSecondHead: "mermaid.lex.malformed_arrow"
        case LexLoneDashOutsideArrow: "mermaid.lex.malformed_arrow"
        case LexLoneArrowHead: "mermaid.lex.malformed_arrow"
        case BuildBinarySource: "mermaid.build.binary_source"
        case BuildEmptyDiagram: "mermaid.build.empty_diagram"
        case BuildUnsupportedHeaderEmpty: "mermaid.build.unsupported_header"
        case BuildUnsupportedHeaderSubset: "mermaid.build.unsupported_header"
        case BuildMalformedCstRoot: "mermaid.build.malformed_cst"
        case BuildMalformedStatement: "mermaid.build.malformed_statement"
        case BuildMalformedParticipant: "mermaid.build.malformed_participant"
        case BuildMalformedNote: "mermaid.build.malformed_note"
        case BuildMalformedMessage: "mermaid.build.malformed_message"
        case ParseUnexpectedStatement: "mermaid.parse.unexpected_statement"
    }
}

micro mermaid_diagnostic_severity(kind: MermaidDiagnostic) -> Severity {
    match kind {
        case LexBinarySource: Error
        case LexMalformedArrowMissingHead: Warning
        case LexMalformedArrowMissingBody: Warning
        case LexLoneAngleBracket: Warning
        case LexMalformedArrowDashRunWithoutHead: Warning
        case LexMalformedArrowSequenceWithoutSecondHead: Warning
        case LexLoneDashOutsideArrow: Warning
        case LexLoneArrowHead: Warning
        case BuildBinarySource: Error
        case BuildEmptyDiagram: Error
        case BuildUnsupportedHeaderEmpty: Error
        case BuildUnsupportedHeaderSubset: Error
        case BuildMalformedCstRoot: Error
        case BuildMalformedStatement: Error
        case BuildMalformedParticipant: Error
        case BuildMalformedNote: Error
        case BuildMalformedMessage: Error
        case ParseUnexpectedStatement: Error
    }
}

micro mermaid_diagnostic_message(kind: MermaidDiagnostic) -> utf8 {
    match kind {
        case LexBinarySource: "binary source is not mermaid input"
        case LexMalformedArrowMissingHead: "bidirectional arrow misses its head"
        case LexMalformedArrowMissingBody: "bidirectional arrow misses its body"
        case LexLoneAngleBracket: "lone angle bracket"
        case LexMalformedArrowDashRunWithoutHead: "dash run without its arrow head"
        case LexMalformedArrowSequenceWithoutSecondHead: "sequence arrow misses its second head"
        case LexLoneDashOutsideArrow: "lone dash outside an arrow"
        case LexLoneArrowHead: "lone arrow head"
        case BuildBinarySource: "binary source is not mermaid input"
        case BuildEmptyDiagram: "no diagram header found"
        case BuildUnsupportedHeaderEmpty: "diagram header is empty"
        case BuildUnsupportedHeaderSubset: "diagram header outside the supported subset"
        case BuildMalformedCstRoot: "diagram root is not a container"
        case BuildMalformedStatement: "flowchart statement could not be interpreted"
        case BuildMalformedParticipant: "participant statement could not be interpreted"
        case BuildMalformedNote: "note statement could not be interpreted"
        case BuildMalformedMessage: "sequence message could not be interpreted"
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
