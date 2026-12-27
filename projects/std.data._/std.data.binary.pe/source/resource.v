namespace std.data.binary.pe;

using std.data.binary.pe;

using std.collection::{ArrayList};

using std.types.{Result, Fine, Fail};

# 单类型的有序编号资源。每个编号的语言由调用方指定。
structure PeResourceEntry {
    type_id: u16
    id: u16
    language_id: u16
    data: [u8]
}

structure PeResourceFixup {
    field: u32
    payload: u32
}

structure PeResourceSection {
    bytes: [u8]
    fixups: [PeResourceFixup]
}

micro pe_native_build_resource_section(entries: [PeResourceEntry]) -> Result<PeResourceSection, utf8> {
    let count: usize = entries.length()
    if count == 0 {
        return Fine(PeResourceSection { bytes: [], fixups: [] })
    }
    if count > 65535 { return Fail("PE resource directory exceeds its 16-bit count") }
    let mut fixups: ArrayList<PeResourceFixup> = ArrayList::new(count)
    let mut check: usize = 1
    while check < count {
        if entries⁅check⁆.type_id != entries⁅0⁆.type_id {
            return Fail("PE resource section requires a single resource type")
        }
        if entries⁅check⁆.id <= entries⁅check - 1⁆.id {
            return Fail("PE resource identifiers must be distinct and ordered")
        }
        check = check + 1
    }
    let type_dir_offset: usize = 24
    let id_dir_base: usize = type_dir_offset + 16 + count * 8
    let data_entry_base: usize = id_dir_base + count * 24
    let mut writer: PeByteWriter = pe_byte_writer()
    # 根目录（16 字节）+ 类型项（8 字节）。
    writer.push_u32_le(0 as u32)
    writer.push_u32_le(0 as u32)
    writer.push_u16_le(0 as u16)
    writer.push_u16_le(0 as u16)
    writer.push_u16_le(0 as u16)
    writer.push_u16_le(1 as u16)
    writer.push_u32_le(entries⁅0⁆.type_id as u32)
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
        writer.push_u32_le(entries⁅index⁆.id as u32)
        writer.push_u32_le((0x80000000 as u32) | ((id_dir_base + index * 24) as u32))
        index = index + 1
    }
    # 每个 ID 的语言目录（16 字节）+ 语言项（8 字节）。
    index = 0
    while index < count {
        writer.push_u32_le(0 as u32)
        writer.push_u32_le(0 as u32)
        writer.push_u16_le(0 as u16)
        writer.push_u16_le(0 as u16)
        writer.push_u16_le(0 as u16)
        writer.push_u16_le(1 as u16)
        writer.push_u32_le(entries⁅index⁆.language_id as u32)
        writer.push_u32_le((data_entry_base + index * 16) as u32)
        index = index + 1
    }
    # 数据条目（16 字节）：OffsetToData 先置 0，写出时回填。
    index = 0
    while index < count {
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
        pe_pad_to(writer, ((writer.position() + 3) / 4) * 4)
        if writer.position() + data.length() > 4294967295 as usize {
            return Fail("PE resource payload exceeds RVA range")
        }
        fixups.push(PeResourceFixup { field: (data_entry_base + index * 16) as u32, payload: writer.position() as u32 })
        let mut byte_index: usize = 0
        while byte_index < data.length() {
            writer.push_u8(data⁅byte_index⁆)
            byte_index = byte_index + 1
        }
        index = index + 1
    }
    return Fine(PeResourceSection {
        bytes: writer.finish(),
        fixups: fixups.to_array()
    })
}

# 回填每个数据条目的 OffsetToData = 资源节 RVA + 载荷节内偏移。
micro pe_native_patch_resource_rvas(section: PeResourceSection, rsrc_rva: u32) -> Result<[u8], utf8> {
    if (rsrc_rva as u64) + (section.bytes.length() as u64) > 4294967296 as u64 {
        return Fail("PE resource section exceeds RVA range")
    }
    let mut writer: PeByteWriter = pe_byte_writer()
    writer.push_bytes(section.bytes)
    let mut index: usize = 0
    while index < section.fixups.length() {
        let fixup: PeResourceFixup = section.fixups⁅index⁆
        if (fixup.field as u64) + 4 > section.bytes.length() as u64 || fixup.payload as usize > section.bytes.length() {
            return Fail("invalid PE resource fixup")
        }
        let address: u64 = (rsrc_rva as u64) + (fixup.payload as u64)
        if address > 4294967295 as u64 { return Fail("PE resource address exceeds RVA range") }
        writer.patch_u32_le(fixup.field as usize, address as u32)
        index = index + 1
    }
    return Fine(writer.finish())
}
