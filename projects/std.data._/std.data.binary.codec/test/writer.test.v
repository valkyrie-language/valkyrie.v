namespace std.data.binary.codec;

using std.data::{DataOutcome, data_outcome_value_or, data_outcome_has_errors, data_outcome_diagnostics};
using std.diagnostic::{Diagnostic, diagnostic_code};

# BIN1 字节写出层测试：端序、容量上限、对齐、定宽回填与计量一致性。

[test]
micro test_writer_integer_endian_roundtrip() -> unit {
    let mut writer: DataByteWriter = data_byte_writer(0)
    writer.write_u16(0x0201 as u16, Little)
    writer.write_u32(0x01020304 as u32, Big)
    writer.write_u64(0x0807060504030201 as u64, Little)
    let bytes: [u8] = data_outcome_value_or(writer.finish(), [])
    if bytes.length() != 14 {
        std::types::panic("writer must emit exact integer byte widths")
    }
    let mut cursor: DataByteCursor = data_byte_cursor(data_byte_view_of(bytes))
    if data_outcome_value_or(cursor.read_u16(Little), 0 as u16) as u64 != 0x0201 {
        std::types::panic("little-endian u16 write mismatch")
    }
    if data_outcome_value_or(cursor.read_u32(Big), 0 as u32) as u64 != 0x01020304 {
        std::types::panic("big-endian u32 write mismatch")
    }
    if data_outcome_value_or(cursor.read_u64(Little), 0 as u64) as u64 != 0x0807060504030201 {
        std::types::panic("little-endian u64 write mismatch")
    }
}

[test]
micro test_writer_limit_rejects_without_advancing() -> unit {
    let mut writer: DataByteWriter = data_byte_writer(3)
    let rejected: DataOutcome<usize> = writer.write_u32(1 as u32, Little)
    if !data_outcome_has_errors(rejected) {
        std::types::panic("write beyond limit must fail")
    }
    if writer.position() != 0 {
        std::types::panic("rejected write must not advance position")
    }
    let diag: Diagnostic = data_outcome_diagnostics(rejected)⁅0⁆
    if !diagnostic_code(diag).equals("std.data.codec.write_limit_exceeded") {
        std::types::panic("limit diagnostic code mismatch")
    }
    let mut measure: DataMeasureSink = data_measure_sink(3)
    let measured_rejected: DataOutcome<usize> = measure.write_u32(1 as u32, Little)
    if !data_outcome_has_errors(measured_rejected) {
        std::types::panic("measure write beyond limit must fail")
    }
    if measure.position() != 0 {
        std::types::panic("measure rejection must not advance position")
    }
}

[test]
micro test_writer_align_and_patch_rules() -> unit {
    let mut writer: DataByteWriter = data_byte_writer(0)
    writer.write_u8(0xAA as u8)
    let patch: DataOutcome<usize> = writer.reserve_patch(4)
    if data_outcome_has_errors(patch) {
        std::types::panic("reserve_patch must succeed")
    }
    let offset: usize = data_outcome_value_or(patch, 0)
    if offset != 1 {
        std::types::panic("patch slot offset mismatch")
    }
    writer.write_u8(0xBB as u8)
    writer.align(4)
    if writer.position() != 8 {
        std::types::panic("align must pad to next boundary")
    }
    let filled: DataOutcome<usize> = writer.patch_u32(offset, 0x11223344 as u32, Little)
    if data_outcome_has_errors(filled) {
        std::types::panic("patch_u32 must succeed")
    }
    let duplicate: DataOutcome<usize> = writer.patch_u32(offset, 0 as u32, Little)
    if !data_outcome_has_errors(duplicate) {
        std::types::panic("duplicate patch fill must fail")
    }
    let wrong_width: DataOutcome<usize> = writer.patch_u16(offset, 0 as u16, Little)
    if !data_outcome_has_errors(wrong_width) {
        std::types::panic("wrong patch width must fail")
    }
    let bytes: [u8] = data_outcome_value_or(writer.finish(), [])
    if bytes.length() != 8 {
        std::types::panic("finish must return aligned length")
    }
    let mut cursor: DataByteCursor = data_byte_cursor(data_byte_view_of(bytes))
    cursor.skip(1)
    if data_outcome_value_or(cursor.read_u32(Little), 0 as u32) as u64 != 0x11223344 {
        std::types::panic("patched little-endian u32 mismatch")
    }
}

[test]
micro test_writer_unfilled_patch_reports_missing() -> unit {
    let mut writer: DataByteWriter = data_byte_writer(0)
    writer.reserve_patch(2)
    let finished: DataOutcome<[u8]> = writer.finish()
    if !data_outcome_has_errors(finished) {
        std::types::panic("unfilled patch must fail finish")
    }
    let diag: Diagnostic = data_outcome_diagnostics(finished)⁅0⁆
    if !diagnostic_code(diag).equals("std.data.codec.invalid_patch") {
        std::types::panic("missing patch diagnostic code mismatch")
    }
}

[test]
micro test_measure_and_write_share_position_rules() -> unit {
    let mut writer: DataByteWriter = data_byte_writer(0)
    let mut measure: DataMeasureSink = data_measure_sink(0)
    writer.write_u8(1 as u8)
    measure.write_u8(1 as u8)
    writer.write_u16(2 as u16, Big)
    measure.write_u16(2 as u16, Big)
    writer.write_bytes([3 as u8, 4 as u8, 5 as u8])
    measure.write_bytes([3 as u8, 4 as u8, 5 as u8])
    writer.align(8)
    measure.align(8)
    writer.write_u64(6 as u64, Little)
    measure.write_u64(6 as u64, Little)
    if writer.position() != measure.position() {
        std::types::panic("measure and write positions must match")
    }
}
