namespace std.data.binary.test;

using std.data.binary;
using std.collection.{ArrayList};
using std.types.{Result, Fine, Fail, Option, Some, None};

[test]
micro test_data_labels_keep_identity_and_checked_offset() -> unit {
    let mut labels: ArrayList<DataLabel> = ArrayList::new(0)
    let first: LabelId = data_label_id(1)
    let second: LabelId = data_label_id(2)
    match data_define_label(labels, first, 4) {
        case Fine(_): ()
        case Fail(_): panic("标签登记必须成功")
    }
    match data_define_label(labels, second, 12) {
        case Fine(_): ()
        case Fail(_): panic("标签登记必须成功")
    }
    let snapshot: [DataLabel] = labels.to_array()
    match data_label_offset(snapshot, second) {
        case Some(offset):
            if offset != 12 {
                panic("label offset must keep assigned value")
            }
        case None:
            panic("defined label must have offset")
    }
    match data_label_offset(snapshot, data_label_id(3)) {
        case None:
            ()
        case Some(offset):
            panic("missing label must not invent offset")
    }
    if data_label_exists(snapshot, data_label_id(3)) {
        panic("missing label must not exist")
    }
    if !data_labels_unique(snapshot) {
        panic("distinct label identities must be unique")
    }
}

[test]
micro test_byte_buffer_backfill_checks_bounds() -> unit {
    let mut buffer: DataByteBuffer = data_byte_buffer()
    buffer.push_u8(0x90 as u8)
    buffer.push_u32_le(0 as u32)
    buffer.push_u8(0xC3 as u8)
    if buffer.position() != 6 {
        panic("byte buffer position must track writes")
    }
    match buffer.overwrite_u32_le(1, 0x11223344 as u32) {
        case Fine(_): ()
        case Fail(_): panic("in-bounds backfill must succeed")
    }
    let bytes: [u8] = buffer.finish()
    if bytes⁅1⁆ != 0x44 as u8 || bytes⁅4⁆ != 0x11 as u8 {
        panic("backfill must write little-endian bytes")
    }
    let mut small: DataByteBuffer = data_byte_buffer()
    small.push_u8(0 as u8)
    match small.overwrite_u32_le(0, 1 as u32) {
        case Fail(_): ()
        case Fine(_): panic("out-of-bounds backfill must fail instead of growing")
    }
}

[test]
micro test_byte_buffer_u64_is_little_endian() -> unit {
    let mut buffer: DataByteBuffer = data_byte_buffer()
    buffer.push_u64_le(0x1122334455667788 as u64)
    if buffer.position() != 8 {
        panic("u64 写入必须占 8 字节")
    }
    let bytes: [u8] = buffer.finish()
    if bytes⁅0⁆ != 0x88 as u8 || bytes⁅7⁆ != 0x11 as u8 {
        panic("u64 必须按小端排列，最低有效字节在前")
    }
}

[test]
micro test_label_list_detects_duplicate_identity() -> unit {
    let mut labels: ArrayList<DataLabel> = ArrayList::new(0)
    let first: LabelId = data_label_id(7)
    match data_define_label(labels, first, 16) {
        case Fine(_): ()
        case Fail(_): panic("标签登记必须成功")
    }
    match data_define_label(labels, first, 32) {
        case Fine(_):
            panic("同一标签身份重复定义必须结构化失败")
        case Fail(_):
            ()
    }
    if !data_label_list_has(labels, data_label_id(7)) {
        panic("已登记标签必须可按身份查到")
    }
}
