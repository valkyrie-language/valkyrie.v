namespace document.mermaid;

using std.diagnostic::{Diagnostic, Severity, Span, Error, Warning, new_span};

# document.mermaid 产品装配诊断码表：变体决定稳定 code、严重度与展示文案。
# 文法/词法缺陷归 `std.data.text.mermaid`；本层只登记装配期材料缺陷。

enums MermaidDiagnostic {

    BuildEmptyDiagram
    BuildUnsupportedHeaderEmpty
    BuildUnsupportedHeaderSubset
    BuildMalformedCstRoot
    BuildMalformedStatement
    BuildMalformedParticipant
    BuildMalformedNote
    BuildMalformedMessage
}

micro mermaid_diagnostic_code(kind: MermaidDiagnostic) -> utf8 {
    match kind {
        case BuildEmptyDiagram: "mermaid.build.empty_diagram"
        case BuildUnsupportedHeaderEmpty: "mermaid.build.unsupported_header"
        case BuildUnsupportedHeaderSubset: "mermaid.build.unsupported_header"
        case BuildMalformedCstRoot: "mermaid.build.malformed_cst"
        case BuildMalformedStatement: "mermaid.build.malformed_statement"
        case BuildMalformedParticipant: "mermaid.build.malformed_participant"
        case BuildMalformedNote: "mermaid.build.malformed_note"
        case BuildMalformedMessage: "mermaid.build.malformed_message"
    }
}

micro mermaid_diagnostic_severity(kind: MermaidDiagnostic) -> Severity {
    match kind {
        case BuildEmptyDiagram: Error
        case BuildUnsupportedHeaderEmpty: Error
        case BuildUnsupportedHeaderSubset: Error
        case BuildMalformedCstRoot: Error
        case BuildMalformedStatement: Error
        case BuildMalformedParticipant: Error
        case BuildMalformedNote: Error
        case BuildMalformedMessage: Error
    }
}

micro mermaid_diagnostic_message(kind: MermaidDiagnostic) -> utf8 {
    match kind {
        case BuildEmptyDiagram: "no diagram header found"
        case BuildUnsupportedHeaderEmpty: "diagram header is empty"
        case BuildUnsupportedHeaderSubset: "diagram header outside the supported subset"
        case BuildMalformedCstRoot: "diagram root is not a container"
        case BuildMalformedStatement: "flowchart statement could not be interpreted"
        case BuildMalformedParticipant: "participant statement could not be interpreted"
        case BuildMalformedNote: "note statement could not be interpreted"
        case BuildMalformedMessage: "sequence message could not be interpreted"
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
