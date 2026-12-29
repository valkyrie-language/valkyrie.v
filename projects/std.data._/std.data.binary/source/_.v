namespace std.data.binary;

# Ownership freeze (2026-12-28):
# - root package owns bounded byte/bit views, frames and parent checkpoints,
#   field/record combinators, checked measurement, layout, write/backfill and
#   local assembly.
# - it never owns concrete format names, product records, magic numbers,
#   resource packages, language types, ABI decisions or linker policy.
# - Product resource bundles, their records, ordering, checksum, read/write and
#   samples belong to the Legion resource module; this root package carries no
#   product magic number, resource record, dialect constant or sample.
# - binary codecs share source/revision/diagnostic/outcome rules with std.data
#   but never reuse text lexer/parser/tree contracts.

using std.data::{DataOutcome, data_outcome_failed, data_outcome_of, data_outcome_partial};
using std.data.binary.{CodecDiagnostic, codec_diagnostic};
using std.diagnostic::{Span, new_span};
using std.collection::{ArrayList};
using std.types::{Option, Some, None};

# std.data.binary — 二进制字节编解码能力层。
#
# 只承载"字节如何被读取/写入"的能力：字节视图与偏移基址、端序、位级位置、
# 对齐与边界检查、越界结构化失败。任何具体容器格式（wasm/class/clr/jar/zip）
# 的节/段/表/项语义一律不进入本包；容器格式适配器调用本层，不许把解压/解码
# 实现内联进格式包。
#
# 越界与恢复语义（错误容许）：任何读取越界时**游标不推进**，返回带
# `std.data.codec.input_exhausted`（Error）诊断的结果；是否重同步、在何处
# 重同步由调用方（格式适配器）按自己的同步点决定——codec 不知道格式边界，
# 不得替调用方跳字节，也不得 panic 或返回吞掉越界的伪值。
#
# 常数纪律：magic number（`\0asm`、`0xCAFEBABE`、PK 头等）与字段宽度
# 一律用具名零参函数表达（语言暂无顶层常量声明），不散落裸数字。
#
# 数组访问纪律：本层一律用基数 `⁅ ⁆`（0 基、返回裸值）并自行做边界检查——
# 序数 `[ ]`/`get`（1 基、`Option`）不用于连续下标访问，`Option` 不参与算术。
# `⁅ ⁆` 越界 panic 路径当前各后端尚无 raise 目标合同，本层所有访问点前置
# 边界检查，动态上永不越界，不依赖 panic 行为兜底。

# 字节序：多字节整数读取时的字节排列。
# 纯标记（二选一、无 payload）必须是 `enums`；`unite` 是带 payload 的可区分
# 联合（引用语义），拿它当布尔/枚举是类型选择错误。裸 enums 的 match 在当前
# lowering 下无 extractor 身份可用，这是实现侧现状，不为它改类型设计。
enums DataEndian {
    Little
    Big
}

# 位序：位流读取/写入时先消费字节的哪一端（DEFLATE 为 LSB 先读）。
# 同为纯标记，`enums` 形态。
enums DataBitOrder {
    LeastSignificantBitFirst
    MostSignificantBitFirst
}

# 位级位置：字节偏移 + 位偏移（0..7）。
structure DataBitPosition {
    byte_offset: usize
    bit_offset: usize
}

# 来源身份：同一份字节数组派生的所有子视图共享；不同来源即使基址、长度、内容相同也不相等。
class DataByteSourceIdentity {
}

# 字节视图：底层字节数组 + 偏移基址 + 长度 + 不可混淆的来源身份。
structure DataByteView {
    bytes: [u8]
    base: usize
    length: usize
    origin: DataByteSourceIdentity
}

# 视图构造并校验窗口合法性：`base + length` 不得越出底层数组。
# 非法窗口返回无值失败。
micro data_byte_view(bytes: [u8], base: usize, length: usize) -> DataOutcome<DataByteView> {
    let capacity: usize = bytes.length()
    if base > capacity {
        let span: Span = new_span(capacity, capacity)
        return data_outcome_failed<DataByteView>([codec_diagnostic(ViewBaseBeyondBuffer, span)])
    }
    if length > capacity - base {
        let span: Span = new_span(base, capacity)
        return data_outcome_failed<DataByteView>([codec_diagnostic(ViewLengthBeyondBuffer, span)])
    }
    return data_outcome_of(DataByteView { bytes: bytes, base: base, length: length, origin: DataByteSourceIdentity {} })
}

# 整数组视图：全量窗口的便捷构造。
micro data_byte_view_of(bytes: [u8]) -> DataByteView {
    return DataByteView { bytes: bytes, base: 0, length: std::collection::array::length(bytes), origin: DataByteSourceIdentity {} }
}

# 字节级顺序读取器：游标语义，全部读取越界时结构化失败。
trait DataByteReader {
    # 当前位置（视图相对字节偏移）。
    micro position(self) -> usize

    # 剩余可读字节数。
    micro remaining(self) -> usize

    # 读单字节。
    micro read_u8(mut self) -> DataOutcome<u8>

    # 按端序读多字节整数。
    micro read_u16(mut self, endian: DataEndian) -> DataOutcome<u16>
    micro read_u32(mut self, endian: DataEndian) -> DataOutcome<u32>
    micro read_u64(mut self, endian: DataEndian) -> DataOutcome<u64>

    # 读 `length` 字节为子视图（不复制，基址随游标推进）。
    micro read_view(mut self, length: usize) -> DataOutcome<DataByteView>

    # 跳过 `length` 字节，返回新位置。
    micro skip(mut self, length: usize) -> DataOutcome<usize>

    # 对齐到 `alignment` 字节边界（相对视图基址），返回新位置。
    micro align(mut self, alignment: usize) -> DataOutcome<usize>
}

# 位级顺序读取器：按位消费字节流（如 DEFLATE 类位流格式的底层）。
trait DataBitReader {
    # 当前位级位置。
    micro bit_position(self) -> DataBitPosition

    # 读单比特（0/1）。
    micro read_bit(mut self) -> DataOutcome<u8>

    # 读 `width` 个连续比特（宽度不超过 64）。剩余位数不足时按包级合同
    # 失败：游标零推进，不产出部分值。
    micro read_bits(mut self, width: usize) -> DataOutcome<u64>
}

# ── 实现 ─────────────────────────────────────────────────────────────

# 字节读取游标：`DataByteReader` 的具体实现。
structure DataByteCursor {
    view: DataByteView
    offset: usize
}

micro data_byte_cursor(view: DataByteView) -> DataByteCursor {
    return DataByteCursor { view: view, offset: 0 }
}

# 越界诊断的统一构造：游标不推进由调用点保证（失败分支不写 self.offset）。
private micro codec_input_exhausted<T>(at: usize) -> DataOutcome<T> {
    let span: Span = new_span(at, at)
    return data_outcome_failed<T>([codec_diagnostic(InputExhausted, span)])
}

imply DataByteCursor: DataByteReader {
    micro position(self) -> usize {
        return self.offset
    }

    micro remaining(self) -> usize {
        if self.offset < self.view.length {
            return self.view.length - self.offset
        }
        return 0
    }

    micro read_u8(mut self) -> DataOutcome<u8> {
        if self.remaining() == 0 {
            return codec_input_exhausted<u8>(self.view.base + self.offset)
        }
        let value: u8 = self.view.bytes⁅self.view.base + self.offset⁆
        self.offset = self.offset + 1
        return data_outcome_of(value)
    }

    micro read_u16(mut self, endian: DataEndian) -> DataOutcome<u16> {
        if self.remaining() < 2 {
            return codec_input_exhausted<u16>(self.view.base + self.offset)
        }
        let first: u16 = self.view.bytes⁅self.view.base + self.offset⁆ as u16
        let second: u16 = self.view.bytes⁅self.view.base + self.offset + 1⁆ as u16
        self.offset = self.offset + 2
        match endian {
            case Little:
                return data_outcome_of(first | (second << 8))
            case Big:
                return data_outcome_of((first << 8) | second)
        }
    }

    micro read_u32(mut self, endian: DataEndian) -> DataOutcome<u32> {
        if self.remaining() < 4 {
            return codec_input_exhausted<u32>(self.view.base + self.offset)
        }
        let b0: u32 = self.view.bytes⁅self.view.base + self.offset⁆ as u32
        let b1: u32 = self.view.bytes⁅self.view.base + self.offset + 1⁆ as u32
        let b2: u32 = self.view.bytes⁅self.view.base + self.offset + 2⁆ as u32
        let b3: u32 = self.view.bytes⁅self.view.base + self.offset + 3⁆ as u32
        self.offset = self.offset + 4
        match endian {
            case Little:
                return data_outcome_of(b0 | (b1 << 8) | (b2 << 16) | (b3 << 24))
            case Big:
                return data_outcome_of((b0 << 24) | (b1 << 16) | (b2 << 8) | b3)
        }
    }

    micro read_u64(mut self, endian: DataEndian) -> DataOutcome<u64> {
        if self.remaining() < 8 {
            return codec_input_exhausted<u64>(self.view.base + self.offset)
        }
        let b0: u64 = self.view.bytes⁅self.view.base + self.offset⁆ as u64
        let b1: u64 = self.view.bytes⁅self.view.base + self.offset + 1⁆ as u64
        let b2: u64 = self.view.bytes⁅self.view.base + self.offset + 2⁆ as u64
        let b3: u64 = self.view.bytes⁅self.view.base + self.offset + 3⁆ as u64
        let b4: u64 = self.view.bytes⁅self.view.base + self.offset + 4⁆ as u64
        let b5: u64 = self.view.bytes⁅self.view.base + self.offset + 5⁆ as u64
        let b6: u64 = self.view.bytes⁅self.view.base + self.offset + 6⁆ as u64
        let b7: u64 = self.view.bytes⁅self.view.base + self.offset + 7⁆ as u64
        self.offset = self.offset + 8
        match endian {
            case Little:
                return data_outcome_of(b0 | (b1 << 8) | (b2 << 16) | (b3 << 24) | (b4 << 32) | (b5 << 40) | (b6 << 48) | (b7 << 56))
            case Big:
                return data_outcome_of((b0 << 56) | (b1 << 48) | (b2 << 40) | (b3 << 32) | (b4 << 24) | (b5 << 16) | (b6 << 8) | b7)
        }
    }

    micro read_view(mut self, length: usize) -> DataOutcome<DataByteView> {
        if self.remaining() < length {
            return codec_input_exhausted<DataByteView>(self.view.base + self.offset)
        }
        let sub: DataByteView = DataByteView { bytes: self.view.bytes, base: self.view.base + self.offset, length: length, origin: self.view.origin }
        self.offset = self.offset + length
        return data_outcome_of(sub)
    }

    micro skip(mut self, length: usize) -> DataOutcome<usize> {
        if self.remaining() < length {
            return codec_input_exhausted<usize>(self.view.base + self.offset)
        }
        self.offset = self.offset + length
        return data_outcome_of(self.offset)
    }

    micro align(mut self, alignment: usize) -> DataOutcome<usize> {
        if alignment == 0 {
            let span: Span = new_span(self.view.base + self.offset, self.view.base + self.offset)
            return data_outcome_failed<usize>([codec_diagnostic(AlignmentZeroWidth, span)])
        }
        let rem: usize = self.offset % alignment
        if rem == 0 {
            return data_outcome_of(self.offset)
        }
        let padding: usize = alignment - rem
        if self.remaining() < padding {
            return codec_input_exhausted<usize>(self.view.base + self.offset)
        }
        self.offset = self.offset + padding
        return data_outcome_of(self.offset)
    }
}

# 位读取游标：`DataBitReader` 的具体实现。
# 无内部缓冲的直读模型：`byte_index` 是下一个未触碰字节，`bit_index` 是当前
# 字节内已消费位数（0..7）；位序决定从字节的哪一端先消费。
structure DataBitCursor {
    view: DataByteView
    byte_index: usize
    bit_index: usize
    order: DataBitOrder
}

micro data_bit_cursor(view: DataByteView, order: DataBitOrder) -> DataBitCursor {
    return DataBitCursor { view: view, byte_index: 0, bit_index: 0, order: order }
}

imply DataBitCursor: DataBitReader {
    micro bit_position(self) -> DataBitPosition {
        return DataBitPosition { byte_offset: self.byte_index, bit_offset: self.bit_index }
    }

    micro read_bit(mut self) -> DataOutcome<u8> {
        if self.byte_index >= self.view.length {
            return codec_input_exhausted<u8>(self.view.base + self.byte_index)
        }
        return data_outcome_of(self.read_available_bit())
    }

}

imply DataBitCursor {
    private micro read_available_bit(mut self) -> u8 {
        let byte: u8 = self.view.bytes⁅self.view.base + self.byte_index⁆
        let bit: u8 = match self.order {
            case LeastSignificantBitFirst:
                (byte >> (self.bit_index as u8)) & (1 as u8)
            case MostSignificantBitFirst:
                (byte >> ((7 - self.bit_index) as u8)) & (1 as u8)
        }
        self.bit_index = self.bit_index + 1
        if self.bit_index == 8 {
            self.bit_index = 0
            self.byte_index = self.byte_index + 1
        }
        return bit
    }

}

imply DataBitCursor: DataBitReader {
    micro read_bits(mut self, width: usize) -> DataOutcome<u64> {
        if width > 64 {
            let span: Span = new_span(self.view.base + self.byte_index, self.view.base + self.byte_index)
            return data_outcome_failed<u64>([codec_diagnostic(ReadBitWidthExceeded, span)])
        }
        # Convert the bounded request to bytes. Converting the remaining
        # frame length to bits can overflow usize.
        let required_bytes: usize = (self.bit_index + width + 7) / 8
        if required_bytes > self.view.length - self.byte_index {
            return codec_input_exhausted<u64>(self.view.base + self.byte_index)
        }
        let mut value: u64 = 0
        let mut consumed: usize = 0
        while consumed < width {
            let bit: u64 = self.read_available_bit() as u64
            match self.order {
                case LeastSignificantBitFirst:
                    value = value | (bit << (consumed as u64))
                case MostSignificantBitFirst:
                    value = (value << 1) | bit
            }
            consumed = consumed + 1
        }
        return data_outcome_of(value)
    }
}

# Completed bytes form an immutable reverse chain so a writer copy can
# append independently without copying or changing its shared prefix.
private class DataWrittenByte {
    value: u8
    previous: Option<DataWrittenByte>
}

structure DataBitWriter {
    _tail: Option<DataWrittenByte>
    _byte_count: usize
    current: u8
    used: usize
    order: DataBitOrder
}

micro data_bit_writer(order: DataBitOrder) -> DataBitWriter {
    let tail: Option<DataWrittenByte> = None
    return DataBitWriter { _tail: tail, _byte_count: 0, current: 0, used: 0, order: order }
}

imply DataBitWriter {
    private micro commit_byte(mut self) -> unit {
        let byte: DataWrittenByte = DataWrittenByte { value: self.current, previous: self._tail }
        self._tail = Some(byte)
        self._byte_count = self._byte_count + 1
        self.current = 0
        self.used = 0
    }
    # 写单比特：原生 u8 位宽直接组装。
    micro write_bit(mut self, bit: u8) -> unit {
        let low: u8 = bit & (1 as u8)
        let placed: u8 = match self.order {
            case LeastSignificantBitFirst:
                self.current | (low << (self.used as u8))
            case MostSignificantBitFirst:
                self.current | (low << ((7 - self.used) as u8))
        }
        self.current = placed
        self.used = self.used + 1
        if self.used == 8 {
            self.commit_byte()
        }
    }

    # 写 `value` 的低 `width` 位（宽度不超过 64）。
    micro write_bits(mut self, value: u64, width: usize) -> DataOutcome<usize> {
        if width > 64 {
            let written: usize = self._byte_count
            let span: Span = new_span(written, written)
            return data_outcome_partial(
                written,
                [codec_diagnostic(WriteBitWidthExceeded, span)]
            )
        }
        let mut index: usize = 0
        while index < width {
            let bit: u8 = match self.order {
                case LeastSignificantBitFirst:
                    ((value >> (index as u64)) & 1) as u8
                case MostSignificantBitFirst:
                    ((value >> ((width - 1 - index) as u64)) & 1) as u8
            }
            self.write_bit(bit)
            index = index + 1
        }
        return data_outcome_of(self._byte_count)
    }

    # 是否处在字节边界。
    micro is_aligned(self) -> bool {
        return self.used == 0
    }

    # 以 0 补齐当前字节，使下一写从字节边界开始。
    micro align_to_byte(mut self) -> unit {
        if self.used > 0 {
            self.commit_byte()
        }
    }

    # 以 0 补齐最后一个部分字节并返回全部字节。
    micro finish(mut self) -> [u8] {
        self.align_to_byte()
        let count: usize = self._byte_count
        let mut bytes: ArrayList<u8> = ArrayList::new(count)
        let mut tail: Option<DataWrittenByte> = self._tail
        let mut index: usize = 0
        while index < count {
            let byte: DataWrittenByte = tail.unwrap()
            bytes.push(byte.value)
            tail = byte.previous
            index = index + 1
        }
        bytes.reverse()
        return bytes.to_array()
    }
}
