namespace std.data.binary.pe;

using std.data.binary.pe;
using std.types.{Fine, Fail};

# 原生 PE32+ 布局与写出合同：节表顺序、导入/导出目录 RVA、rel32 修复与错误闭合。

micro native_pe_u16(bytes: [u8], offset: usize) -> u16 {
    let b0: u16 = bytes⁅offset⁆ as u16
    let b1: u16 = bytes⁅offset + 1⁆ as u16
    return b0 | (b1 << 8)
}

micro native_pe_u32(bytes: [u8], offset: usize) -> u32 {
    let b0: u32 = bytes⁅offset⁆ as u32
    let b1: u32 = bytes⁅offset + 1⁆ as u32
    let b2: u32 = bytes⁅offset + 2⁆ as u32
    let b3: u32 = bytes⁅offset + 3⁆ as u32
    return b0 | (b1 << 8) | (b2 << 16) | (b3 << 24)
}

[test]
micro test_native_pe_import_table_groups_modules() -> unit {
    let table: PeNativeImportTable = pe_native_build_import_table([
        PeNativeImportRequest { dll: "node.exe", function: "napi_get_undefined" },
        PeNativeImportRequest { dll: "kernel32.dll", function: "GetLastError" },
        PeNativeImportRequest { dll: "node.exe", function: "napi_create_string_utf8" }
    ])
    if table.imports.length() != 2 {
        panic("导入模块应按首次出现顺序归组为 2 个")
    }
    if table.imports⁅0⁆.dll != "node.exe" || table.imports⁅0⁆.functions.length() != 2 {
        panic("node.exe 应包含两个函数")
    }
    if table.imports⁅1⁆.dll != "kernel32.dll" {
        panic("第二个模块应为 kernel32.dll")
    }
    if table.slot_offsets.length() != 3 {
        panic("IAT 槽数量应为 3")
    }
    if table.slot_offsets⁅0⁆ >= table.slot_offsets⁅1⁆ || table.slot_offsets⁅1⁆ >= table.slot_offsets⁅2⁆ {
        panic("IAT 槽偏移应递增")
    }
}

[test]
micro test_native_pe_write_dll_with_sections_and_fixup() -> unit {
    let table: PeNativeImportTable = pe_native_build_import_table([
        PeNativeImportRequest { dll: "node.exe", function: "napi_get_undefined" }
    ])
    let image: PeNativeImage = PeNativeImage {
        text: [0xFF, 0x15, 0x00, 0x00, 0x00, 0x00, 0xC3],
        rdata: [104, 105, 0],
        data: [],
        rsrc: [],
        idata: table.bytes,
        imports: table.imports,
        exports: [
            PeNativeExport { name: "napi_register_module_v1", offset: 0 as u32 },
            PeNativeExport { name: "extra_export", offset: 6 as u32 }
        ],
        text_rel32_fixups: [
            PeRel32Fixup { field: 2 as u32, target: table.slot_offsets⁅0⁆ }
        ],
        is_dll: true,
        entry_point: 0 as u32,
        module_name: "probe.dll"
    }
    match pe_write_native_image(image) {
        case Fine(bytes):
            if native_pe_u16(bytes, 0) != 0x5A4D {
                panic("DOS 头魔数不符")
            }
            if native_pe_u32(bytes, 0x3C) != 0x40 {
                panic("e_lfanew 应为 0x40")
            }
            if native_pe_u32(bytes, 0x40) != 0x00004550 {
                panic("PE 签名不符")
            }
            if native_pe_u16(bytes, 0x44) != 0x8664 {
                panic("COFF machine 应为 AMD64")
            }
            if native_pe_u16(bytes, 0x46) != 4 {
                panic("节数量应为 4（.text/.rdata/.idata/.edata）")
            }
            if native_pe_u16(bytes, 0x56) != 0x2022 {
                panic("DLL 标志不符")
            }
            if native_pe_u16(bytes, 0x58) != 0x20B {
                panic("Optional header 魔数应为 PE32+")
            }
            if native_pe_u32(bytes, 0xC8) != 0x4000 as u32 {
                panic("导出目录 RVA 应指向 .edata")
            }
            if native_pe_u32(bytes, 0xD0) != 0x3000 as u32 {
                panic("导入目录 RVA 应指向 .idata")
            }
            # `.text` raw_ptr 为 0x200；rel32 位于 `.text` 偏移 2。
            let expected: u32 = (0x3000 as u32 + table.slot_offsets⁅0⁆) - (0x1000 as u32 + 2 as u32 + 4 as u32)
            if native_pe_u32(bytes, 0x200 + 2) != expected {
                panic("导入槽 rel32 位移不符")
            }
            # `.rdata` 内容应原样落在第二个节。
            if bytes⁅0x400⁆ != 104 || bytes⁅0x401⁆ != 105 || bytes⁅0x402⁆ != 0 {
                panic(".rdata 内容不符")
            }
        case Fail(error):
            panic("合法原生镜像写出不应失败")
    }
}

[test]
micro test_native_pe_rejects_empty_text() -> unit {
    let image: PeNativeImage = PeNativeImage {
        text: [],
        rdata: [],
        data: [],
        rsrc: [],
        idata: [],
        imports: [],
        exports: [],
        text_rel32_fixups: [],
        is_dll: false,
        entry_point: 0 as u32,
        module_name: "probe.exe"
    }
    match pe_write_native_image(image) {
        case Fine(bytes):
            panic("空 .text 必须失败")
        case Fail(error):
            ()
    }
}

[test]
micro test_native_pe_literal_imports_and_resources() -> unit {
    let table: PeNativeImportTable = pe_native_build_import_table([
        PeNativeImportRequest { dll: "HOST.EXE", function: "f" },
        PeNativeImportRequest { dll: "custom", function: "g" }
    ])
    let names: [utf8] = ["HOST.EXE", "custom"]
    let mut i: usize = 0
    while i < names.length() {
        let start: usize = native_pe_u32(table.bytes, i * 20 + 12) as usize
        let expected: [u8] = names⁅i⁆.bytes()
        let mut j: usize = 0
        while j < expected.length() {
            if table.bytes⁅start + j⁆ != expected⁅j⁆ { panic("import name changed") }
            j = j + 1
        }
        if table.bytes⁅start + j⁆ != 0 { panic("unexpected import name suffix") }
        i = i + 1
    }
    let item: PeResourceEntry = PeResourceEntry { type_id: 17, id: 31, language_id: 2052, data: [1, 2, 3] }
    match pe_native_build_resource_section([item, item]) {
        case Fine(_): panic("duplicate resource accepted")
        case Fail(_): ()
    }
    let section: PeResourceSection = pe_native_build_resource_section([item]).unwrap()
    let encoded: [u8] = pe_native_patch_resource_rvas(section, 4096 as u32).unwrap()
    if native_pe_u32(encoded, 64) != 2052 || native_pe_u32(encoded, 68) != 72 || native_pe_u32(encoded, 72) != 4184 {
        panic("invalid language leaf or data address")
    }
    match pe_native_patch_resource_rvas(section, 0xFFFFFFF0 as u32) {
        case Fine(_): panic("resource RVA overflow accepted")
        case Fail(_): ()
    }
}

[test]
micro test_pe_native_layout_checked_and_pe_write_bounds() -> unit {
    let overflowed = pe_native_layout_compute(0xFFFFFFF0 as u32, 0x1000 as u32, 0 as u32, 0 as u32, 0 as u32, 0 as u32)
    if overflowed.is_some() {
        panic("PE layout must reject RVA/file-size u32 overflow")
    }
    let normal = pe_native_layout_compute(3 as u32, 5 as u32, 0 as u32, 0 as u32, 0 as u32, 0 as u32)
    if normal.is_none() {
        panic("small PE layout must succeed")
    }
    let layout: PeNativeLayout = normal.unwrap()
    if !layout.has_rdata || layout.has_data || layout.text.raw_size < 3 {
        panic("PE layout optional section flags and raw_size mismatch")
    }
    if layout.rdata.raw_ptr < layout.text.raw_ptr || layout.file_size <= layout.size_of_headers {
        panic("PE layout section placement must be monotonic and past headers")
    }
}