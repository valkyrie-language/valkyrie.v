namespace std.data.binary.pe;

using std.data.binary.pe;

using std.collection::{ArrayList};
class PeByteWriter {
    bytes: ArrayList<u8>
}

imply PeByteWriter {
    micro position(self) -> usize {
        return self.bytes.length()
    }

    micro push_u8(mut self, value: u8) -> unit {
        self.bytes.push(value)
    }

    micro push_u16_le(mut self, value: u16) -> unit {
        self.bytes.push((value & 255 as u16) as u8)
        self.bytes.push(((value >> 8) & 255 as u16) as u8)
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

    micro read_u32_le(self, offset: usize) -> u32 {
        let b0: u32 = self.bytes⁅offset⁆ as u32
        let b1: u32 = self.bytes⁅offset + 1⁆ as u32
        let b2: u32 = self.bytes⁅offset + 2⁆ as u32
        let b3: u32 = self.bytes⁅offset + 3⁆ as u32
        return b0 | (b1 << 8) | (b2 << 16) | (b3 << 24)
    }

    micro read_u64_le(self, offset: usize) -> u64 {
        let low: u64 = self.read_u32_le(offset) as u64
        let high: u64 = self.read_u32_le(offset + 4) as u64
        return low | (high << 32)
    }

    micro patch_u16_le(mut self, offset: usize, value: u16) -> unit {
        self.bytes⁅offset⁆ = (value & 255 as u16) as u8
        self.bytes⁅offset + 1⁆ = ((value >> 8) & 255 as u16) as u8
    }

    micro patch_u32_le(mut self, offset: usize, value: u32) -> unit {
        self.bytes⁅offset⁆ = (value & 255 as u32) as u8
        self.bytes⁅offset + 1⁆ = ((value >> 8) & 255 as u32) as u8
        self.bytes⁅offset + 2⁆ = ((value >> 16) & 255 as u32) as u8
        self.bytes⁅offset + 3⁆ = ((value >> 24) & 255 as u32) as u8
    }

    micro patch_u64_le(mut self, offset: usize, value: u64) -> unit {
        self.patch_u32_le(offset, (value & 0xFFFFFFFF as u64) as u32)
        self.patch_u32_le(offset + 4, ((value >> 32) & 0xFFFFFFFF as u64) as u32)
    }

    micro finish(self) -> [u8] {
        return self.bytes.to_array()
    }
}

micro pe_byte_writer() -> PeByteWriter {
    return PeByteWriter { bytes: ArrayList::new(0) }
}



# std.data.binary.pe — PE32+ DLL 容器写出（V 侧原生后端的第一块）。
# 只拥有容器布局：DOS/COFF/Optional 头、节表、导出表、导入表与节数据落盘。
# 指令编码与 MIR 降低由上层拥有；本模块不读取源码、不猜测目标，也不调用宿主工具。

structure PeImportModule {
    library: utf8
    symbols: [utf8]
}

structure PeExportSymbol {
    name: utf8
    rva_offset: u32
}

structure PeDllImage {
    bytes: [u8]
}

structure PeImportSection {
    bytes: [u8]
    directory_offset: u32
    directory_size: u32
}

structure PeExportSection {
    bytes: [u8]
}

micro pe_align_up(value: usize, alignment: usize) -> usize {
    if alignment == 0 {
        return value
    }
    let remainder: usize = value % alignment
    if remainder == 0 {
        return value
    }
    return value + (alignment - remainder)
}

micro pe_write_text_bytes(mut writer: PeByteWriter, text: utf8) -> unit {
    let repr: [u8] = text.bytes()
    let mut index: usize = 0
    while index < repr.length() {
        writer.push_u8(repr⁅index⁆)
        index = index + 1
    }
}

micro pe_write_nul_string(mut writer: PeByteWriter, text: utf8) -> unit {
    pe_write_text_bytes(writer, text)
    writer.push_u8(0 as u8)
}

micro pe_build_idata(imports: [PeImportModule], section_rva: u32) -> PeImportSection {
    let mut writer: PeByteWriter = pe_byte_writer()
    let module_count: usize = imports.length()
    let mut ilt_offsets: ArrayList<u32> = ArrayList::new(module_count)
    let mut iat_offsets: ArrayList<u32> = ArrayList::new(module_count)
    let mut name_offsets: ArrayList<u32> = ArrayList::new(module_count)
    let mut module_index: usize = 0
    while module_index < module_count {
        let module: PeImportModule = imports⁅module_index⁆
        let symbol_count: usize = module.symbols.length()
        let mut symbol_offsets: ArrayList<u32> = ArrayList::new(symbol_count)
        let mut symbol_index: usize = 0
        while symbol_index < symbol_count {
            let symbol: utf8 = module.symbols⁅symbol_index⁆
            symbol_offsets.push(writer.position() as u32)
            writer.push_u16_le(0 as u16)
            pe_write_nul_string(writer, symbol)
            if writer.position() % 2 != 0 {
                writer.push_u8(0 as u8)
            }
            symbol_index = symbol_index + 1
        }
        ilt_offsets.push(writer.position() as u32)
        let mut entry_index: usize = 0
        while entry_index < symbol_count {
            let entry_rva: u32 = section_rva + symbol_offsets⁅entry_index⁆
            writer.push_u64_le(entry_rva as u64)
            entry_index = entry_index + 1
        }
        writer.push_u64_le(0 as u64)
        iat_offsets.push(writer.position() as u32)
        entry_index = 0
        while entry_index < symbol_count {
            let entry_rva: u32 = section_rva + symbol_offsets⁅entry_index⁆
            writer.push_u64_le(entry_rva as u64)
            entry_index = entry_index + 1
        }
        writer.push_u64_le(0 as u64)
        name_offsets.push(writer.position() as u32)
        pe_write_nul_string(writer, module.library)
        if writer.position() % 2 != 0 {
            writer.push_u8(0 as u8)
        }
        module_index = module_index + 1
    }
    let directory_offset: u32 = writer.position() as u32
    let mut descriptor_index: usize = 0
    while descriptor_index < module_count {
        writer.push_u32_le(section_rva + ilt_offsets⁅descriptor_index⁆)
        writer.push_u32_le(0 as u32)
        writer.push_u32_le(0 as u32)
        writer.push_u32_le(section_rva + name_offsets⁅descriptor_index⁆)
        writer.push_u32_le(section_rva + iat_offsets⁅descriptor_index⁆)
        descriptor_index = descriptor_index + 1
    }
    writer.push_u32_le(0 as u32)
    writer.push_u32_le(0 as u32)
    writer.push_u32_le(0 as u32)
    writer.push_u32_le(0 as u32)
    writer.push_u32_le(0 as u32)
    let directory_size: u32 = ((module_count + 1) * 20) as u32
    let bytes: [u8] = writer.finish()
    return PeImportSection {
        bytes: bytes,
        directory_offset: directory_offset,
        directory_size: directory_size
    }
}

micro pe_build_edata(dll_name: utf8, exports: [PeExportSymbol], section_rva: u32, text_rva: u32) -> PeExportSection {
    let mut writer: PeByteWriter = pe_byte_writer()
    let count: usize = exports.length()
    let functions_offset: u32 = 40 as u32
    let names_offset: u32 = (40 + count * 4) as u32
    let ordinals_offset: u32 = (40 + count * 8) as u32
    let strings_offset: u32 = (40 + count * 10) as u32
    let mut name_offsets: ArrayList<u32> = ArrayList::new(count)
    let mut cursor: u32 = strings_offset
    let mut index: usize = 0
    while index < count {
        let name: utf8 = exports⁅index⁆.name
        name_offsets.push(cursor)
        cursor = cursor + (name.byte_length() as u32) + (1 as u32)
        index = index + 1
    }
    let dll_name_offset: u32 = cursor
    writer.push_u32_le(0 as u32)
    writer.push_u32_le(0 as u32)
    writer.push_u16_le(0 as u16)
    writer.push_u16_le(0 as u16)
    writer.push_u32_le(section_rva + dll_name_offset)
    writer.push_u32_le(1 as u32)
    writer.push_u32_le(count as u32)
    writer.push_u32_le(count as u32)
    writer.push_u32_le(section_rva + functions_offset)
    writer.push_u32_le(section_rva + names_offset)
    writer.push_u32_le(section_rva + ordinals_offset)
    index = 0
    while index < count {
        writer.push_u32_le(text_rva + exports⁅index⁆.rva_offset)
        index = index + 1
    }
    index = 0
    while index < count {
        writer.push_u32_le(section_rva + name_offsets⁅index⁆)
        index = index + 1
    }
    index = 0
    while index < count {
        writer.push_u16_le(index as u16)
        index = index + 1
    }
    index = 0
    while index < count {
        pe_write_nul_string(writer, exports⁅index⁆.name)
        index = index + 1
    }
    pe_write_nul_string(writer, dll_name)
    let bytes: [u8] = writer.finish()
    return PeExportSection { bytes: bytes }
}

micro pe_write_section_header(
    mut writer: PeByteWriter,
    name: utf8,
    virtual_size: u32,
    virtual_address: u32,
    raw_size: u32,
    raw_pointer: u32,
    characteristics: u32
) -> unit {
    pe_write_text_bytes(writer, name)
    let mut pad: usize = 8 - name.byte_length()
    while pad > 0 {
        writer.push_u8(0 as u8)
        pad = pad - 1
    }
    writer.push_u32_le(virtual_size)
    writer.push_u32_le(virtual_address)
    writer.push_u32_le(raw_size)
    writer.push_u32_le(raw_pointer)
    writer.push_u32_le(0 as u32)
    writer.push_u32_le(0 as u32)
    writer.push_u16_le(0 as u16)
    writer.push_u16_le(0 as u16)
    writer.push_u32_le(characteristics)
}

micro pe_pad_to(mut writer: PeByteWriter, target: usize) -> unit {
    while writer.position() < target {
        writer.push_u8(0 as u8)
    }
}

micro pe_write_node_dll(
    dll_name: utf8,
    text: [u8],
    imports: [PeImportModule],
    exports: [PeExportSymbol]
) -> PeDllImage {
    let file_alignment: usize = 0x200
    let section_alignment: usize = 0x1000
    let headers_size: usize = 0x400
    let text_virtual_size: usize = if text.length() == 0 { 1 } else { text.length() }
    let text_raw_size: usize = pe_align_up(text_virtual_size, file_alignment)
    let text_rva: u32 = section_alignment as u32
    let idata_rva: u32 = text_rva + (pe_align_up(text_virtual_size, section_alignment) as u32)
    let import_section: PeImportSection = pe_build_idata(imports, idata_rva)
    let idata_size: usize = import_section.bytes.length()
    let idata_virtual_size: usize = if idata_size == 0 { 1 } else { idata_size }
    let idata_raw_size: usize = pe_align_up(idata_virtual_size, file_alignment)
    let edata_rva: u32 = idata_rva + (pe_align_up(idata_virtual_size, section_alignment) as u32)
    let export_section: PeExportSection = pe_build_edata(dll_name, exports, edata_rva, text_rva)
    let edata_size: usize = export_section.bytes.length()
    let edata_virtual_size: usize = if edata_size == 0 { 1 } else { edata_size }
    let edata_raw_size: usize = pe_align_up(edata_virtual_size, file_alignment)
    let text_raw_pointer: u32 = headers_size as u32
    let idata_raw_pointer: u32 = text_raw_pointer + (text_raw_size as u32)
    let edata_raw_pointer: u32 = idata_raw_pointer + (idata_raw_size as u32)
    let image_size: u32 = (pe_align_up((edata_rva as usize) + edata_virtual_size, section_alignment)) as u32
    let initialized_data_size: u32 = (idata_raw_size + edata_raw_size) as u32

    let mut writer: PeByteWriter = pe_byte_writer()
    writer.push_u8(77 as u8)
    writer.push_u8(90 as u8)
    let mut dos_index: usize = 2
    while dos_index < 0x3C {
        writer.push_u8(0 as u8)
        dos_index = dos_index + 1
    }
    writer.push_u32_le(0x40 as u32)
    writer.push_u8(80 as u8)
    writer.push_u8(69 as u8)
    writer.push_u8(0 as u8)
    writer.push_u8(0 as u8)
    writer.push_u16_le(0x8664 as u16)
    writer.push_u16_le(3 as u16)
    writer.push_u32_le(0 as u32)
    writer.push_u32_le(0 as u32)
    writer.push_u32_le(0 as u32)
    writer.push_u16_le(240 as u16)
    writer.push_u16_le(0x2022 as u16)

    writer.push_u16_le(0x20B as u16)
    writer.push_u8(14 as u8)
    writer.push_u8(0 as u8)
    writer.push_u32_le(text_raw_size as u32)
    writer.push_u32_le(initialized_data_size)
    writer.push_u32_le(0 as u32)
    writer.push_u32_le(0 as u32)
    writer.push_u32_le(text_rva)
    writer.push_u64_le(0x180000000 as u64)
    writer.push_u32_le(section_alignment as u32)
    writer.push_u32_le(file_alignment as u32)
    writer.push_u16_le(6 as u16)
    writer.push_u16_le(0 as u16)
    writer.push_u16_le(0 as u16)
    writer.push_u16_le(0 as u16)
    writer.push_u16_le(6 as u16)
    writer.push_u16_le(0 as u16)
    writer.push_u32_le(0 as u32)
    writer.push_u32_le(image_size)
    writer.push_u32_le(headers_size as u32)
    writer.push_u32_le(0 as u32)
    writer.push_u16_le(3 as u16)
    writer.push_u16_le(0 as u16)
    writer.push_u64_le(0x100000 as u64)
    writer.push_u64_le(0x1000 as u64)
    writer.push_u64_le(0x100000 as u64)
    writer.push_u64_le(0x1000 as u64)
    writer.push_u32_le(0 as u32)
    writer.push_u32_le(16 as u32)

    # Data directories: export (0), import (1), IAT (12)
    writer.push_u32_le(edata_rva)
    writer.push_u32_le(40 as u32)
    writer.push_u32_le(idata_rva + import_section.directory_offset)
    writer.push_u32_le(import_section.directory_size)
    let mut directory_index: usize = 2
    while directory_index < 12 {
        writer.push_u32_le(0 as u32)
        writer.push_u32_le(0 as u32)
        directory_index = directory_index + 1
    }
    writer.push_u32_le(0 as u32)
    writer.push_u32_le(0 as u32)
    writer.push_u32_le(0 as u32)
    writer.push_u32_le(0 as u32)
    writer.push_u32_le(0 as u32)
    writer.push_u32_le(0 as u32)
    writer.push_u32_le(0 as u32)
    writer.push_u32_le(0 as u32)

    pe_write_section_header(
        writer,
        ".text",
        text_virtual_size as u32,
        text_rva,
        text_raw_size as u32,
        text_raw_pointer,
        0x60000020 as u32
    )
    pe_write_section_header(
        writer,
        ".idata",
        idata_virtual_size as u32,
        idata_rva,
        idata_raw_size as u32,
        idata_raw_pointer,
        0xC0000040 as u32
    )
    pe_write_section_header(
        writer,
        ".edata",
        edata_virtual_size as u32,
        edata_rva,
        edata_raw_size as u32,
        edata_raw_pointer,
        0x40000040 as u32
    )

    pe_pad_to(writer, headers_size)
    writer.push_bytes(text)
    pe_pad_to(writer, headers_size + text_raw_size)
    writer.push_bytes(import_section.bytes)
    pe_pad_to(writer, headers_size + text_raw_size + idata_raw_size)
    writer.push_bytes(export_section.bytes)
    pe_pad_to(writer, headers_size + text_raw_size + idata_raw_size + edata_raw_size)
    let bytes: [u8] = writer.finish()
    return PeDllImage { bytes: bytes }
}


