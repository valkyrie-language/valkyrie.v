namespace std.data.binary;

using std.data::{DataOutcome, data_outcome_value_or, data_outcome_has_errors};
using std.data.binary;
using std.types::{Option, Some, None};

[test]
micro test_varint_reads_bounded_unsigned_groups() -> unit {
    # 300 = 44 | (2 << 7)：两组，延续位 1 后 0。
    let bytes: [u8] = [0xAC as u8, 0x02 as u8]
    let mut cursor: DataByteCursor = data_byte_cursor(data_byte_view_of(bytes))
    match read_varint_u32(cursor, 300, 5) {
        case Fine(decoded):
            if decoded.value != 300 || decoded.consumed != 2 {
                std::types::panic("varint value and consumed length mismatch")
            }
        case Failed(diagnostics):
            std::types::panic("bounded varint must decode: " ++ diagnostics⁅0⁆.message)
        case Partial(value, diagnostics):
            std::types::panic("varint decode must be complete")
    }
}

[test]
micro test_varint_rejects_value_above_max() -> unit {
    let bytes: [u8] = [0xAC as u8, 0x02 as u8]
    let mut cursor: DataByteCursor = data_byte_cursor(data_byte_view_of(bytes))
    let outcome: DataOutcome<DataVarintValue> = read_varint_u32(cursor, 299, 5)
    if !data_outcome_has_errors(outcome) {
        std::types::panic("varint above declared max must fail")
    }
    if cursor.position() != 0 {
        std::types::panic("failed varint read must not advance the cursor")
    }
}

[test]
micro test_length_prefixed_view_bounds() -> unit {
    let bytes: [u8] = [3 as u8, 0xAA as u8, 0xBB as u8, 0xCC as u8, 0xDD as u8]
    let mut cursor: DataByteCursor = data_byte_cursor(data_byte_view_of(bytes))
    match read_length_prefixed_view(cursor, Little) {
        case Fine(view):
            if view.base != 4 || view.length != 3 {
                std::types::panic("length-prefixed view must track base and length")
            }
            if view.bytes⁅view.base + 1⁆ != 0xBB {
                std::types::panic("length-prefixed view must share source bytes")
            }
        case Failed(diagnostics):
            std::types::panic("valid length-prefixed field must read")
        case Partial(view, diagnostics):
            std::types::panic("length-prefixed read must be complete")
    }
}

[test]
micro test_optional_field_absent_keeps_cursor() -> unit {
    let bytes: [u8] = [3 as u8, 0xAA as u8, 0xBB as u8, 0xCC as u8]
    let mut cursor: DataByteCursor = data_byte_cursor(data_byte_view_of(bytes))
    match read_optional_length_prefixed(cursor, Little, false) {
        case Fine(value):
            match value {
                case Some(_):
                    std::types::panic("absent optional field must not produce a value")
                case None: ()
            }
            if cursor.position() != 0 {
                std::types::panic("absent optional field must not advance the cursor")
            }
        case Failed(diagnostics):
            std::types::panic("absent optional field must not fail")
        case Partial(value, diagnostics):
            std::types::panic("absent optional field must be complete")
    }
}

[test]
micro test_counted_record_views_checked() -> unit {
    let bytes: [u8] = [1 as u8, 2 as u8, 3 as u8, 4 as u8]
    let mut cursor: DataByteCursor = data_byte_cursor(data_byte_view_of(bytes))
    match read_counted_record_views(cursor, 2, 2) {
        case Fine(views):
            if views.length() != 2 {
                std::types::panic("counted sequence must keep declared record count")
            }
            if views⁅0⁆.base != 0 || views⁅0⁆.length != 2 {
                std::types::panic("first record view bounds mismatch")
            }
            if views⁅1⁆.base != 2 || views⁅1⁆.length != 2 {
                std::types::panic("second record view bounds mismatch")
            }
        case Failed(diagnostics):
            std::types::panic("bounded counted sequence must read: " ++ diagnostics⁅0⁆.message)
        case Partial(views, diagnostics):
            std::types::panic("counted sequence read must be complete")
    }
    let mut overflow: DataByteCursor = data_byte_cursor(data_byte_view_of(bytes))
    let rejected: DataOutcome<[DataByteView]> = read_counted_record_views(overflow, 3, 2)
    if !data_outcome_has_errors(rejected) {
        std::types::panic("count beyond available bytes must fail")
    }
}

[test]
micro test_reference_resolved_within_frame_bounds() -> unit {
    let bytes: [u8] = [1 as u8, 2 as u8, 3 as u8, 4 as u8]
    let view: DataByteView = data_byte_view_of(bytes)
    let ok: DataReference = DataReference { offset: 2, domain: 0 }
    match resolve_reference_in(view, ok, 2) {
        case Fine(target):
            if target.base != 2 || target.length != 2 {
                std::types::panic("in-bounds reference view mismatch")
            }
        case Failed(diagnostics):
            std::types::panic("in-bounds reference must resolve")
        case Partial(target, diagnostics):
            std::types::panic("reference resolution must be complete")
    }
    let out: DataReference = DataReference { offset: 2, domain: 0 }
    let rejected: DataOutcome<DataByteView> = resolve_reference_in(view, out, 4)
    if !data_outcome_has_errors(rejected) {
        std::types::panic("out-of-range reference must fail")
    }
}

[test]
micro test_deferred_read_retains_view() -> unit {
    let bytes: [u8] = [1 as u8, 2 as u8, 3 as u8, 4 as u8]
    let mut cursor: DataByteCursor = data_byte_cursor(data_byte_view_of(bytes))
    match defer_read(cursor, 3) {
        case Fine(deferred):
            let later: DataByteCursor = deferred_cursor(deferred)
            if later.remaining() != 3 {
                std::types::panic("deferred view must retain declared length")
            }
            if data_outcome_value_or(later.read_u8(), 0 as u8) as usize != 1 {
                std::types::panic("deferred cursor must read retained bytes")
            }
        case Failed(diagnostics):
            std::types::panic("deferred read must succeed")
        case Partial(deferred, diagnostics):
            std::types::panic("deferred read must be complete")
    }
}
