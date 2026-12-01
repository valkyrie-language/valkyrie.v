namespace std.data.binary.codec;

using std.diagnostic::{Diagnostic, Severity, Span, Error, new_span};

# std.data.binary.codec 诊断码表：变体决定稳定 code、严重度与展示文案。
# 同一 code 的不同文案拆为独立变体。
enums CodecDiagnostic {
    ViewBaseBeyondBuffer
    ViewLengthBeyondBuffer
    InputExhausted
    AlignmentZeroWidth
    ReadBitWidthExceeded
    WriteBitWidthExceeded
}

micro codec_diagnostic_code(kind: CodecDiagnostic) -> utf8 {
    match kind {
        case ViewBaseBeyondBuffer: "std.data.codec.invalid_view"
        case ViewLengthBeyondBuffer: "std.data.codec.invalid_view"
        case InputExhausted: "std.data.codec.input_exhausted"
        case AlignmentZeroWidth: "std.data.codec.invalid_alignment"
        case ReadBitWidthExceeded: "std.data.codec.invalid_bit_width"
        case WriteBitWidthExceeded: "std.data.codec.invalid_bit_width"
    }
}

micro codec_diagnostic_severity(kind: CodecDiagnostic) -> Severity {
    match kind {
        case ViewBaseBeyondBuffer: Error
        case ViewLengthBeyondBuffer: Error
        case InputExhausted: Error
        case AlignmentZeroWidth: Error
        case ReadBitWidthExceeded: Error
        case WriteBitWidthExceeded: Error
    }
}

micro codec_diagnostic_message(kind: CodecDiagnostic) -> utf8 {
    match kind {
        case ViewBaseBeyondBuffer: "视图基址越出底层数组"
        case ViewLengthBeyondBuffer: "视图长度越出底层数组"
        case InputExhausted: "读取越界：输入耗尽，游标未推进"
        case AlignmentZeroWidth: "对齐宽度不能为 0"
        case ReadBitWidthExceeded: "单次读取位宽超过 64"
        case WriteBitWidthExceeded: "单次写入位宽超过 64"
    }
}

micro codec_diagnostic(kind: CodecDiagnostic, span: Span) -> Diagnostic {
    return Diagnostic {
        code: codec_diagnostic_code(kind),
        severity: codec_diagnostic_severity(kind),
        message: codec_diagnostic_message(kind),
        span: span,
        related: new_span(0, 0)
    }
}

micro codec_diagnostic_related(kind: CodecDiagnostic, span: Span, related: Span) -> Diagnostic {
    return Diagnostic {
        code: codec_diagnostic_code(kind),
        severity: codec_diagnostic_severity(kind),
        message: codec_diagnostic_message(kind),
        span: span,
        related: related
    }
}
