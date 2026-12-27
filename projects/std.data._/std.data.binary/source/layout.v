namespace std.data.binary;

using std.collection.{ArrayList};
using std.types.{Option, Some, None, Result};

# std.data.binary 公共布局设施：字节缓冲、地址标签与受检回填。
# 本层不知道指令、节名或容器格式；指令格式库与机器发射层共用同一套布局身份。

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

# 按结构化标签身份查偏移；缺失返回 None，不用负偏移或零偏移作哨兵。
micro data_label_offset(labels: [DataLabel], id: LabelId) -> Option<u32> {
    let mut index: usize = 0
    while index < labels.length() {
        if data_label_id_eq(labels⁅index⁆.id, id) {
            return Some(labels⁅index⁆.offset)
        }
        index = index + 1
    }
    return None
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
    let mut index: usize = 0
    while index < labels.length() {
        if data_label_id_eq(labels⁅index⁆.id, id) {
            return true
        }
        index = index + 1
    }
    return false
}

micro data_labels_unique(labels: [DataLabel]) -> bool {
    let mut left: usize = 0
    while left < labels.length() {
        let mut right: usize = left + 1
        while right < labels.length() {
            if data_label_id_eq(labels⁅left⁆.id, labels⁅right⁆.id) {
                return false
            }
            right = right + 1
        }
        left = left + 1
    }
    return true
}

# 定义新标签；重复定义结构化失败。
micro data_define_label(mut labels: ArrayList<DataLabel>, id: LabelId, offset: u32) -> Result<usize, utf8> {
    if data_label_list_has(labels, id) {
        return Fail("重复定义布局标签")
    }
    labels.push(DataLabel { id: id, offset: offset })
    return Fine(labels.length() - 1)
}

# 覆盖写入/追加数据标签的偏移；用于数据段布局登记。
micro data_set_label(mut labels: ArrayList<DataLabel>, id: LabelId, offset: u32) -> unit {
    let mut index: usize = 0
    while index < labels.length() {
        if data_label_id_eq(labels⁅index⁆.id, id) {
            labels⁅index⁆ = DataLabel { id: id, offset: offset }
            return
        }
        index = index + 1
    }
    labels.push(DataLabel { id: id, offset: offset })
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