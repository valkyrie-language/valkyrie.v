namespace std.data.binary;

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
    let patch: DataOutcome<DataPatchVoucher> = writer.reserve_patch_in(0, 0, 4, Little)
    if data_outcome_has_errors(patch) {
        std::types::panic("reserve_patch_in must succeed")
    }
    let voucher: DataPatchVoucher = data_outcome_value_or(
        patch,
        DataPatchVoucher { owner: DataPatchWriterIdentity {}, fragment: 0, slot: 0, offset: 0, width: 0, generation: 0, endian: Little }
    )
    let offset: usize = voucher.offset
    if offset != 1 {
        std::types::panic("patch slot offset mismatch")
    }
    writer.write_u8(0xBB as u8)
    writer.align(4)
    if writer.position() != 8 {
        std::types::panic("align must pad to next boundary")
    }
    let filled: DataOutcome<usize> = writer.patch_voucher_u32(voucher, 0x11223344 as u32, Little)
    if data_outcome_has_errors(filled) {
        std::types::panic("patch_voucher_u32 must succeed")
    }
    let duplicate: DataOutcome<usize> = writer.patch_voucher_u32(voucher, 0 as u32, Little)
    if !data_outcome_has_errors(duplicate) {
        std::types::panic("duplicate patch fill must fail")
    }
    let wrong_width: DataOutcome<usize> = writer.patch_voucher_u16(voucher, 0 as u16, Little)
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
    writer.reserve_patch_in(0, 0, 2, Little)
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
micro test_patch_voucher_binds_generation_and_fragment() -> unit {
    let mut writer: DataByteWriter = data_byte_writer_generation(0, 5)
    let reserved: DataOutcome<DataPatchVoucher> = writer.reserve_patch_in(7, 3, 4, Little)
    if data_outcome_has_errors(reserved) {
        std::types::panic("voucher reservation must succeed")
    }
    let voucher: DataPatchVoucher = data_outcome_value_or(
        reserved,
        DataPatchVoucher { owner: DataPatchWriterIdentity {}, fragment: 0, slot: 0, offset: 0, width: 0, generation: 0, endian: Little }
    )
    let filled: DataOutcome<usize> = writer.patch_voucher_u32(voucher, 0x11223344 as u32, Little)
    if data_outcome_has_errors(filled) {
        std::types::panic("matching voucher must fill the slot")
    }
    let mut other: DataByteWriter = data_byte_writer(0)
    other.write_u8(0 as u8)
    let cross: DataOutcome<usize> = other.patch_voucher_u32(voucher, 1 as u32, Little)
    if !data_outcome_has_errors(cross) {
        std::types::panic("voucher from another generation must be rejected")
    }
}

[test]
micro test_patch_voucher_rejects_wrong_width_without_mutating_bytes() -> unit {
    let mut writer: DataByteWriter = data_byte_writer(0)
    let reserved: DataOutcome<DataPatchVoucher> = writer.reserve_patch_in(1, 1, 1, Little)
    let voucher: DataPatchVoucher = data_outcome_value_or(
        reserved,
        DataPatchVoucher { owner: DataPatchWriterIdentity {}, fragment: 0, slot: 0, offset: 0, width: 0, generation: 0, endian: Little }
    )
    writer.write_u8(0xAB as u8)
    let before: [u8] = writer.snapshot()
    let wrong: DataOutcome<usize> = writer.patch_voucher_u32(voucher, 0x11223344 as u32, Little)
    let after: [u8] = writer.snapshot()
    if !data_outcome_has_errors(wrong) || before.length() != after.length() {
        std::types::panic("a u32 patch must be rejected for a one-byte voucher")
    }
    let mut index: usize = 0
    while index < before.length() {
        if before⁅index⁆ != after⁅index⁆ {
            std::types::panic("a rejected voucher patch must not mutate any byte")
        }
        index = index + 1
    }
}

[test]
micro test_patch_voucher_rejects_same_generation_other_writer() -> unit {
    let mut first: DataByteWriter = data_byte_writer_generation(0, 9)
    let mut second: DataByteWriter = data_byte_writer_generation(0, 9)
    let reserved: DataOutcome<DataPatchVoucher> = first.reserve_patch_in(4, 2, 4, Little)
    let voucher: DataPatchVoucher = data_outcome_value_or(
        reserved,
        DataPatchVoucher { owner: DataPatchWriterIdentity {}, fragment: 0, slot: 0, offset: 0, width: 0, generation: 0, endian: Little }
    )
    let second_reserved: DataOutcome<DataPatchVoucher> = second.reserve_patch_in(4, 2, 4, Little)
    let before: [u8] = second.snapshot()
    let cross: DataOutcome<usize> = second.patch_voucher_u32(voucher, 7 as u32, Little)
    let after: [u8] = second.snapshot()
    if data_outcome_has_errors(second_reserved) || !data_outcome_has_errors(cross) || before != after {
        std::types::panic("same generation writers must not share patch authority")
    }
}

[test]
micro test_patch_voucher_rejects_duplicate_slot_reservation() -> unit {
    let mut writer: DataByteWriter = data_byte_writer(0)
    let first: DataOutcome<DataPatchVoucher> = writer.reserve_patch_in(3, 1, 4, Little)
    let second: DataOutcome<DataPatchVoucher> = writer.reserve_patch_in(3, 1, 4, Little)
    if data_outcome_has_errors(first) || !data_outcome_has_errors(second) {
        std::types::panic("the same (fragment, slot) must not be reserved twice by one writer")
    }
}

[test]
micro test_patch_voucher_u16_and_u64_write_their_own_width_only() -> unit {
    let mut writer: DataByteWriter = data_byte_writer(0)
    let short_reserved: DataOutcome<DataPatchVoucher> = writer.reserve_patch_in(1, 1, 2, Big)
    let long_reserved: DataOutcome<DataPatchVoucher> = writer.reserve_patch_in(1, 2, 8, Little)
    let short: DataPatchVoucher = data_outcome_value_or(
        short_reserved,
        DataPatchVoucher { owner: DataPatchWriterIdentity {}, fragment: 0, slot: 0, offset: 0, width: 0, generation: 0, endian: Little }
    )
    let long: DataPatchVoucher = data_outcome_value_or(
        long_reserved,
        DataPatchVoucher { owner: DataPatchWriterIdentity {}, fragment: 0, slot: 0, offset: 0, width: 0, generation: 0, endian: Little }
    )
    if data_outcome_has_errors(writer.patch_voucher_u16(short, 0xBEEF as u16, Big)) {
        std::types::panic("u16 voucher must accept a u16 patch")
    }
    if !data_outcome_has_errors(writer.patch_voucher_u32(short, 0 as u32, Little)) {
        std::types::panic("a filled u16 voucher must reject a later u32 patch")
    }
    if data_outcome_has_errors(writer.patch_voucher_u64(long, 0x0102030405060708 as u64, Little)) {
        std::types::panic("u64 voucher must accept a u64 patch")
    }
    let bytes: [u8] = data_outcome_value_or(writer.finish(), [])
    if bytes.length() != 10 || bytes⁅0⁆ != 0xBE as u8 || bytes⁅1⁆ != 0xEF as u8 {
        std::types::panic("u16 big-endian patch must land in its own slot only")
    }
}

[test]
micro test_patch_voucher_rejects_wrong_endian_without_mutating_bytes() -> unit {
    let mut writer: DataByteWriter = data_byte_writer(0)
    let reserved: DataOutcome<DataPatchVoucher> = writer.reserve_patch_in(2, 5, 4, Little)
    let voucher: DataPatchVoucher = data_outcome_value_or(
        reserved,
        DataPatchVoucher { owner: DataPatchWriterIdentity {}, fragment: 0, slot: 0, offset: 0, width: 0, generation: 0, endian: Little }
    )
    writer.write_u32(0x11223344 as u32, Little)
    let before: [u8] = writer.snapshot()
    let wrong: DataOutcome<usize> = writer.patch_voucher_u32(voucher, 0xAABBCCDD as u32, Big)
    let after: [u8] = writer.snapshot()
    if !data_outcome_has_errors(wrong) || before != after {
        std::types::panic("a big-endian patch must be rejected for a little-endian reservation without mutating bytes")
    }
    # 被拒绝后槽位仍未领取，按预留端序回填仍应成功。
    let correct: DataOutcome<usize> = writer.patch_voucher_u32(voucher, 0xAABBCCDD as u32, Little)
    if data_outcome_has_errors(correct) {
        std::types::panic("rejected wrong-endian patch must not consume the voucher")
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

[test]
micro test_writer_pad_to_offset_and_finish_exact() -> unit {
    let mut writer: DataByteWriter = data_byte_writer(8)
    writer.write_u8(1 as u8)
    writer.write_u8(2 as u8)
    if data_outcome_has_errors(writer.pad_to_offset(4)) || writer.position() != 4 {
        std::types::panic("pad_to_offset must zero-fill up to target offset")
    }
    let backward: DataOutcome<usize> = writer.pad_to_offset(3)
    if !data_outcome_has_errors(backward) || writer.position() != 4 {
        std::types::panic("pad_to_offset must reject moving backwards without advancing")
    }
    let beyond: DataOutcome<usize> = writer.pad_to_offset(9)
    if !data_outcome_has_errors(beyond) || writer.position() != 4 {
        std::types::panic("pad_to_offset must reject exceeding writer limit")
    }
    if !data_outcome_has_errors(writer.finish_exact(5)) {
        std::types::panic("finish_exact must reject mismatched final position")
    }
    if data_outcome_has_errors(writer.pad_to_offset(8)) {
        std::types::panic("final pad within limit must succeed")
    }
    let bytes: [u8] = data_outcome_value_or(writer.finish_exact(8), [])
    if bytes.length() != 8 || bytes⁅0⁆ != 1 || bytes⁅2⁆ != 0 || bytes⁅7⁆ != 0 {
        std::types::panic("finish_exact must emit exact zero-padded byte count")
    }
}