namespace media;

using std.diagnostic::{Diagnostic, Severity, Span, Error, Warning, new_span};

# media 包唯一诊断码表：变体决定稳定 code、严重度与展示文案。
enums MediaDiagnostic {
    ImageBufferLengthMismatch
    ImageBufferLengthMismatchExpected
    ImageTooLargeBmpFile
    ImageTooLargePngSide
    ImageTooLargePngReconstructed
    ImageTooLargeSide
    ImageTooLargeBytes
    ImageEmptyDimension
    ImageOutOfBoundsCoordinate
    ImageOutOfBoundsOffset
    ImageBadChannel
    PngBadIhdrLength
    PngInvalidDimension
    PngUnsupportedBitDepth
    PngUnsupportedColorType
    PngBadCompressionMethod
    PngBadFilterMethod
    PngUnsupportedInterlace
    PngTruncatedSignature
    PngBadSignature
    PngTruncatedChunkHead
    PngTruncatedChunkData
    PngCrcMismatch
    PngUnknownCriticalChunk
    PngMissingIhdr
    PngMissingIdat
    PngMissingIend
    PngInflateUnavailable
    PngUnfilterLengthMismatch
    PngUnknownFilterType
    BmpTruncatedHeader
    BmpBadMagic
    BmpSizeFieldMismatch
    BmpUnsupportedHeaderSize
    BmpInvalidDimensionZero
    BmpInvalidDimensionNegative
    BmpUnsupportedLayout
    BmpBadPlanes
    BmpUnsupportedBitDepth
    BmpUnsupportedCompression
    BmpBadDataOffsetSmall
    BmpBadDataOffsetBeyond
    BmpTruncatedRaster
    PpmTruncatedHeaderExhausted
    PpmBadHeaderByte
    PpmTruncatedHeaderMissing
    PpmBadMagicShort
    PpmBadMagicNotP6
    PpmUnsupportedVariant
    PpmUnsupportedMaxval
    PpmTruncatedRaster
    PpmTrailingBytes
    PipelineEmptyTargetCrop
    PipelineEmptyTargetResize
    PipelineCropOutOfBounds
}

micro media_diagnostic_code(kind: MediaDiagnostic) -> utf8 {
    match kind {
        case ImageBufferLengthMismatch: "media.image.buffer_length_mismatch"
        case ImageBufferLengthMismatchExpected: "media.image.buffer_length_mismatch"
        case ImageTooLargeBmpFile: "media.image.too_large"
        case ImageTooLargePngSide: "media.image.too_large"
        case ImageTooLargePngReconstructed: "media.image.too_large"
        case ImageTooLargeSide: "media.image.too_large"
        case ImageTooLargeBytes: "media.image.too_large"
        case ImageEmptyDimension: "media.image.empty_dimension"
        case ImageOutOfBoundsCoordinate: "media.image.out_of_bounds"
        case ImageOutOfBoundsOffset: "media.image.out_of_bounds"
        case ImageBadChannel: "media.image.bad_channel"
        case PngBadIhdrLength: "media.png.bad_ihdr_length"
        case PngInvalidDimension: "media.png.invalid_dimension"
        case PngUnsupportedBitDepth: "media.png.unsupported_bit_depth"
        case PngUnsupportedColorType: "media.png.unsupported_color_type"
        case PngBadCompressionMethod: "media.png.bad_compression_method"
        case PngBadFilterMethod: "media.png.bad_filter_method"
        case PngUnsupportedInterlace: "media.png.unsupported_interlace"
        case PngTruncatedSignature: "media.png.truncated_signature"
        case PngBadSignature: "media.png.bad_signature"
        case PngTruncatedChunkHead: "media.png.truncated_chunk"
        case PngTruncatedChunkData: "media.png.truncated_chunk"
        case PngCrcMismatch: "media.png.crc_mismatch"
        case PngUnknownCriticalChunk: "media.png.unknown_critical_chunk"
        case PngMissingIhdr: "media.png.missing_ihdr"
        case PngMissingIdat: "media.png.missing_idat"
        case PngMissingIend: "media.png.missing_iend"
        case PngInflateUnavailable: "media.png.inflate_unavailable"
        case PngUnfilterLengthMismatch: "media.png.unfilter_length_mismatch"
        case PngUnknownFilterType: "media.png.unknown_filter_type"
        case BmpTruncatedHeader: "media.bmp.truncated_header"
        case BmpBadMagic: "media.bmp.bad_magic"
        case BmpSizeFieldMismatch: "media.bmp.size_field_mismatch"
        case BmpUnsupportedHeaderSize: "media.bmp.unsupported_header_size"
        case BmpInvalidDimensionZero: "media.bmp.invalid_dimension"
        case BmpInvalidDimensionNegative: "media.bmp.invalid_dimension"
        case BmpUnsupportedLayout: "media.bmp.unsupported_layout"
        case BmpBadPlanes: "media.bmp.bad_planes"
        case BmpUnsupportedBitDepth: "media.bmp.unsupported_bit_depth"
        case BmpUnsupportedCompression: "media.bmp.unsupported_compression"
        case BmpBadDataOffsetSmall: "media.bmp.bad_data_offset"
        case BmpBadDataOffsetBeyond: "media.bmp.bad_data_offset"
        case BmpTruncatedRaster: "media.bmp.truncated_raster"
        case PpmTruncatedHeaderExhausted: "media.ppm.truncated_header"
        case PpmBadHeaderByte: "media.ppm.bad_header_byte"
        case PpmTruncatedHeaderMissing: "media.ppm.truncated_header"
        case PpmBadMagicShort: "media.ppm.bad_magic"
        case PpmBadMagicNotP6: "media.ppm.bad_magic"
        case PpmUnsupportedVariant: "media.ppm.unsupported_variant"
        case PpmUnsupportedMaxval: "media.ppm.unsupported_maxval"
        case PpmTruncatedRaster: "media.ppm.truncated_raster"
        case PpmTrailingBytes: "media.ppm.trailing_bytes"
        case PipelineEmptyTargetCrop: "media.pipeline.empty_target"
        case PipelineEmptyTargetResize: "media.pipeline.empty_target"
        case PipelineCropOutOfBounds: "media.pipeline.crop_out_of_bounds"
    }
}

micro media_diagnostic_severity(kind: MediaDiagnostic) -> Severity {
    match kind {
        case ImageBufferLengthMismatch: Error
        case ImageBufferLengthMismatchExpected: Error
        case ImageTooLargeBmpFile: Error
        case ImageTooLargePngSide: Error
        case ImageTooLargePngReconstructed: Error
        case ImageTooLargeSide: Error
        case ImageTooLargeBytes: Error
        case ImageEmptyDimension: Error
        case ImageOutOfBoundsCoordinate: Error
        case ImageOutOfBoundsOffset: Error
        case ImageBadChannel: Error
        case PngBadIhdrLength: Error
        case PngInvalidDimension: Error
        case PngUnsupportedBitDepth: Error
        case PngUnsupportedColorType: Error
        case PngBadCompressionMethod: Error
        case PngBadFilterMethod: Error
        case PngUnsupportedInterlace: Error
        case PngTruncatedSignature: Error
        case PngBadSignature: Error
        case PngTruncatedChunkHead: Error
        case PngTruncatedChunkData: Error
        case PngCrcMismatch: Error
        case PngUnknownCriticalChunk: Error
        case PngMissingIhdr: Error
        case PngMissingIdat: Error
        case PngMissingIend: Error
        case PngInflateUnavailable: Error
        case PngUnfilterLengthMismatch: Error
        case PngUnknownFilterType: Error
        case BmpTruncatedHeader: Error
        case BmpBadMagic: Error
        case BmpSizeFieldMismatch: Warning
        case BmpUnsupportedHeaderSize: Error
        case BmpInvalidDimensionZero: Error
        case BmpInvalidDimensionNegative: Error
        case BmpUnsupportedLayout: Error
        case BmpBadPlanes: Error
        case BmpUnsupportedBitDepth: Error
        case BmpUnsupportedCompression: Error
        case BmpBadDataOffsetSmall: Error
        case BmpBadDataOffsetBeyond: Error
        case BmpTruncatedRaster: Error
        case PpmTruncatedHeaderExhausted: Error
        case PpmBadHeaderByte: Error
        case PpmTruncatedHeaderMissing: Error
        case PpmBadMagicShort: Error
        case PpmBadMagicNotP6: Error
        case PpmUnsupportedVariant: Error
        case PpmUnsupportedMaxval: Error
        case PpmTruncatedRaster: Error
        case PpmTrailingBytes: Warning
        case PipelineEmptyTargetCrop: Error
        case PipelineEmptyTargetResize: Error
        case PipelineCropOutOfBounds: Error
    }
}

micro media_diagnostic_message(kind: MediaDiagnostic) -> utf8 {
    match kind {
        case ImageBufferLengthMismatch: "源栅格几何与像素缓冲长度不符"
        case ImageBufferLengthMismatchExpected: "像素缓冲长度与 宽×高×通道 不符"
        case ImageTooLargeBmpFile: "BMP 文件字节总量超过 2^32-1 上限"
        case ImageTooLargePngSide: "IHDR 单侧尺寸超过 2^24 上限"
        case ImageTooLargePngReconstructed: "重建像素字节总量超过 2^32-1 上限"
        case ImageTooLargeSide: "单侧尺寸超过 2^24 上限"
        case ImageTooLargeBytes: "像素字节总量超过 2^32-1 上限"
        case ImageEmptyDimension: "宽度或高度为 0"
        case ImageOutOfBoundsCoordinate: "像素坐标越界"
        case ImageOutOfBoundsOffset: "像素偏移越出缓冲（几何与长度不一致）"
        case ImageBadChannel: "通道下标越出像素格式通道数"
        case PngBadIhdrLength: "IHDR 数据不是 13 字节"
        case PngInvalidDimension: "IHDR 宽度或高度为 0"
        case PngUnsupportedBitDepth: "位深不是 8"
        case PngUnsupportedColorType: "颜色类型非 0/2/6（调色板与 gray+alpha 未落地）"
        case PngBadCompressionMethod: "压缩方法字节非 0"
        case PngBadFilterMethod: "滤波方法字节非 0"
        case PngUnsupportedInterlace: "Adam7 隔行暂不提供"
        case PngTruncatedSignature: "输入不足 8 字节签名"
        case PngBadSignature: "签名不符"
        case PngTruncatedChunkHead: "尾部不足 chunk 头（4+4）"
        case PngTruncatedChunkData: "chunk 数据或 CRC 截断"
        case PngCrcMismatch: "chunk CRC-32 校验不符"
        case PngUnknownCriticalChunk: "未知关键 chunk"
        case PngMissingIhdr: "首个 chunk 非 IHDR 或 IHDR 非法"
        case PngMissingIdat: "无 IDAT"
        case PngMissingIend: "流结束于 IEND 之前"
        case PngInflateUnavailable: "IDAT 解压依赖 std.data.binary.codec 的 deflate（当前未落地，见 readme）"
        case PngUnfilterLengthMismatch: "滤波流长度不等于 高×(1+行字节)"
        case PngUnknownFilterType: "扫描线滤波类型大于 4"
        case BmpTruncatedHeader: "输入不足 54 字节头"
        case BmpBadMagic: "魔数非 BM"
        case BmpSizeFieldMismatch: "文件长度与头声明不符"
        case BmpUnsupportedHeaderSize: "信息头尺寸不是 40（仅支持 BITMAPINFOHEADER）"
        case BmpInvalidDimensionZero: "宽度或高度为 0"
        case BmpInvalidDimensionNegative: "宽度为负值（非法）"
        case BmpUnsupportedLayout: "高度为负（top-down 行序）暂不提供"
        case BmpBadPlanes: "planes 字段不是 1"
        case BmpUnsupportedBitDepth: "位深不是 24"
        case BmpUnsupportedCompression: "压缩方式不是 0（BI_RGB）"
        case BmpBadDataOffsetSmall: "像素数据偏移小于头长"
        case BmpBadDataOffsetBeyond: "像素数据偏移越出输入"
        case BmpTruncatedRaster: "行数据（含 4 字节对齐填充）不足"
        case PpmTruncatedHeaderExhausted: "头段 token 未读完输入即耗尽"
        case PpmBadHeaderByte: "头段出现非数字非空白字节"
        case PpmTruncatedHeaderMissing: "头段 token 缺失（全空白或全注释）"
        case PpmBadMagicShort: "输入不足 2 字节，无 PPM 魔数"
        case PpmBadMagicNotP6: "魔数非 P6/P3"
        case PpmUnsupportedVariant: "P3（ASCII 栅格）暂不提供"
        case PpmUnsupportedMaxval: "maxval 不等于 255"
        case PpmTruncatedRaster: "栅格字节数不足 宽×高×3"
        case PpmTrailingBytes: "栅格后有多余字节"
        case PipelineEmptyTargetCrop: "裁剪目标尺寸为 0"
        case PipelineEmptyTargetResize: "缩放目标尺寸为 0"
        case PipelineCropOutOfBounds: "裁剪区域越出源图"
    }
}

micro media_diagnostic(kind: MediaDiagnostic, span: Span) -> Diagnostic {
    return Diagnostic {
        code: media_diagnostic_code(kind),
        severity: media_diagnostic_severity(kind),
        message: media_diagnostic_message(kind),
        span: span,
        related: new_span(0, 0)
    }
}

micro media_diagnostic_related(kind: MediaDiagnostic, span: Span, related: Span) -> Diagnostic {
    return Diagnostic {
        code: media_diagnostic_code(kind),
        severity: media_diagnostic_severity(kind),
        message: media_diagnostic_message(kind),
        span: span,
        related: related
    }
}
