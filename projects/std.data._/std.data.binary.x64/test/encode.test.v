namespace std.data.binary.x64;

[test]
micro test_x64_lea_callback_uses_the_text_label() -> unit {
    let callback: LabelId = label_id(1 as u32)
    let encoded: EncodedModule = x64_encode_ok([
        LeaTextRelative { dst: R9, label: callback },
        Ret,
        Label { id: callback },
        Ret
    ])
    match x64_apply_fixups(encoded, 0x4000, [], 0, [], 0, []) {
        case Fine(bytes):
            x64_expect_bytes(bytes, [0x4C, 0x8D, 0x0D, 1, 0, 0, 0, 0xC3, 0xC3])
        case Fail(error):
            panic("同节回调应能在任意节地址解析")
    }
}

micro x64_encode_ok(instructions: [X64Instruction]) -> EncodedModule {
    match x64_encode(instructions) {
        case Fine(module):
            return module
        case Fail(error):
            panic("x86-64 编码不应失败：" ++ error)
    }
}
# x86-64 两遍编码与 fixup 回填合同：指令字节、标签偏移、跨节相对寻址与错误闭合。

micro x64_expect_bytes(actual: [u8], expected: [u8]) -> unit {
    if actual.length() != expected.length() {
        panic("x86-64 编码长度不符")
    }
    let mut index: usize = 0
    while index < actual.length() {
        if actual⁅index⁆ != expected⁅index⁆ {
            panic("x86-64 编码字节不符")
        }
        index = index + 1
    }
}

[test]
micro test_x64_return_zero_stub() -> unit {
    let module: EncodedModule = x64_encode_ok([
        XorReg { dst: Rax, src: Rax },
        Ret
    ])
    x64_expect_bytes(module.text, [0x31, 0xC0, 0xC3])
}

[test]
micro test_x64_records_label_offsets() -> unit {
    let entry: LabelId = label_id(1 as u32)
    let module: EncodedModule = x64_encode_ok([
        Label { id: entry },
        Ret
    ])
    if x64_label_offset(module.labels, entry) != 0 {
        panic("入口标签偏移应为 0")
    }
}

[test]
micro test_x64_rejects_duplicate_label_definition() -> unit {
    let duplicated: LabelId = label_id(1 as u32)
    match x64_encode([
        Label { id: duplicated },
        Ret,
        Label { id: duplicated },
        Ret
    ]) {
        case Fine(module):
            panic("重复 LabelId 定义必须失败")
        case Fail(error):
            ()
    }
}

[test]
micro test_x64_stack_and_immediate_forms() -> unit {
    let module: EncodedModule = x64_encode_ok([
        SubRsp { imm: 0x20 },
        MovRegImm32 { reg: Rax, imm: 42 },
        MovRegImm64 { reg: R8, imm: 0x1122334455667788 },
        AddRsp { imm: 0x80 }
    ])
    x64_expect_bytes(module.text, [
        0x48, 0x83, 0xEC, 0x20,
        0xB8, 0x2A, 0x00, 0x00, 0x00,
        0x49, 0xB8, 0x88, 0x77, 0x66, 0x55, 0x44, 0x33, 0x22, 0x11,
        0x48, 0x81, 0xC4, 0x80, 0x00, 0x00, 0x00
    ])
}

[test]
micro test_x64_register_forms_and_rex() -> unit {
    let module: EncodedModule = x64_encode_ok([
        MovRegReg { dst: Rax, src: Rcx },
        MovRegReg { dst: R8, src: R9 },
        CmpRegReg { dst: Rax, src: Rcx },
        TestRegReg { dst: Rax, src: Rax },
        NegReg { dst: Rax },
        CallReg { reg: Rax }
    ])
    x64_expect_bytes(module.text, [
        0x48, 0x89, 0xC8,
        0x4D, 0x89, 0xC8,
        0x48, 0x39, 0xC8,
        0x85, 0xC0,
        0x48, 0xF7, 0xD8,
        0xFF, 0xD0
    ])
}

[test]
micro test_x64_bitwise_shift_and_unsigned_forms() -> unit {
    let module: EncodedModule = x64_encode_ok([
        AndRegReg { dst: Rax, src: Rcx },
        OrRegReg { dst: Rax, src: Rcx },
        XorReg64 { dst: Rax, src: Rcx },
        NotReg { dst: Rax },
        ShiftLeftCl { dst: Rax },
        ShiftRightArithmeticCl { dst: Rax },
        ShiftRightLogicalCl { dst: Rax },
        DivReg { divisor: Rcx },
        SetccRax { cc: Below },
        SetccRax { cc: AboveEqual }
    ])
    x64_expect_bytes(module.text, [
        0x48, 0x21, 0xC8,
        0x48, 0x09, 0xC8,
        0x48, 0x31, 0xC8,
        0x48, 0xF7, 0xD0,
        0x48, 0xD3, 0xE0,
        0x48, 0xD3, 0xF8,
        0x48, 0xD3, 0xE8,
        0x31, 0xD2, 0x48, 0xF7, 0xF1,
        0x0F, 0x92, 0xC0, 0x48, 0x0F, 0xB6, 0xC0,
        0x0F, 0x93, 0xC0, 0x48, 0x0F, 0xB6, 0xC0
    ])
    let extended: EncodedModule = x64_encode_ok([
        AndRegReg { dst: R8, src: R9 }
    ])
    x64_expect_bytes(extended.text, [0x4D, 0x21, 0xC8])
}

[test]
micro test_x64_narrow_extend_forms() -> unit {
    let module: EncodedModule = x64_encode_ok([
        SignExtend8,
        SignExtend16,
        SignExtend32,
        ZeroExtend8,
        ZeroExtend16,
        ZeroExtend32
    ])
    x64_expect_bytes(module.text, [
        0x48, 0x0F, 0xBE, 0xC0,
        0x48, 0x0F, 0xBF, 0xC0,
        0x48, 0x63, 0xC0,
        0x0F, 0xB6, 0xC0,
        0x0F, 0xB7, 0xC0,
        0x89, 0xC0
    ])
}

[test]
micro test_x64_memory_operand_disp_forms() -> unit {
    let module: EncodedModule = x64_encode_ok([
        MovRegMemReg { dst: Rax, base: Rcx, offset: 0 },
        MovRegMemReg { dst: Rax, base: Rcx, offset: 16 },
        MovRegMemReg { dst: Rax, base: Rcx, offset: 0x100 },
        MovRegMemReg { dst: Rax, base: Rsp, offset: 0 },
        MovRegMemReg { dst: Rax, base: Rbp, offset: 0 },
        MovMemRegReg { base: Rcx, offset: 8, src: Rdx },
        LeaRegMem { dst: Rdx, base: Rcx, offset: 0x20 },
        MovMemRegImm32 { base: Rax, offset: 0x100, value: 7 }
    ])
    x64_expect_bytes(module.text, [
        0x48, 0x8B, 0x01,
        0x48, 0x8B, 0x41, 0x10,
        0x48, 0x8B, 0x81, 0x00, 0x01, 0x00, 0x00,
        0x48, 0x8B, 0x04, 0x24,
        0x48, 0x8B, 0x45, 0x00,
        0x48, 0x89, 0x51, 0x08,
        0x48, 0x8D, 0x51, 0x20,
        0xC7, 0x80, 0x00, 0x01, 0x00, 0x00, 0x07, 0x00, 0x00, 0x00
    ])
}

[test]
micro test_x64_imul_reg_reg_semantics() -> unit {
    let module: EncodedModule = x64_encode_ok([
        ImulRegReg { dst: Rax, src: Rcx },
        ImulRegReg { dst: R9, src: R10 }
    ])
    # 0F AF /r：ModRM.reg 是目标、ModRM.r/m 是源；REX.R/B 对应目标/源扩展位。
    x64_expect_bytes(module.text, [
        0x48, 0x0F, 0xAF, 0xC1,
        0x4D, 0x0F, 0xAF, 0xCA
    ])
}

[test]
micro test_x64_setcc_and_division() -> unit {
    let module: EncodedModule = x64_encode_ok([
        SetccRax { cc: Equal },
        IdivReg { divisor: Rcx },
        Syscall
    ])
    x64_expect_bytes(module.text, [
        0x0F, 0x94, 0xC0, 0x48, 0x0F, 0xB6, 0xC0,
        0x48, 0x99, 0x48, 0xF7, 0xF9,
        0x0F, 0x05
    ])
}

[test]
micro test_x64_text_relative_fixups() -> unit {
    let done: LabelId = label_id(1 as u32)
    let module: EncodedModule = x64_encode_ok([
        Je { label: done },
        Ret,
        Label { id: done },
        Ret
    ])
    match x64_apply_fixups(module, 0x1000 as u32, [], 0 as u32, [], 0 as u32, []) {
        case Fine(text):
            x64_expect_bytes(text, [
                0x0F, 0x84, 0x01, 0x00, 0x00, 0x00,
                0xC3,
                0xC3
            ])
        case Fail(error):
            panic("text 相对 fixup 不应失败")
    }
}

[test]
micro test_x64_import_slot_fixup() -> unit {
    let module: EncodedModule = x64_encode_ok([
        CallImport { slot: 0 },
        Ret
    ])
    match x64_apply_fixups(module, 0x1000 as u32, [], 0 as u32, [], 0 as u32, [0x2000 as u32]) {
        case Fine(text):
            x64_expect_bytes(text, [
                0xFF, 0x15, 0xFA, 0x0F, 0x00, 0x00,
                0xC3
            ])
        case Fail(error):
            panic("导入槽 fixup 不应失败")
    }
}

[test]
micro test_x64_rdata_fixup_and_missing_label() -> unit {
    let msg: LabelId = label_id(1 as u32)
    let module: EncodedModule = x64_encode_ok([
        LeaRipRelative { dst: Rax, label: msg },
        Ret
    ])
    match x64_apply_fixups(
        module,
        0x1000 as u32,
        [X64Label { id: msg, offset: 0 as u32 }],
        0x3000 as u32,
        [],
        0 as u32,
        []
    ) {
        case Fine(text):
            x64_expect_bytes(text, [
                0x48, 0x8D, 0x05, 0xF9, 0x1F, 0x00, 0x00,
                0xC3
            ])
        case Fail(error):
            panic("rdata fixup 不应失败")
    }
    match x64_apply_fixups(module, 0x1000 as u32, [], 0x3000 as u32, [], 0 as u32, []) {
        case Fine(text):
            panic("缺少 rdata 标签必须失败")
        case Fail(error):
            ()
    }
}
