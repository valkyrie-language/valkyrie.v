namespace std.data.text;

using std.diagnostic.{Diagnostic, Severity, Span, Error, new_span};

# std.data 包唯一诊断码表：变体决定稳定 code、严重度与展示文案。
enums DataDiagnostic {
    CstMalformedSpanToken
    CstMalformedSpanNode
    CstSpanEscape
    ViewRootLengthMismatch
    ViewStructureInvalid
    MissingNotZeroWidth
    PoisonChildrenNotRetained
    ViewSourceIdentityMismatch
}

micro std_data_diagnostic_code(kind: DataDiagnostic) -> utf8 {
    match kind {
        case CstMalformedSpanToken: "std.data.cst.malformed_span"
        case CstMalformedSpanNode: "std.data.cst.malformed_span"
        case CstSpanEscape: "std.data.cst.span_escape"
        case ViewRootLengthMismatch: "std.data.text.view.root_length_mismatch"
        case ViewStructureInvalid: "std.data.text.view.structure_invalid"
        case MissingNotZeroWidth: "std.data.text.view.missing_not_zero_width"
        case PoisonChildrenNotRetained: "std.data.text.view.poison_children_not_retained"
        case ViewSourceIdentityMismatch: "std.data.text.view.source_identity_mismatch"
    }
}

micro std_data_diagnostic_severity(kind: DataDiagnostic) -> Severity {
    match kind {
        case CstMalformedSpanToken: Error
        case CstMalformedSpanNode: Error
        case CstSpanEscape: Error
        case ViewRootLengthMismatch: Error
        case ViewStructureInvalid: Error
        case MissingNotZeroWidth: Error
        case PoisonChildrenNotRetained: Error
        case ViewSourceIdentityMismatch: Error
    }
}

micro std_data_diagnostic_message(kind: DataDiagnostic) -> utf8 {
    match kind {
        case CstMalformedSpanToken: "span 形态非法：end 早于 start"
        case CstMalformedSpanNode: "span 形态非法：end 早于 start"
        case CstSpanEscape: "子节点 span 越出父节点 span"
        case ViewRootLengthMismatch: "树根文本宽度与绑定快照长度不符"
        case ViewStructureInvalid: "树结构自洽校验未通过（缝隙、重叠或宽度不符）"
        case MissingNotZeroWidth: "Missing 占位必须零宽"
        case PoisonChildrenNotRetained: "Poison 外壳必须保留被捕获的子节点"
        case ViewSourceIdentityMismatch: "视图绑定的来源修订身份不一致"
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
