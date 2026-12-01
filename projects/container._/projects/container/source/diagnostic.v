namespace container;

using std.diagnostic::{Diagnostic, Severity, Span, Error, new_span};

# container 包容许式诊断码表：变体决定稳定 code、严重度与展示文案。
# 硬失败仍走 `ContainerFailure`（failure.v），本表只服务 `DataOutcome` 诊断。
enums ContainerDiagnostic {
    DigestEmpty
    DigestMissingSeparator
    DigestEmptyAlgorithm
    DigestBadAlgorithmCharacter
    DigestEmptyEncoded
    DigestBadEncodedCharacterParse
    DigestUnsupportedAlgorithm
    DigestBadEncodedLength
    DigestBadEncodedCase
    DigestBadEncodedCharacterValidate
}

micro container_diagnostic_code(kind: ContainerDiagnostic) -> utf8 {
    match kind {
        case DigestEmpty: "container.digest.empty"
        case DigestMissingSeparator: "container.digest.missing_separator"
        case DigestEmptyAlgorithm: "container.digest.empty_algorithm"
        case DigestBadAlgorithmCharacter: "container.digest.bad_algorithm_character"
        case DigestEmptyEncoded: "container.digest.empty_encoded"
        case DigestBadEncodedCharacterParse: "container.digest.bad_encoded_character"
        case DigestUnsupportedAlgorithm: "container.digest.unsupported_algorithm"
        case DigestBadEncodedLength: "container.digest.bad_encoded_length"
        case DigestBadEncodedCase: "container.digest.bad_encoded_case"
        case DigestBadEncodedCharacterValidate: "container.digest.bad_encoded_character"
    }
}

micro container_diagnostic_severity(kind: ContainerDiagnostic) -> Severity {
    match kind {
        case DigestEmpty: Error
        case DigestMissingSeparator: Error
        case DigestEmptyAlgorithm: Error
        case DigestBadAlgorithmCharacter: Error
        case DigestEmptyEncoded: Error
        case DigestBadEncodedCharacterParse: Error
        case DigestUnsupportedAlgorithm: Error
        case DigestBadEncodedLength: Error
        case DigestBadEncodedCase: Error
        case DigestBadEncodedCharacterValidate: Error
    }
}

micro container_diagnostic_message(kind: ContainerDiagnostic) -> utf8 {
    match kind {
        case DigestEmpty: "digest 不能为空"
        case DigestMissingSeparator: "digest 缺少 `:` 分隔符"
        case DigestEmptyAlgorithm: "digest 算法段为空"
        case DigestBadAlgorithmCharacter: "digest 算法段含非法字符"
        case DigestEmptyEncoded: "digest 编码段为空"
        case DigestBadEncodedCharacterParse: "digest 编码段含非法字符"
        case DigestUnsupportedAlgorithm: "未注册的摘要算法"
        case DigestBadEncodedLength: "摘要编码段长度不符"
        case DigestBadEncodedCase: "digest 编码段必须为小写"
        case DigestBadEncodedCharacterValidate: "digest 编码段含非法字符"
    }
}

micro container_diagnostic(kind: ContainerDiagnostic, span: Span) -> Diagnostic {
    return Diagnostic {
        code: container_diagnostic_code(kind),
        severity: container_diagnostic_severity(kind),
        message: container_diagnostic_message(kind),
        span: span,
        related: new_span(0, 0)
    }
}

micro container_diagnostic_related(kind: ContainerDiagnostic, span: Span, related: Span) -> Diagnostic {
    return Diagnostic {
        code: container_diagnostic_code(kind),
        severity: container_diagnostic_severity(kind),
        message: container_diagnostic_message(kind),
        span: span,
        related: related
    }
}
