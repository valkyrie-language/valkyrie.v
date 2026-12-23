namespace nyar.emitter.native.link;

using nyar.emitter.native.link;
using std.data.binary.x64.{
    X64Instruction, X64Label, EncodedModule, X64Fixup,
    LabelId, label_id, x64_encode, x64_label_offset,
    LeaTextRelative, Je, Ret, Label, CallImport, LeaRipRelative, Rax, R9
};

micro native_relocation_encode_ok(instructions: [X64Instruction]) -> EncodedModule {
    match x64_encode(instructions) {
        case Fine(module):
            return module
        case Fail(error):
            panic("x86-64 编码不应失败")
    }
}

micro native_relocation_expect_bytes(actual: [u8], expected: [u8]) -> unit {
    if actual.length() != expected.length() {
        panic("重定位字节长度不符")
    }
    let mut index: usize = 0
    while index < actual.length() {
        if actual⁅index⁆ != expected⁅index⁆ {
            panic("重定位字节不符")
        }
        index = index + 1
    }
}

[test]
micro test_native_link_resolves_text_relative_fixup() -> unit {
    let done: LabelId = label_id(1 as u32)
    let module: EncodedModule = native_relocation_encode_ok([
        Je { label: done },
        Ret,
        Label { id: done },
        Ret
    ])
    match native_link_apply_x64_relocations(module, 0x1000 as u32, [], 0 as u32, [], 0 as u32, []) {
        case Fine(text):
            native_relocation_expect_bytes(text, [0x0F, 0x84, 0x01, 0x00, 0x00, 0x00, 0xC3, 0xC3])
        case Fail(error):
            panic("text 相对重定位不应失败")
    }
}

[test]
micro test_native_link_resolves_import_slot_fixup() -> unit {
    let module: EncodedModule = native_relocation_encode_ok([
        CallImport { slot: 0 },
        Ret
    ])
    match native_link_apply_x64_relocations(module, 0x1000 as u32, [], 0 as u32, [], 0 as u32, [0x2000 as u32]) {
        case Fine(text):
            native_relocation_expect_bytes(text, [0xFF, 0x15, 0xFA, 0x0F, 0x00, 0x00, 0xC3])
        case Fail(error):
            panic("导入槽重定位不应失败")
    }
}

[test]
micro test_native_link_resolves_rdata_fixup_and_rejects_missing_label() -> unit {
    let msg: LabelId = label_id(1 as u32)
    let module: EncodedModule = native_relocation_encode_ok([
        LeaRipRelative { dst: Rax, label: msg },
        Ret
    ])
    match native_link_apply_x64_relocations(
        module,
        0x1000 as u32,
        [X64Label { id: msg, offset: 0 as u32 }],
        0x3000 as u32,
        [],
        0 as u32,
        []
    ) {
        case Fine(text):
            native_relocation_expect_bytes(text, [0x48, 0x8D, 0x05, 0xF9, 0x1F, 0x00, 0x00, 0xC3])
        case Fail(error):
            panic("rdata 重定位不应失败")
    }
    match native_link_apply_x64_relocations(module, 0x1000 as u32, [], 0x3000 as u32, [], 0 as u32, []) {
        case Fine(text):
            panic("缺少 rdata 标签必须失败")
        case Fail(error):
            ()
    }
}

[test]
micro test_native_link_resolves_same_section_callback_at_any_rva() -> unit {
    let callback: LabelId = label_id(1 as u32)
    let encoded: EncodedModule = native_relocation_encode_ok([
        LeaTextRelative { dst: R9, label: callback },
        Ret,
        Label { id: callback },
        Ret
    ])
    match native_link_apply_x64_relocations(encoded, 0x4000 as u32, [], 0 as u32, [], 0 as u32, []) {
        case Fine(bytes):
            native_relocation_expect_bytes(bytes, [0x4C, 0x8D, 0x0D, 1, 0, 0, 0, 0xC3, 0xC3])
        case Fail(error):
            panic("同节回调应能在任意节地址解析")
    }
}