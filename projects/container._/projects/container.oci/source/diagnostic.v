namespace container.oci;

using std.diagnostic::{Diagnostic, Severity, Span, Error, new_span};

# container.oci 包诊断码表：变体决定稳定 code、严重度与展示文案。
enums OciDiagnostic {
    OciMissingRoot
    OciMissingLayoutFile
    OciUnsupportedLayoutVersion
    OciMissingIndex
    OciMissingBlobsDirectory
    OciBlobMissing
}

micro oci_diagnostic_code(kind: OciDiagnostic) -> utf8 {
    match kind {
        case OciMissingRoot: "oci.layout.missing_root"
        case OciMissingLayoutFile: "oci.layout.missing_layout_file"
        case OciUnsupportedLayoutVersion: "oci.layout.unsupported_layout_version"
        case OciMissingIndex: "oci.layout.missing_index"
        case OciMissingBlobsDirectory: "oci.layout.missing_blobs_directory"
        case OciBlobMissing: "oci.layout.blob_missing"
    }
}

micro oci_diagnostic_severity(kind: OciDiagnostic) -> Severity {
    match kind {
        case OciMissingRoot: Error
        case OciMissingLayoutFile: Error
        case OciUnsupportedLayoutVersion: Error
        case OciMissingIndex: Error
        case OciMissingBlobsDirectory: Error
        case OciBlobMissing: Error
    }
}

micro oci_diagnostic_message(kind: OciDiagnostic) -> utf8 {
    match kind {
        case OciMissingRoot: "image layout 根目录不存在"
        case OciMissingLayoutFile: "缺少 oci-layout 标记文件"
        case OciUnsupportedLayoutVersion: "oci-layout 版本不受支持"
        case OciMissingIndex: "缺少 index.json"
        case OciMissingBlobsDirectory: "缺少 blobs/ 目录"
        case OciBlobMissing: "描述符引用的 blob 不存在"
    }
}

micro oci_diagnostic(kind: OciDiagnostic, span: Span) -> Diagnostic {
    return Diagnostic {
        code: oci_diagnostic_code(kind),
        severity: oci_diagnostic_severity(kind),
        message: oci_diagnostic_message(kind),
        span: span,
        related: new_span(0, 0)
    }
}

micro oci_diagnostic_related(kind: OciDiagnostic, span: Span, related: Span) -> Diagnostic {
    return Diagnostic {
        code: oci_diagnostic_code(kind),
        severity: oci_diagnostic_severity(kind),
        message: oci_diagnostic_message(kind),
        span: span,
        related: related
    }
}
