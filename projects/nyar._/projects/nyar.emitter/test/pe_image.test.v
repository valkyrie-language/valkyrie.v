namespace nyar.emitter.native.link;

using std.data.binary.x64;
using std.data.binary.pe;
using std.collection.{ArrayList};

[test]
micro test_native_pe_artifact_valid_checks_dos_and_pe_signatures() -> unit {
    let mut list: ArrayList<u8> = ArrayList::new(68)
    let mut index: usize = 0
    while index < 68 {
        list.push(0 as u8)
        index = index + 1
    }
    let mut bytes: [u8] = list.to_array()
    bytes⁅0⁆ = 77 as u8
    bytes⁅1⁆ = 90 as u8
    bytes⁅60⁆ = 64 as u8
    bytes⁅64⁆ = 80 as u8
    bytes⁅65⁆ = 69 as u8
    if !native_pe_artifact_valid(bytes) {
        panic("合法 PE 签名必须通过制品校验")
    }
    bytes⁅64⁆ = 0 as u8
    if native_pe_artifact_valid(bytes) {
        panic("缺失 PE 签名的制品必须被拒绝")
    }
}

[test]
micro test_emitter_pe_rejects_absolute_code_pointer_in_dll() -> unit {
    let mut builder: EmitterPeImageBuilder = EmitterPeImageBuilder::new()
    let callback: LabelId = label_id(1 as u32)
    let slot: LabelId = label_id(2 as u32)
    builder.push(Label { id: callback })
    builder.push(Ret)
    builder.add_rdata_text_ptr(slot, callback)
    match builder.build_dll("callback.dll", []) {
        case Fine(bytes):
            panic("DLL 不得发射无法重定位的绝对代码地址")
        case Fail(error):
            if !error.contains("基址重定位") {
                panic("拒绝应指出缺失的基址重定位")
            }
    }
}

# 原生 PE 装配合同：指令编码 + `.rdata` + 导入槽/导出符号接线为可执行文件或 DLL。

micro emitter_pe_u16(bytes: [u8], offset: usize) -> u16 {
    let b0: u16 = bytes⁅offset⁆ as u16
    let b1: u16 = bytes⁅offset + 1⁆ as u16
    return b0 | (b1 << 8)
}

micro emitter_pe_u32(bytes: [u8], offset: usize) -> u32 {
    let b0: u32 = bytes⁅offset⁆ as u32
    let b1: u32 = bytes⁅offset + 1⁆ as u32
    let b2: u32 = bytes⁅offset + 2⁆ as u32
    let b3: u32 = bytes⁅offset + 3⁆ as u32
    return b0 | (b1 << 8) | (b2 << 16) | (b3 << 24)
}

micro emitter_pe_contains(haystack: [u8], needle: utf8) -> bool {
    let pattern: [u8] = needle.bytes()
    if pattern.length() == 0 || pattern.length() > haystack.length() {
        return false
    }
    let mut start: usize = 0
    while start + pattern.length() <= haystack.length() {
        let mut matched: bool = true
        let mut index: usize = 0
        while index < pattern.length() {
            if haystack⁅start + index⁆ != pattern⁅index⁆ {
                matched = false
                break
            }
            index = index + 1
        }
        if matched {
            return true
        }
        start = start + 1
    }
    return false
}

[test]
micro test_emitter_pe_writes_entry_point_stub() -> unit {
    let mut builder: EmitterPeImageBuilder = EmitterPeImageBuilder::new()
    let start_label: LabelId = label_id(1 as u32)
    builder.push(Label { id: start_label })
    builder.push(XorReg { dst: Rax, src: Rax })
    builder.push(Ret)
    match builder.build_executable(start_label) {
        case Fine(bytes):
            if emitter_pe_u16(bytes, 0) != 0x5A4D {
                panic("DOS 魔数不符")
            }
            if emitter_pe_u32(bytes, 0x40) != 0x00004550 {
                panic("PE 签名不符")
            }
            let entry_rva: u32 = emitter_pe_u32(bytes, 0x40 + 24 + 16)
            let base_of_code: u32 = emitter_pe_u32(bytes, 0x40 + 24 + 20)
            if entry_rva != base_of_code || entry_rva != 0x1000 as u32 {
                panic("入口点必须落在 .text 起始")
            }
            if emitter_pe_u16(bytes, 0x40 + 6) != 1 {
                panic("无数据节时只应有一个 .text 节")
            }
            let name_offset: usize = 0x40 + 24 + 240
            if bytes⁅name_offset⁆ != 46 || bytes⁅name_offset + 1⁆ != 116 {
                panic("首节名称应为 .text")
            }
        case Fail(error):
            panic("入口 stub 构建不应失败")
    }
}

[test]
micro test_emitter_pe_writes_import_directory_section() -> unit {
    let mut builder: EmitterPeImageBuilder = EmitterPeImageBuilder::new()
    let slot: usize = builder.import_symbol("KERNEL32.dll", "ExitProcess")
    let start_label: LabelId = label_id(1 as u32)
    let message_label: LabelId = label_id(2 as u32)
    builder.push(Label { id: start_label })
    builder.push(CallImport { slot: slot })
    builder.push(Ret)
    builder.add_rdata(message_label, [104, 101, 108, 108, 111])
    match builder.build_executable(start_label) {
        case Fine(bytes):
            if emitter_pe_u16(bytes, 0x40 + 6) != 3 {
                panic("应写出 .text/.rdata/.idata 三节")
            }
            let import_rva: u32 = emitter_pe_u32(bytes, 0x40 + 24 + 120)
            let import_size: u32 = emitter_pe_u32(bytes, 0x40 + 24 + 124)
            if import_rva == 0 {
                panic("导入目录 RVA 不得为 0")
            }
            if import_size != 40 {
                panic("单 DLL 导入目录应含终止描述符共 40 字节")
            }
            if !emitter_pe_contains(bytes, "KERNEL32.dll") {
                panic("导入模块名缺失")
            }
            if !emitter_pe_contains(bytes, "ExitProcess") {
                panic("导入函数名缺失")
            }
        case Fail(error):
            panic("导入目录构建不应失败")
    }
}

[test]
micro test_emitter_pe_rejects_unknown_entry_label() -> unit {
    let builder: EmitterPeImageBuilder = EmitterPeImageBuilder::new()
    let missing: LabelId = label_id(1 as u32)
    match builder.build_executable(missing) {
        case Fine(bytes):
            panic("缺少入口标签必须失败")
        case Fail(error):
            ()
    }
}

[test]
micro test_emitter_pe_builds_dll_with_export() -> unit {
    let mut builder: EmitterPeImageBuilder = EmitterPeImageBuilder::new()
    let entry_label: LabelId = label_id(1 as u32)
    builder.push(Label { id: entry_label })
    builder.push(XorReg { dst: Rax, src: Rax })
    builder.push(Ret)
    let exports: [PeNativeExport] = [
        PeNativeExport { name: "probe_export", offset: 0 as u32 }
    ]
    match builder.build_dll("probe.dll", exports) {
        case Fine(bytes):
            if emitter_pe_u16(bytes, 0x40 + 24 + 16) != 0 {
                panic("DLL 入口点 RVA 必须为 0")
            }
            if emitter_pe_u16(bytes, 0x40 + 22) != 0x2022 {
                panic("DLL 标志不符")
            }
            if emitter_pe_u16(bytes, 0x40 + 6) != 2 {
                panic("仅 .text 与 .edata 两节")
            }
            let export_rva: u32 = emitter_pe_u32(bytes, 0x40 + 24 + 112)
            if export_rva != 0x2000 as u32 {
                panic("导出目录应位于 .edata 的 0x2000")
            }
            if !emitter_pe_contains(bytes, "probe.dll") {
                panic("模块名缺失")
            }
            if !emitter_pe_contains(bytes, "probe_export") {
                panic("导出名缺失")
            }
        case Fail(error):
            panic("DLL 构建不应失败")
    }
}
