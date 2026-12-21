namespace std.data.binary.pe;

using std.data.binary.pe;

using std.collection::{ArrayList};

# PE 资源节（.rsrc）装配：单类型 RT_RCDATA、单语言（0）的标准三层资源目录。
# 目录结构：根目录 → 类型目录(RT_RCDATA=10) → ID 目录(每个资源 ID) → 语言目录 → 数据条目。
# 数据条目的 OffsetToData 在镜像写出阶段按资源节 RVA 回填。

structure PeResourceEntry {
    id: u32
    data: [u8]
}

structure PeResourceSection {
    bytes: [u8]
    data_entry_offsets: [u32]
}

micro pe_native_build_resource_section(entries: [PeResourceEntry]) -> PeResourceSection {
    let count: usize = entries.length()
    let mut data_entry_offsets: ArrayList<u32> = ArrayList::new(count)
    if count == 0 {
        return PeResourceSection { bytes: [], data_entry_offsets: [] }
    }
    let type_dir_offset: usize = 24
    let id_dir_base: usize = type_dir_offset + 16 + count * 8
    let data_entry_base: usize = id_dir_base + count * 24
    let mut writer: PeByteWriter = pe_byte_writer()
    # 根目录（16 字节）+ RT_RCDATA 项（8 字节）。
    writer.push_u32_le(0 as u32)
    writer.push_u32_le(0 as u32)
    writer.push_u16_le(0 as u16)
    writer.push_u16_le(0 as u16)
    writer.push_u16_le(0 as u16)
    writer.push_u16_le(1 as u16)
    writer.push_u32_le(10 as u32)
    writer.push_u32_le((0x80000000 as u32) | (type_dir_offset as u32))
    # 类型目录（16 字节）+ count 个 ID 项。
    writer.push_u32_le(0 as u32)
    writer.push_u32_le(0 as u32)
    writer.push_u16_le(0 as u16)
    writer.push_u16_le(0 as u16)
    writer.push_u16_le(0 as u16)
    writer.push_u16_le(count as u16)
    let mut index: usize = 0
    while index < count {
        writer.push_u32_le(entries⁅index⁆.id)
        writer.push_u32_le((0x80000000 as u32) | ((id_dir_base + index * 24) as u32))
        index = index + 1
    }
    # 每个 ID 的语言目录（16 字节）+ 语言 0 项（8 字节）。
    index = 0
    while index < count {
        writer.push_u32_le(0 as u32)
        writer.push_u32_le(0 as u32)
        writer.push_u16_le(0 as u16)
        writer.push_u16_le(0 as u16)
        writer.push_u16_le(0 as u16)
        writer.push_u16_le(1 as u16)
        writer.push_u32_le(0 as u32)
        writer.push_u32_le((0x80000000 as u32) | ((data_entry_base + index * 16) as u32))
        index = index + 1
    }
    # 数据条目（16 字节）：OffsetToData 先置 0，写出时回填。
    index = 0
    while index < count {
        data_entry_offsets.push((data_entry_base + index * 16) as u32)
        writer.push_u32_le(0 as u32)
        writer.push_u32_le(entries⁅index⁆.data.length() as u32)
        writer.push_u32_le(0 as u32)
        writer.push_u32_le(0 as u32)
        index = index + 1
    }
    # 资源载荷按条目顺序紧随数据条目区。
    index = 0
    while index < count {
        let data: [u8] = entries⁅index⁆.data
        let mut byte_index: usize = 0
        while byte_index < data.length() {
            writer.push_u8(data⁅byte_index⁆)
            byte_index = byte_index + 1
        }
        index = index + 1
    }
    return PeResourceSection {
        bytes: writer.finish(),
        data_entry_offsets: data_entry_offsets.to_array()
    }
}

# 回填每个数据条目的 OffsetToData = 资源节 RVA + 载荷节内偏移。
micro pe_native_patch_resource_rvas(bytes: [u8], rsrc_rva: u32, entries: [PeResourceEntry]) -> [u8] {
    let count: usize = entries.length()
    if count == 0 {
        return bytes
    }
    let id_dir_base: usize = 24 + 16 + count * 8
    let data_entry_base: usize = id_dir_base + count * 24
    let mut payload_offset: usize = data_entry_base + count * 16
    let mut writer: PeByteWriter = pe_byte_writer()
    writer.push_bytes(bytes)
    let mut index: usize = 0
    while index < count {
        writer.patch_u32_le(data_entry_base + index * 16, rsrc_rva + (payload_offset as u32))
        payload_offset = payload_offset + entries⁅index⁆.data.length()
        index = index + 1
    }
    return writer.finish()
}
