namespace std.data.binary;

using std.collection::{ArrayList};
using std.data::{DataOutcome, data_outcome_of, data_outcome_partial, data_outcome_has_errors};
using std.data.binary.{CodecDiagnostic, DataEndian, codec_diagnostic};
using std.diagnostic::{Span, new_span};

# BIN1 共用字节写出层：有界写入、计量写入、对齐填充与定宽回填。
# 写出与计量共享同一组边界规则；`limit == 0` 表示不设容量上限。
# 回填槽必须先预留再填写，重复填写、漏填、错宽或越界偏移均结构化失败。

structure DataPatchSite {
    offset: usize
    width: usize
    filled: bool
}

trait DataByteSink {
    micro position(self) -> usize
    micro write_u8(mut self, value: u8) -> DataOutcome<usize>
    micro write_u16(mut self, value: u16, endian: DataEndian) -> DataOutcome<usize>
    micro write_u32(mut self, value: u32, endian: DataEndian) -> DataOutcome<usize>
    micro write_u64(mut self, value: u64, endian: DataEndian) -> DataOutcome<usize>
    micro write_bytes(mut self, bytes: [u8]) -> DataOutcome<usize>
    micro align(mut self, alignment: usize) -> DataOutcome<usize>
}

class DataByteWriter {
    bytes: ArrayList<u8>
    limit: usize
    patches: ArrayList<DataPatchSite>
}

micro data_byte_writer(limit: usize) -> DataByteWriter {
    let initial: usize = if limit > 0 { limit } else { 16 }
    return DataByteWriter {
        bytes: ArrayList::new(initial),
        limit: limit,
        patches: ArrayList::new(0)
    }
}

micro data_write_limit<T>(placeholder: T, at: usize) -> DataOutcome<T> {
    let span: Span = new_span(at, at)
    return data_outcome_partial(placeholder, [codec_diagnostic(WriteLimitExceeded, span)])
}

micro data_write_diag<T>(placeholder: T, kind: CodecDiagnostic, at: usize) -> DataOutcome<T> {
    let span: Span = new_span(at, at)
    return data_outcome_partial(placeholder, [codec_diagnostic(kind, span)])
}

imply DataByteWriter: DataByteSink {
    micro position(self) -> usize {
        return self.bytes.length()
    }

    micro write_u8(mut self, value: u8) -> DataOutcome<usize> {
        if !self.can_advance(1) {
            return data_write_limit(self.position(), self.position())
        }
        self.append_byte(value)
        return data_outcome_of(self.position())
    }

    micro write_u16(mut self, value: u16, endian: DataEndian) -> DataOutcome<usize> {
        if !self.can_advance(2) {
            return data_write_limit(self.position(), self.position())
        }
        match endian {
            case Little:
                self.append_byte((value & (0xFF as u16)) as u8)
                self.append_byte(((value >> 8) & (0xFF as u16)) as u8)
            case Big:
                self.append_byte(((value >> 8) & (0xFF as u16)) as u8)
                self.append_byte((value & (0xFF as u16)) as u8)
        }
        return data_outcome_of(self.position())
    }

    micro write_u32(mut self, value: u32, endian: DataEndian) -> DataOutcome<usize> {
        if !self.can_advance(4) {
            return data_write_limit(self.position(), self.position())
        }
        let mask: u32 = 0xFF as u32
        match endian {
            case Little:
                self.append_byte((value & mask) as u8)
                self.append_byte(((value >> 8) & mask) as u8)
                self.append_byte(((value >> 16) & mask) as u8)
                self.append_byte(((value >> 24) & mask) as u8)
            case Big:
                self.append_byte(((value >> 24) & mask) as u8)
                self.append_byte(((value >> 16) & mask) as u8)
                self.append_byte(((value >> 8) & mask) as u8)
                self.append_byte((value & mask) as u8)
        }
        return data_outcome_of(self.position())
    }

    micro write_u64(mut self, value: u64, endian: DataEndian) -> DataOutcome<usize> {
        if !self.can_advance(8) {
            return data_write_limit(self.position(), self.position())
        }
        let mask: u64 = 0xFF as u64
        match endian {
            case Little:
                let mut shift: u64 = 0
                while shift < 64 {
                    self.append_byte(((value >> shift) & mask) as u8)
                    shift = shift + 8
                }
            case Big:
                let mut shift: u64 = 64
                while shift > 0 {
                    shift = shift - 8
                    self.append_byte(((value >> shift) & mask) as u8)
                }
        }
        return data_outcome_of(self.position())
    }

    micro write_bytes(mut self, bytes: [u8]) -> DataOutcome<usize> {
        let count: usize = bytes.length()
        if !self.can_advance(count) {
            return data_write_limit(self.position(), self.position())
        }
        let mut index: usize = 0
        while index < count {
            self.append_byte(bytes⁅index⁆)
            index = index + 1
        }
        return data_outcome_of(self.position())
    }

    micro align(mut self, alignment: usize) -> DataOutcome<usize> {
        if alignment == 0 {
            return data_write_diag(self.position(), AlignmentZeroWidth, self.position())
        }
        let remainder: usize = self.position() % alignment
        if remainder == 0 {
            return data_outcome_of(self.position())
        }
        return self.write_zeros(alignment - remainder)
    }
}

imply DataByteWriter {
    micro remaining(self) -> usize {
        if self.limit == 0 {
            return 0
        }
        if self.bytes.length() >= self.limit {
            return 0
        }
        return self.limit - self.bytes.length()
    }

    micro can_advance(self, count: usize) -> bool {
        if self.limit == 0 {
            return true
        }
        return count <= self.limit - self.bytes.length()
    }

    micro append_byte(mut self, value: u8) -> unit {
        self.bytes.push(value)
    }

    micro write_zeros(mut self, count: usize) -> DataOutcome<usize> {
        if !self.can_advance(count) {
            return data_write_limit(self.position(), self.position())
        }
        let mut index: usize = 0
        while index < count {
            self.append_byte(0 as u8)
            index = index + 1
        }
        return data_outcome_of(self.position())
    }

    # 预留定宽回填槽（宽度只能是 1/2/4/8），返回槽起始偏移。
    micro reserve_patch(mut self, width: usize) -> DataOutcome<usize> {
        if width != 1 && width != 2 && width != 4 && width != 8 {
            return data_write_diag(self.position(), WritePatchWidthInvalid, self.position())
        }
        let offset: usize = self.position()
        if !self.can_advance(width) {
            return data_write_limit(offset, offset)
        }
        let mut index: usize = 0
        while index < width {
            self.append_byte(0 as u8)
            index = index + 1
        }
        self.patches.push(DataPatchSite { offset: offset, width: width, filled: false })
        return data_outcome_of(offset)
    }

    micro find_patch(self, offset: usize) -> i32 {
        let mut index: usize = 0
        while index < self.patches.length() {
            if self.patches⁅index⁆.offset == offset {
                return index as i32
            }
            index = index + 1
        }
        return -1
    }

    micro claim_patch(mut self, offset: usize, width: usize) -> DataOutcome<usize> {
        let found: i32 = self.find_patch(offset)
        if found < 0 {
            return data_write_diag(offset, WritePatchOutOfRange, offset)
        }
        let site: DataPatchSite = self.patches⁅found as usize⁆
        if site.filled {
            return data_write_diag(offset, WritePatchDuplicate, offset)
        }
        if site.width != width {
            return data_write_diag(offset, WritePatchWidthInvalid, offset)
        }
        self.patches⁅found as usize⁆ = DataPatchSite {
            offset: site.offset,
            width: site.width,
            filled: true
        }
        return data_outcome_of(offset)
    }

    micro patch_u16(mut self, offset: usize, value: u16, endian: DataEndian) -> DataOutcome<usize> {
        let claimed: DataOutcome<usize> = self.claim_patch(offset, 2)
        if !data_outcome_has_errors(claimed) {
            let low: u8 = (value & (0xFF as u16)) as u8
            let high: u8 = ((value >> 8) & (0xFF as u16)) as u8
            match endian {
                case Little:
                    self.bytes⁅offset⁆ = low
                    self.bytes⁅offset + 1⁆ = high
                case Big:
                    self.bytes⁅offset⁆ = high
                    self.bytes⁅offset + 1⁆ = low
            }
        }
        return claimed
    }

    micro patch_u32(mut self, offset: usize, value: u32, endian: DataEndian) -> DataOutcome<usize> {
        let claimed: DataOutcome<usize> = self.claim_patch(offset, 4)
        if !data_outcome_has_errors(claimed) {
            let mask: u32 = 0xFF as u32
            let mut index: usize = 0
            while index < 4 {
                let mut shift: u32 = 0
                match endian {
                    case Little:
                        shift = (index as u32) * (8 as u32)
                    case Big:
                        shift = ((3 - index) as u32) * (8 as u32)
                }
                self.bytes⁅offset + index⁆ = ((value >> shift) & mask) as u8
                index = index + 1
            }
        }
        return claimed
    }

    micro patch_u64(mut self, offset: usize, value: u64, endian: DataEndian) -> DataOutcome<usize> {
        let claimed: DataOutcome<usize> = self.claim_patch(offset, 8)
        if !data_outcome_has_errors(claimed) {
            let mask: u64 = 0xFF as u64
            let mut index: usize = 0
            while index < 8 {
                let mut shift: u64 = 0
                match endian {
                    case Little:
                        shift = (index as u64) * (8 as u64)
                    case Big:
                        shift = ((7 - index) as u64) * (8 as u64)
                }
                self.bytes⁅offset + index⁆ = ((value >> shift) & mask) as u8
                index = index + 1
            }
        }
        return claimed
    }

    # 结束写出：所有预留槽必须已填写，否则返回带未填诊断的部分结果。
    micro finish(self) -> DataOutcome<[u8]> {
        let mut index: usize = 0
        while index < self.patches.length() {
            let site: DataPatchSite = self.patches⁅index⁆
            if !site.filled {
                let span: Span = new_span(site.offset, site.offset + site.width)
                return data_outcome_partial(
                    self.bytes.to_array(),
                    [codec_diagnostic(WritePatchMissing, span)]
                )
            }
            index = index + 1
        }
        return data_outcome_of(self.bytes.to_array())
    }
}

# 计量写出器：与 DataByteWriter 使用同一套容量与对齐规则，只累计长度不保存字节。
structure DataMeasureSink {
    offset: usize
    limit: usize
}

micro data_measure_sink(limit: usize) -> DataMeasureSink {
    return DataMeasureSink { offset: 0, limit: limit }
}

imply DataMeasureSink: DataByteSink {
    micro position(self) -> usize {
        return self.offset
    }

    micro write_u8(mut self, value: u8) -> DataOutcome<usize> {
        return self.advance(1)
    }

    micro write_u16(mut self, value: u16, endian: DataEndian) -> DataOutcome<usize> {
        return self.advance(2)
    }

    micro write_u32(mut self, value: u32, endian: DataEndian) -> DataOutcome<usize> {
        return self.advance(4)
    }

    micro write_u64(mut self, value: u64, endian: DataEndian) -> DataOutcome<usize> {
        return self.advance(8)
    }

    micro write_bytes(mut self, bytes: [u8]) -> DataOutcome<usize> {
        return self.advance(bytes.length())
    }

    micro align(mut self, alignment: usize) -> DataOutcome<usize> {
        if alignment == 0 {
            return data_write_diag(self.offset, AlignmentZeroWidth, self.offset)
        }
        let remainder: usize = self.offset % alignment
        if remainder == 0 {
            return data_outcome_of(self.offset)
        }
        return self.advance(alignment - remainder)
    }
}

imply DataMeasureSink {
    micro can_advance(self, count: usize) -> bool {
        if self.limit == 0 {
            return true
        }
        return count <= self.limit - self.offset
    }

    micro advance(mut self, count: usize) -> DataOutcome<usize> {
        if !self.can_advance(count) {
            return data_write_limit(self.offset, self.offset)
        }
        self.offset = self.offset + count
        return data_outcome_of(self.offset)
    }
}
