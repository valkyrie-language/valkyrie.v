namespace std.data.binary;

using std.collection::{ArrayList, HashMap};
using std.data::{DataOutcome, data_outcome_of, data_outcome_partial, data_outcome_failed, data_outcome_has_errors};
using std.data.binary;
using std.diagnostic::{Span, new_span};
using std.types::{Option, Some, None};

# BIN1 共用字节写出层：有界写入、计量写入、对齐填充与定宽回填。
# 写出与计量共享同一组边界规则；`limit == 0` 表示不设容量上限。
# 回填槽先预留再填写；重复填写、漏填、错宽、跨代、错片段、越界偏移或槽位重叠均结构化失败。
# 回填凭证绑定本次构建代数、片段身份、槽位、槽宽与编码宽度。

structure DataPatchSite {
    owner: DataPatchWriterIdentity
    fragment: u32
    slot: u32
    offset: usize
    width: usize
    generation: u64
    endian: DataEndian
    filled: bool
}

# 槽位键：同一 writer 内 (fragment, slot) 唯一；跨 writer 由 owner 与代次二次校验。
micro data_patch_slot_key(fragment: u32, slot: u32) -> u64 {
    return ((fragment as u64) << 32) | (slot as u64)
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
    generation: u64
    owner: DataPatchWriterIdentity
    patches: ArrayList<DataPatchSite>
    patch_index: HashMap<u64, usize>
}

micro data_byte_writer(limit: usize) -> DataByteWriter {
    return data_byte_writer_generation(limit, 0)
}

micro data_byte_writer_generation(limit: usize, generation: u64) -> DataByteWriter {
    let initial: usize = if limit > 0 { limit } else { 16 }
    return DataByteWriter {
        bytes: ArrayList::new(initial),
        limit: limit,
        generation: generation,
        owner: DataPatchWriterIdentity {},
        patches: ArrayList::new(0),
        patch_index: HashMap::new(0)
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

micro data_write_patch_failure(kind: CodecDiagnostic, at: usize) -> DataOutcome<DataPatchVoucher> {
    let span: Span = new_span(at, at)
    return data_outcome_failed([codec_diagnostic(kind, span)])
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
            # 短写：已接收量为当前位置，目标量为请求字节数；不截断、不谎称全部写入。
            let at: usize = self.position()
            return data_outcome_partial(at, [
                codec_diagnostic(WriteShort, new_span(at, at))
            ])
        }
        let mut index: usize = 0
        while index < count {
            self.append_byte(bytes⁅index⁆)
            index = index + 1
        }
        return data_outcome_of(self.position())
    }

    micro align(mut self, alignment: usize) -> DataOutcome<usize> {
        match data_align_padding(self.position(), alignment) {
            case None:
                return data_write_diag(self.position(), AlignmentZeroWidth, self.position())
            case Some(0):
                return data_outcome_of(self.position())
            case Some(padding):
                return self.write_zeros(padding)
        }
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
        if self.bytes.length() > self.limit {
            return false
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

    # 槽位顺序追加且偏移严格递增：新槽与已有槽重叠当且仅当与最后一个槽重叠。
    private micro site_overlaps(self, offset: usize, width: usize) -> bool {
        if self.patches.length() == 0 {
            return false
        }
        let last: DataPatchSite = self.patches⁅self.patches.length() - 1⁆
        return offset < last.offset + last.width
    }

    # 预留定宽回填槽（宽度只能是 1/2/4/8），返回绑定本 writer 代数与端序编码的回填凭证。
    # 同一 (fragment, slot) 重复预留是结构化失败；不同 writer 的凭证由 owner 隔离。
    micro reserve_patch_in(mut self, fragment: u32, slot: u32, width: usize, endian: DataEndian) -> DataOutcome<DataPatchVoucher> {
        if width != 1 && width != 2 && width != 4 && width != 8 {
            return data_write_patch_failure(WritePatchWidthInvalid, self.position())
        }
        let offset: usize = self.position()
        if !self.can_advance(width) {
            return data_write_patch_failure(WriteLimitExceeded, offset)
        }
        if self.site_overlaps(offset, width) {
            return data_write_patch_failure(WritePatchOverlap, offset)
        }
        let key: u64 = data_patch_slot_key(fragment, slot)
        if self.patch_index.get(key).is_some() {
            return data_write_patch_failure(WritePatchSlotInvalid, offset)
        }
        let mut index: usize = 0
        while index < width {
            self.append_byte(0 as u8)
            index = index + 1
        }
        let site: DataPatchSite = DataPatchSite {
            owner: self.owner,
            fragment: fragment,
            slot: slot,
            offset: offset,
            width: width,
            generation: self.generation,
            endian: endian,
            filled: false
        }
        self.patch_index.insert(key, self.patches.length())
        self.patches.push(site)
        let voucher: DataPatchVoucher = DataPatchVoucher {
            owner: self.owner,
            fragment: fragment,
            slot: slot,
            offset: offset,
            width: width,
            generation: self.generation,
            endian: endian
        }
        return data_outcome_of(voucher)
    }

    # 凭凭证领取槽位：核对 owner、代数、槽位键、偏移、宽度与越界；全部通过后才置 filled。
    micro claim_voucher(mut self, voucher: DataPatchVoucher) -> DataOutcome<usize> {
        if voucher.owner != self.owner {
            return data_write_diag(voucher.offset, WritePatchSlotInvalid, voucher.offset)
        }
        if voucher.generation != self.generation {
            return data_write_diag(voucher.offset, WritePatchGenerationMismatch, voucher.offset)
        }
        let key: u64 = data_patch_slot_key(voucher.fragment, voucher.slot)
        let found: Option<usize> = self.patch_index.get(key)
        if found.is_none() {
            return data_write_diag(voucher.offset, WritePatchSlotInvalid, voucher.offset)
        }
        let site_index: usize = found.unwrap()
        let site: DataPatchSite = self.patches⁅site_index⁆
        if site.generation != voucher.generation {
            return data_write_diag(voucher.offset, WritePatchGenerationMismatch, voucher.offset)
        }
        if site.offset != voucher.offset {
            return data_write_diag(voucher.offset, WritePatchFragmentMismatch, voucher.offset)
        }
        if site.filled {
            return data_write_diag(voucher.offset, WritePatchDuplicate, voucher.offset)
        }
        if site.width != voucher.width {
            return data_write_diag(voucher.offset, WritePatchWidthInvalid, voucher.offset)
        }
        match site.endian {
            case Little:
                match voucher.endian {
                    case Little: ()
                    case Big: return data_write_diag(voucher.offset, WritePatchEndianMismatch, voucher.offset)
                }
            case Big:
                match voucher.endian {
                    case Big: ()
                    case Little: return data_write_diag(voucher.offset, WritePatchEndianMismatch, voucher.offset)
                }
        }
        if voucher.offset + voucher.width > self.bytes.length() {
            return data_write_diag(voucher.offset, WritePatchOutOfRange, voucher.offset)
        }
        self.patches⁅site_index⁆ = DataPatchSite {
            owner: site.owner,
            fragment: site.fragment,
            slot: site.slot,
            offset: site.offset,
            width: site.width,
            generation: site.generation,
            endian: site.endian,
            filled: true
        }
        return data_outcome_of(voucher.offset)
    }

    # 宽写校验与领取必须在写字节之前完成：凭证宽度或端序与本次操作不符时零字节改动。
    micro patch_voucher_u16(mut self, voucher: DataPatchVoucher, value: u16, endian: DataEndian) -> DataOutcome<usize> {
        if voucher.width != 2 {
            return data_write_diag(voucher.offset, WritePatchWidthInvalid, voucher.offset)
        }
        match voucher.endian {
            case Little:
                match endian {
                    case Little: ()
                    case Big: return data_write_diag(voucher.offset, WritePatchEndianMismatch, voucher.offset)
                }
            case Big:
                match endian {
                    case Big: ()
                    case Little: return data_write_diag(voucher.offset, WritePatchEndianMismatch, voucher.offset)
                }
        }
        let claimed: DataOutcome<usize> = self.claim_voucher(voucher)
        if !data_outcome_has_errors(claimed) {
            let low: u8 = (value & (0xFF as u16)) as u8
            let high: u8 = ((value >> 8) & (0xFF as u16)) as u8
            let offset: usize = voucher.offset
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

    micro patch_voucher_u32(mut self, voucher: DataPatchVoucher, value: u32, endian: DataEndian) -> DataOutcome<usize> {
        if voucher.width != 4 {
            return data_write_diag(voucher.offset, WritePatchWidthInvalid, voucher.offset)
        }
        match voucher.endian {
            case Little:
                match endian {
                    case Little: ()
                    case Big: return data_write_diag(voucher.offset, WritePatchEndianMismatch, voucher.offset)
                }
            case Big:
                match endian {
                    case Big: ()
                    case Little: return data_write_diag(voucher.offset, WritePatchEndianMismatch, voucher.offset)
                }
        }
        let claimed: DataOutcome<usize> = self.claim_voucher(voucher)
        if !data_outcome_has_errors(claimed) {
            let mask: u32 = 0xFF as u32
            let offset: usize = voucher.offset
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

    micro patch_voucher_u64(mut self, voucher: DataPatchVoucher, value: u64, endian: DataEndian) -> DataOutcome<usize> {
        if voucher.width != 8 {
            return data_write_diag(voucher.offset, WritePatchWidthInvalid, voucher.offset)
        }
        match voucher.endian {
            case Little:
                match endian {
                    case Little: ()
                    case Big: return data_write_diag(voucher.offset, WritePatchEndianMismatch, voucher.offset)
                }
            case Big:
                match endian {
                    case Big: ()
                    case Little: return data_write_diag(voucher.offset, WritePatchEndianMismatch, voucher.offset)
                }
        }
        let claimed: DataOutcome<usize> = self.claim_voucher(voucher)
        if !data_outcome_has_errors(claimed) {
            let mask: u64 = 0xFF as u64
            let offset: usize = voucher.offset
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

    # 将当前位置单调推进到指定字节偏移，只补齐中间零字节；倒退或超界不改动位置。
    micro pad_to_offset(mut self, target: usize) -> DataOutcome<usize> {
        let current: usize = self.position()
        if target < current {
            return data_write_diag(current, WritePatchOutOfRange, current)
        }
        let padding: usize = target - current
        if !self.can_advance(padding) {
            return data_write_limit(current, current)
        }
        return self.write_zeros(padding)
    }

    # 未经验证的当前字节快照：供回填前计算校验和/布局复核；不校验预留槽是否已填写。
    micro snapshot(self) -> [u8] {
        return self.bytes.to_array()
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

    # 精确长度交付：所有回填已填且写出位置等于冻结上限，否则不交付可用字节。
    micro finish_exact(self, expected: usize) -> DataOutcome<[u8]> {
        if self.position() != expected {
            return data_outcome_failed([codec_diagnostic(WriteShort, new_span(self.position(), self.position()))])
        }
        return self.finish()
    }
}

# 计量写出器：与 DataByteWriter 使用同一套容量与对齐规则，只累计长度不保存字节。
struct DataMeasureSink {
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
        match data_align_padding(self.offset, alignment) {
            case None:
                return data_write_diag(self.offset, AlignmentZeroWidth, self.offset)
            case Some(0):
                return data_outcome_of(self.offset)
            case Some(padding):
                return self.advance(padding)
        }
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
