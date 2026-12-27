namespace nyar.emitter.native.link;

using nyar.emitter.native.link;
using nyar.emitter.native.x64.assembly.{
    X64AssemblyItem, X64EncodedModule, X64TargetReference, X64TargetReferenceKind, Text, RData,
    x64_assemble, Instruction, Label, LeaReference, CallImport, CallReference
};
using nyar.emitter.native.x64.program.{X64ImportRequest, X64ImportId};
using std.data.binary.{LabelId, DataLabel, data_label_id};
using std.data.binary.x64.{Ret, ConditionCode, Equal, Rax, R9};
using std.types.{Result, Fine, Fail};

micro native_relocation_assemble_ok(items: [X64AssemblyItem]) -> X64EncodedModule {
    match x64_assemble(items) {
        case Fine(module):
            return module
        case Fail(error):
            panic("x86-64 汇编不应失败：" ++ error)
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
    let done: LabelId = data_label_id(1 as u32)
    let module: X64EncodedModule = native_relocation_assemble_ok([
        BranchReference { cc: Equal, reference: X64TargetReference { kind: Text, label: done } },
        Instruction { instruction: Ret },
        Label { id: done },
        Instruction { instruction: Ret }
    ])
    match native_link_apply_x64_relocations(module, [], 0x1000 as u32, [], 0 as u32, [], 0 as u32, []) {
        case Fine(text):
            native_relocation_expect_bytes(text, [0x0F, 0x84, 0x01, 0x00, 0x00, 0x00, 0xC3, 0xC3])
        case Fail(error):
            panic("text 相对重定位不应失败")
    }
}

[test]
micro test_native_link_resolves_import_slot_fixup() -> unit {
    let import_id: X64ImportId = X64ImportId { value: 0 as u32 }
    let module: X64EncodedModule = native_relocation_assemble_ok([
        CallImport { import_id: import_id },
        Instruction { instruction: Ret }
    ])
    let imports: [X64ImportRequest] = [
        X64ImportRequest { id: import_id, library: "kernel32.dll", symbol: "GetProcessHeap" }
    ]
    match native_link_apply_x64_relocations(module, imports, 0x1000 as u32, [], 0 as u32, [], 0 as u32, [0x2000 as u32]) {
        case Fine(text):
            native_relocation_expect_bytes(text, [0xFF, 0x15, 0xFA, 0x0F, 0x00, 0x00, 0xC3])
        case Fail(error):
            panic("导入槽重定位不应失败")
    }
}

[test]
micro test_native_link_resolves_rdata_fixup_and_rejects_missing_label() -> unit {
    let msg: LabelId = data_label_id(1 as u32)
    let module: X64EncodedModule = native_relocation_assemble_ok([
        LeaReference { dst: Rax, reference: X64TargetReference { kind: RData, label: msg } },
        Instruction { instruction: Ret }
    ])
    match native_link_apply_x64_relocations(
        module,
        [],
        0x1000 as u32,
        [DataLabel { id: msg, offset: 0 as u32 }],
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
    match native_link_apply_x64_relocations(module, [], 0x1000 as u32, [], 0x3000 as u32, [], 0 as u32, []) {
        case Fine(text):
            panic("缺少 rdata 标签必须失败")
        case Fail(error):
            ()
    }
}

[test]
micro test_native_link_resolves_same_section_callback_at_any_rva() -> unit {
    let callback: LabelId = data_label_id(1 as u32)
    let encoded: X64EncodedModule = native_relocation_assemble_ok([
        LeaReference { dst: R9, reference: X64TargetReference { kind: Text, label: callback } },
        Instruction { instruction: Ret },
        Label { id: callback },
        Instruction { instruction: Ret }
    ])
    match native_link_apply_x64_relocations(encoded, [], 0x4000 as u32, [], 0 as u32, [], 0 as u32, []) {
        case Fine(bytes):
            native_relocation_expect_bytes(bytes, [0x4C, 0x8D, 0x0D, 1, 0, 0, 0, 0xC3, 0xC3])
        case Fail(error):
            panic("同节回调应能在任意节地址解析")
    }
}