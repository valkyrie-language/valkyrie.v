namespace std.data.binary;

using std.data.binary;
using std.collection.{ArrayList};
using std.types::{Result, Fine, Fail, Option, Some, None};

# std.data.binary 公共布局设施：字节缓冲、地址标签索引、片段身份、槽位、受检偏移与回填凭证。
# 本层不知道指令、节名、容器格式或符号；格式库与机器发射层共用同一套布局身份。
# 标签按身份排序保存，查找走二分索引；重复标签在登记时即拒绝，不在查找时容忍。

structure LabelId {
    value: u32
}

micro data_label_id(value: u32) -> LabelId {
    return LabelId { value: value }
}

structure DataLabel {
    id: LabelId
    offset: u32
}

micro data_label_id_eq(left: LabelId, right: LabelId) -> bool {
    return left.value == right.value
}

# 二分查找：返回槽位序号；未命中返回 None。标签数组必须按 id.value 升序。
private micro data_label_binary_search(labels: [DataLabel], id: LabelId) -> Option<usize> {
    let mut lo: usize = 0
    let mut hi: usize = labels.length()
    while lo < hi {
        let mid: usize = lo + (hi - lo) / 2
        let mid_id: u32 = labels⁅mid⁆.id.value
        if mid_id == id.value {
            return Some(mid)
        }
        if mid_id < id.value {
            lo = mid + 1
        } else {
            hi = mid
        }
    }
    return None
}

# 按结构化标签身份查偏移；缺失返回 None，不用负偏移或零偏移作哨兵。
micro data_label_offset(labels: [DataLabel], id: LabelId) -> Option<u32> {
    match data_label_binary_search(labels, id) {
        case Some(index):
            return Some(labels⁅index⁆.offset)
        case None:
            return None
    }
}

micro data_label_exists(labels: [DataLabel], id: LabelId) -> bool {
    match data_label_offset(labels, id) {
        case Some(_):
            return true
        case None:
            return false
    }
}

micro data_label_list_has(labels: ArrayList<DataLabel>, id: LabelId) -> bool {
    match data_label_binary_search(labels.to_array(), id) {
        case Some(_):
            return true
        case None:
            return false
    }
}

# 已排序数组：仅相邻身份可能重复；扫描相邻对即可判定唯一性。
micro data_labels_unique(labels: [DataLabel]) -> bool {
    if labels.length() <= 1 {
        return true
    }
    let mut index: usize = 1
    while index < labels.length() {
        if labels⁅index⁆.id.value == labels⁅index - 1⁆.id.value {
            return false
        }
        index = index + 1
    }
    return true
}

# 定义新标签；重复定义结构化失败。插入保持按身份升序，供二分查找。
micro data_define_label(mut labels: ArrayList<DataLabel>, id: LabelId, offset: u32) -> Result<usize, utf8> {
    let snapshot: [DataLabel] = labels.to_array()
    match data_label_binary_search(snapshot, id) {
        case Some(_):
            return Fail("重复定义布局标签")
        case None: ()
    }
    let mut lo: usize = 0
    let mut hi: usize = snapshot.length()
    while lo < hi {
        let mid: usize = lo + (hi - lo) / 2
        if snapshot⁅mid⁆.id.value < id.value {
            lo = mid + 1
        } else {
            hi = mid
        }
    }
    labels.insert(lo + 1, DataLabel { id: id, offset: offset })
    return Fine(lo)
}

# 覆盖写入/追加数据标签的偏移；已存在则原位更新，不存在则按序插入。
micro data_set_label(mut labels: ArrayList<DataLabel>, id: LabelId, offset: u32) -> unit {
    let snapshot: [DataLabel] = labels.to_array()
    match data_label_binary_search(snapshot, id) {
        case Some(index):
            labels⁅index⁆ = DataLabel { id: id, offset: offset }
            return
        case None: ()
    }
    let mut lo: usize = 0
    let mut hi: usize = snapshot.length()
    while lo < hi {
        let mid: usize = lo + (hi - lo) / 2
        if snapshot⁅mid⁆.id.value < id.value {
            lo = mid + 1
        } else {
            hi = mid
        }
    }
    labels.insert(lo + 1, DataLabel { id: id, offset: offset })
}

# 对齐填充字节数：对齐宽度为 0 由调用方判为非法；返回 None 表示已在边界。
micro data_align_padding(position: usize, alignment: usize) -> Option<usize> {
    if alignment == 0 {
        return None
    }
    let rem: usize = position % alignment
    if rem == 0 {
        return Some(0)
    }
    return Some(alignment - rem)
}

# 回填凭证：绑定实际 writer 身份、构建代数、片段身份、槽位、槽宽与预留编码端序。
# 凭证只在所属 writer 实例及代数内有效；回填时逐字段核对，跨实例、跨代、错片段、错槽、错宽、错端序、越界均拒绝。
class DataPatchWriterIdentity {
}

imply DataPatchWriterIdentity: std::operator::Equal {
    infix `==`(self, other: Self): bool {
        return std::operator::reference_equal(self, other)
    }

    infix `!=`(self, other: Self): bool {
        return !(self == other)
    }
}

structure DataPatchVoucher {
    owner: DataPatchWriterIdentity
    fragment: u32
    slot: u32
    offset: usize
    width: usize
    generation: u64
    endian: DataEndian
}

class DataByteBuffer {
    bytes: ArrayList<u8>
}

micro data_byte_buffer() -> DataByteBuffer {
    return DataByteBuffer { bytes: ArrayList::new(0) }
}

imply DataByteBuffer {
    micro push_u8(mut self, value: u8) -> unit {
        self.bytes.push(value)
    }

    micro push_u32_le(mut self, value: u32) -> unit {
        self.bytes.push((value & 255 as u32) as u8)
        self.bytes.push(((value >> 8) & 255 as u32) as u8)
        self.bytes.push(((value >> 16) & 255 as u32) as u8)
        self.bytes.push(((value >> 24) & 255 as u32) as u8)
    }

    micro push_u64_le(mut self, value: u64) -> unit {
        self.bytes.push((value & 255 as u64) as u8)
        self.bytes.push(((value >> 8) & 255 as u64) as u8)
        self.bytes.push(((value >> 16) & 255 as u64) as u8)
        self.bytes.push(((value >> 24) & 255 as u64) as u8)
        self.bytes.push(((value >> 32) & 255 as u64) as u8)
        self.bytes.push(((value >> 40) & 255 as u64) as u8)
        self.bytes.push(((value >> 48) & 255 as u64) as u8)
        self.bytes.push(((value >> 56) & 255 as u64) as u8)
    }

    micro push_bytes(mut self, bytes: [u8]) -> unit {
        let mut index: usize = 0
        while index < bytes.length() {
            self.bytes.push(bytes⁅index⁆)
            index = index + 1
        }
    }

    micro overwrite_u32_le(mut self, offset: usize, value: u32) -> Result<unit, utf8> {
        if offset + 4 > self.bytes.length() {
            return Fail("布局回填越过已写字节边界")
        }
        self.bytes⁅offset⁆ = (value & 255 as u32) as u8
        self.bytes⁅offset + 1⁆ = ((value >> 8) & 255 as u32) as u8
        self.bytes⁅offset + 2⁆ = ((value >> 16) & 255 as u32) as u8
        self.bytes⁅offset + 3⁆ = ((value >> 24) & 255 as u32) as u8
        return Fine(())
    }

    micro position(self) -> usize {
        return self.bytes.length()
    }

    micro finish(self) -> [u8] {
        return self.bytes.to_array()
    }
}
