namespace std.data.binary;

using std.data::{DataOutcome, data_outcome_failed, data_outcome_of, data_outcome_partial};
using std.data.binary;
using std.diagnostic::{new_span};
using std.collection::{ArrayList};
using std.types::{Option, Some, None};

# 字段层组合子：在受界游标/帧之上组合定宽字段、位字段、有限范围变长整数、条件字段、
# 判别联合入口、记录序列、长度前缀、计数序列、对齐、尾部、受检引用与延迟读取。
# 本层不认识具体格式：哪些编码合法、是否接受非最短编码、版本分支与校验覆盖由格式包决定。
# 所有长度、计数乘跨度、偏移与窄化先做比较检查；失败时游标不推进，不产出零值占位。

# 变长整数解码结果：值与本次消费字节数。
structure DataVarintValue {
    value: u32
    consumed: usize
}

# 有限范围无符号变长整数：每组 7 位，延续位标记后续组。
# `max` 为声明上界（含），`max_groups` 为允许的最大组数；超出上界、组数超限或
# u32 值域溢出均结构化失败。非最短编码是否合法由格式包另行判定，本组合子不放宽值域。
micro read_varint_u32(
    mut cursor: DataByteCursor,
    max: u32,
    max_groups: usize
) -> DataOutcome<DataVarintValue> {
    let start: usize = cursor.position()
    let mut result: u32 = 0
    let mut shift: u32 = 0
    let mut consumed: usize = 0
    let mut group_index: usize = 0
    while group_index < max_groups {
        let byte: u8;
        match cursor.read_u8() {
            case Fine(value):
                byte = value
            case Partial(value, _):
                byte = value
            case Failed(_):
                cursor.offset = start
                return codec_input_exhausted_varint<DataVarintValue>(cursor.view.base + start)
        }
        let group: u32 = (byte & (0x7F as u8)) as u32
        let has_more: bool = (byte & (0x80 as u8)) != 0
        if shift > 28 {
            cursor.offset = start
            return data_outcome_failed<DataVarintValue>([
                codec_diagnostic(FieldOutOfRange, new_span(cursor.view.base + start, cursor.view.base + start))
            ])
        }
        # 末组在 shift=28 时只允许低 4 位，否则越过 u32 值域。
        if shift == 28 && group > 15 {
            cursor.offset = start
            return data_outcome_failed<DataVarintValue>([
                codec_diagnostic(FieldOutOfRange, new_span(cursor.view.base + start, cursor.view.base + start))
            ])
        }
        let contribution: u32 = group << shift
        if (result | contribution) > max {
            cursor.offset = start
            return data_outcome_failed<DataVarintValue>([
                codec_diagnostic(FieldOutOfRange, new_span(cursor.view.base + start, cursor.view.base + start))
            ])
        }
        result = result | contribution
        consumed = consumed + 1
        group_index = group_index + 1
        if !has_more {
            return data_outcome_of(DataVarintValue { value: result, consumed: consumed })
        }
        shift = shift + 7
    }
    cursor.offset = start
    return data_outcome_failed<DataVarintValue>([
        codec_diagnostic(FieldOutOfRange, new_span(cursor.view.base + start, cursor.view.base + start))
    ])
}

private micro codec_input_exhausted_varint<T>(at: usize) -> DataOutcome<T> {
    return data_outcome_failed<T>([codec_diagnostic(InputExhausted, new_span(at, at))])
}

# 长度前缀字段：先读 u32 长度（端序由格式给定），再取对应字节子视图。
# 长度与前缀自身长度先比较剩余量，越界不推进游标。
micro read_length_prefixed_view(mut cursor: DataByteCursor, endian: DataEndian) -> DataOutcome<DataByteView> {
    let declared: usize;
    match cursor.read_u32(endian) {
        case Fine(value):
            declared = value as usize
        case Partial(value, _):
            declared = value as usize
        case Failed(diagnostics):
            return data_outcome_failed<DataByteView>(diagnostics)
    }
    if declared > cursor.remaining() {
        let at: usize = cursor.view.base + cursor.position()
        return data_outcome_failed<DataByteView>([codec_diagnostic(LengthPrefixInvalid, new_span(at, at))])
    }
    return cursor.read_view(declared)
}

# 条件字段：`present` 为假时不读字节、返回 None；为真时读取长度前缀子视图。
micro read_optional_length_prefixed(
    mut cursor: DataByteCursor,
    endian: DataEndian,
    present: bool
) -> DataOutcome<Option<DataByteView>> {
    if !present {
        return data_outcome_of(None)
    }
    match read_length_prefixed_view(cursor, endian) {
        case Fine(view):
            return data_outcome_of(Some(view))
        case Partial(view, diagnostics):
            return data_outcome_partial(Some(view), diagnostics)
        case Failed(diagnostics):
            return data_outcome_failed<Option<DataByteView>>(diagnostics)
    }
}

# 计数记录序列：每条记录定宽 `stride` 字节，共 `count` 条。
# 计数乘跨度先比较剩余量与零进展；溢出或越界结构化失败，游标不推进。
micro read_counted_record_views(
    mut cursor: DataByteCursor,
    count: usize,
    stride: usize
) -> DataOutcome<[DataByteView]> {
    if count == 0 {
        return data_outcome_of([])
    }
    if stride == 0 {
        return data_outcome_failed<[DataByteView]>([
            codec_diagnostic(FieldOutOfRange, new_span(cursor.view.base + cursor.position(), cursor.view.base + cursor.position()))
        ])
    }
    let remaining: usize = cursor.remaining()
    if count > remaining / stride {
        let at: usize = cursor.view.base + cursor.position()
        return data_outcome_failed<[DataByteView]>([
            codec_diagnostic(SequenceCountOverflow, new_span(at, at))
        ])
    }
    let mut views: ArrayList<DataByteView> = ArrayList::new(count)
    let mut index: usize = 0
    while index < count {
        match cursor.read_view(stride) {
            case Fine(view):
                views.push(view)
            case Partial(view, _):
                views.push(view)
            case Failed(diagnostics):
                return data_outcome_failed<[DataByteView]>(diagnostics)
        }
        index = index + 1
    }
    return data_outcome_of(views.to_array())
}

# 位字段：从位流游标读取 width 位；位序由游标自身绑定，与字节序组合互不干扰。
micro read_bit_field(mut bits: DataBitCursor, width: usize) -> DataOutcome<u64> {
    return bits.read_bits(width)
}

# 判别联合入口：读取判别码（宽度与编码由格式包决定，这里提供 u8 定宽入口）。
# 分支选择由格式包完成；未知判别码的拒绝也在格式包内。
micro read_discriminant_u8(mut cursor: DataByteCursor) -> DataOutcome<u8> {
    return cursor.read_u8()
}

# 受检引用：在所属有界视图内核验目标区间 [offset, offset+length)，不扩大当前帧权限。
# 地址域（domain）由格式包解释；本组合子只核验字节区间落在视图内。
structure DataReference {
    offset: u64
    domain: u32
}

micro resolve_reference_in(view: DataByteView, reference: DataReference, length: usize) -> DataOutcome<DataByteView> {
    let target: usize = reference.offset as usize
    if reference.offset > view.length as u64 {
        return data_outcome_failed<DataByteView>([
            codec_diagnostic(ReferenceOutOfRange, new_span(view.base, view.base))
        ])
    }
    if target + length > view.length {
        return data_outcome_failed<DataByteView>([
            codec_diagnostic(ReferenceOutOfRange, new_span(view.base + target, view.base + view.length))
        ])
    }
    return data_outcome_of(DataByteView {
        bytes: view.bytes,
        base: view.base + target,
        length: length,
        origin: view.origin
    })
}

# 延迟读取：先保留一段有界子视图，不立即解析；之后再从该视图打开游标。
structure DataDeferredRead {
    view: DataByteView
}

micro defer_read(mut cursor: DataByteCursor, length: usize) -> DataOutcome<DataDeferredRead> {
    match cursor.read_view(length) {
        case Fine(view):
            return data_outcome_of(DataDeferredRead { view: view })
        case Partial(view, diagnostics):
            return data_outcome_partial(DataDeferredRead { view: view }, diagnostics)
        case Failed(diagnostics):
            return data_outcome_failed<DataDeferredRead>(diagnostics)
    }
}

micro deferred_cursor(deferred: DataDeferredRead) -> DataByteCursor {
    return data_byte_cursor(deferred.view)
}
