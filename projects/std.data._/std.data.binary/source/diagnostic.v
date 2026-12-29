namespace std.data.binary;

using std.diagnostic::{Diagnostic, Severity, Span, Error, new_span};

# std.data.binary 诊断码表：变体决定稳定 code、严重度与展示文案。
# 同一 code 的不同文案拆为独立变体。
# 位置单位：本包所有 span / related 一律为二进制流字节偏移（相对视图基址）。
enums CodecDiagnostic {
    ViewBaseBeyondBuffer
    ViewLengthBeyondBuffer
    InputExhausted
    FRAME_LENGTH_EXCEEDS_PARENT
    FRAME_TRAILING_BYTES
    FrameTruncated
    FrameForeignParent
    FrameStaleCheckpoint
    FrameDuplicateClose
    AlignmentZeroWidth
    ReadBitWidthExceeded
    WriteBitWidthExceeded
    WriteLimitExceeded
    WriteShort
    WritePatchOutOfRange
    WritePatchWidthInvalid
    WritePatchDuplicate
    WritePatchMissing
    WritePatchGenerationMismatch
    WritePatchFragmentMismatch
    WritePatchOverlap
    WritePatchSlotInvalid
    WritePatchEndianMismatch
    FieldOutOfRange
    ReferenceOutOfRange
    SequenceCountOverflow
    LengthPrefixInvalid
}

micro codec_diagnostic_code(kind: CodecDiagnostic) -> utf8 {
    match kind {
        case ViewBaseBeyondBuffer: "std.data.codec.invalid_view"
        case ViewLengthBeyondBuffer: "std.data.codec.invalid_view"
        case InputExhausted: "std.data.codec.input_exhausted"
        case FRAME_LENGTH_EXCEEDS_PARENT: "std.data.codec.frame_length_exceeds_parent"
        case FRAME_TRAILING_BYTES: "std.data.codec.frame_trailing_bytes"
        case FrameTruncated: "std.data.codec.frame_truncated"
        case FrameForeignParent: "std.data.codec.frame_foreign_parent"
        case FrameStaleCheckpoint: "std.data.codec.frame_stale_checkpoint"
        case FrameDuplicateClose: "std.data.codec.frame_duplicate_close"
        case AlignmentZeroWidth: "std.data.codec.invalid_alignment"
        case ReadBitWidthExceeded: "std.data.codec.invalid_bit_width"
        case WriteBitWidthExceeded: "std.data.codec.invalid_bit_width"
        case WriteLimitExceeded: "std.data.codec.write_limit_exceeded"
        case WriteShort: "std.data.codec.write_short"
        case WritePatchOutOfRange: "std.data.codec.invalid_patch"
        case WritePatchWidthInvalid: "std.data.codec.invalid_patch"
        case WritePatchDuplicate: "std.data.codec.invalid_patch"
        case WritePatchMissing: "std.data.codec.invalid_patch"
        case WritePatchGenerationMismatch: "std.data.codec.invalid_patch"
        case WritePatchFragmentMismatch: "std.data.codec.invalid_patch"
        case WritePatchOverlap: "std.data.codec.invalid_patch"
        case WritePatchSlotInvalid: "std.data.codec.invalid_patch"
        case WritePatchEndianMismatch: "std.data.codec.invalid_patch"
        case FieldOutOfRange: "std.data.codec.field_out_of_range"
        case ReferenceOutOfRange: "std.data.codec.reference_out_of_range"
        case SequenceCountOverflow: "std.data.codec.sequence_count_overflow"
        case LengthPrefixInvalid: "std.data.codec.length_prefix_invalid"
    }
}

micro codec_diagnostic_severity(kind: CodecDiagnostic) -> Severity {
    match kind {
        case ViewBaseBeyondBuffer: Error
        case ViewLengthBeyondBuffer: Error
        case InputExhausted: Error
        case FRAME_LENGTH_EXCEEDS_PARENT: Error
        case FRAME_TRAILING_BYTES: Error
        case FrameTruncated: Error
        case FrameForeignParent: Error
        case FrameStaleCheckpoint: Error
        case FrameDuplicateClose: Error
        case AlignmentZeroWidth: Error
        case ReadBitWidthExceeded: Error
        case WriteBitWidthExceeded: Error
        case WriteLimitExceeded: Error
        case WriteShort: Error
        case WritePatchOutOfRange: Error
        case WritePatchWidthInvalid: Error
        case WritePatchDuplicate: Error
        case WritePatchMissing: Error
        case WritePatchGenerationMismatch: Error
        case WritePatchFragmentMismatch: Error
        case WritePatchOverlap: Error
        case WritePatchSlotInvalid: Error
        case WritePatchEndianMismatch: Error
        case FieldOutOfRange: Error
        case ReferenceOutOfRange: Error
        case SequenceCountOverflow: Error
        case LengthPrefixInvalid: Error
    }
}

micro codec_diagnostic_message(kind: CodecDiagnostic) -> utf8 {
    match kind {
        case ViewBaseBeyondBuffer: "视图基址越出底层数组"
        case ViewLengthBeyondBuffer: "视图长度越出底层数组"
        case InputExhausted: "读取越界：输入耗尽，游标未推进"
        case FRAME_LENGTH_EXCEEDS_PARENT: "Frame length exceeds the parent boundary"
        case FRAME_TRAILING_BYTES: "Frame has unconsumed trailing bytes"
        case FrameTruncated: "输入已终结，帧载荷不完整（确定截断）"
        case FrameForeignParent: "关闭帧时提供的父帧与打开时记录的父帧不一致"
        case FrameStaleCheckpoint: "父帧检查点已过期，拒绝提交"
        case FrameDuplicateClose: "帧已关闭，不能重复提交"
        case AlignmentZeroWidth: "对齐宽度不能为 0"
        case ReadBitWidthExceeded: "单次读取位宽超过 64"
        case WriteBitWidthExceeded: "单次写入位宽超过 64"
        case WriteLimitExceeded: "写出超出容量上限"
        case WriteShort: "短写：部分字节未被输出端接收"
        case WritePatchOutOfRange: "回填偏移不在已写出的字节范围内"
        case WritePatchWidthInvalid: "回填宽度与预留槽不一致"
        case WritePatchDuplicate: "回填槽已被填写"
        case WritePatchMissing: "存在未填写的预留回填槽"
        case WritePatchGenerationMismatch: "回填凭证绑定的构建代数与当前代数不符"
        case WritePatchFragmentMismatch: "回填凭证绑定的片段身份与槽位不符"
        case WritePatchOverlap: "回填槽与其它预留槽重叠"
        case WritePatchSlotInvalid: "回填槽身份无效"
        case WritePatchEndianMismatch: "回填端序与预留槽编码不一致"
        case FieldOutOfRange: "字段值超出声明的取值范围"
        case ReferenceOutOfRange: "受检引用目标越出所属帧的有界范围"
        case SequenceCountOverflow: "序列计数乘跨度发生整数溢出"
        case LengthPrefixInvalid: "长度前缀加上其自身长度越界"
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
