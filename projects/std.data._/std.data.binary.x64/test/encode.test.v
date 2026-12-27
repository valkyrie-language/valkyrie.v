namespace std.data.binary.x64;

using std.types.{Result, Fine, Fail, Option, Some, None};

# std.data.binary.x64 纯单指令格式库合同测试：真实指令字节、REX 字节寄存器、
# 立即数范围、相对位移字段位置与独立的长度解码；不测试标签、节、导入或链接布局。

micro x64_encode_ok(instruction: X64Instruction) -> X64EncodedInstruction {
    match x64_encode_instruction(instruction) {
        case Fine(encoded):
            return encoded
        case Fail(error):
            panic("x86-64 单指令编码不应失败：" ++ x64_encoding_error_text(error))
    }
}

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

micro x64_expect_single(instruction: X64Instruction, expected: [u8]) -> unit {
    let encoded: X64EncodedInstruction = x64_encode_ok(instruction)
    x64_expect_bytes(encoded.bytes, expected)
}

micro x64_expect_length_matches(instruction: X64Instruction) -> unit {
    let encoded: X64EncodedInstruction = x64_encode_ok(instruction)
    match x64_decode_instruction(encoded.bytes, 0) {
        case Fine(decoded):
            if decoded.length != encoded.bytes.length() {
                panic("x86-64 长度解码与编码结果不一致")
            }
        case Fail(_):
            panic("x86-64 已知指令长度解码失败")
    }
}

micro x64_expect_decode_reject(bytes: [u8]) -> unit {
    match x64_decode_instruction(bytes, 0) {
        case Fine(_):
            panic("x86-64 非法字节必须被长度解码拒绝，不得吞字节猜长度")
        case Fail(_):
            ()
    }
}

[test]
micro test_x64_invalid_control_trap() -> unit {
    x64_expect_single(Ud2, [0x0F, 0x0B])
    x64_expect_length_matches(Ud2)
    x64_expect_decode_reject([0x0F])
}

[test]
micro test_x64_return_zero_stub_instructions() -> unit {
    x64_expect_single(XorReg { dst: Rax, src: Rax }, [0x31, 0xC0])
    x64_expect_single(Ret, [0xC3])
}

[test]
micro test_x64_stack_and_immediate_forms() -> unit {
    x64_expect_single(SubRsp { imm: 0x20 }, [0x48, 0x83, 0xEC, 0x20])
    x64_expect_single(AddRsp { imm: 0x80 }, [0x48, 0x81, 0xC4, 0x80, 0x00, 0x00, 0x00])
    x64_expect_single(MovRegImm32 { reg: Rax, imm: 42 }, [0xB8, 0x2A, 0x00, 0x00, 0x00])
    x64_expect_single(MovRegImm64 { reg: R8, imm: 0x1122334455667788 }, [
        0x49, 0xB8, 0x88, 0x77, 0x66, 0x55, 0x44, 0x33, 0x22, 0x11
    ])
}

[test]
micro test_x64_stack_immediate_zero_and_negative_range() -> unit {
    x64_expect_single(SubRsp { imm: 0 }, [0x48, 0x83, 0xEC, 0x00])
    x64_expect_single(AddRsp { imm: 0 }, [0x48, 0x83, 0xC4, 0x00])
    match x64_encode_instruction(SubRsp { imm: -8 }) {
        case Fine(_):
            panic("负 SubRsp 立即数必须失败")
        case Fail(error):
            match error {
                case ImmediateOutOfRange: ()
                else: panic("SubRsp 负立即数应报告范围错误")
            }
    }
}

[test]
micro test_x64_register_forms_and_rex() -> unit {
    x64_expect_single(MovRegReg { dst: Rax, src: Rcx }, [0x48, 0x89, 0xC8])
    x64_expect_single(MovRegReg { dst: R8, src: R9 }, [0x4D, 0x89, 0xC8])
    x64_expect_single(CmpRegReg { dst: Rax, src: Rcx }, [0x48, 0x39, 0xC8])
    x64_expect_single(TestRegReg { dst: Rax, src: Rax }, [0x48, 0x85, 0xC0])
    x64_expect_single(NegReg { dst: Rax }, [0x48, 0xF7, 0xD8])
    x64_expect_single(CallReg { reg: Rax }, [0xFF, 0xD0])
}

[test]
micro test_x64_bitwise_shift_and_unsigned_forms() -> unit {
    x64_expect_single(AndRegReg { dst: Rax, src: Rcx }, [0x48, 0x21, 0xC8])
    x64_expect_single(OrRegReg { dst: Rax, src: Rcx }, [0x48, 0x09, 0xC8])
    x64_expect_single(XorReg64 { dst: Rax, src: Rcx }, [0x48, 0x31, 0xC8])
    x64_expect_single(NotReg { dst: Rax }, [0x48, 0xF7, 0xD0])
    x64_expect_single(ShiftLeftCl { dst: Rax }, [0x48, 0xD3, 0xE0])
    x64_expect_single(ShiftRightArithmeticCl { dst: Rax }, [0x48, 0xD3, 0xF8])
    x64_expect_single(ShiftRightLogicalCl { dst: Rax }, [0x48, 0xD3, 0xE8])
    x64_expect_single(AndRegReg { dst: R8, src: R9 }, [0x4D, 0x21, 0xC8])
}

[test]
micro test_x64_division_is_only_one_real_instruction() -> unit {
    # IdivReg/DivReg 只编码单条 idiv/div，绝不夹带 CQO 或清零 RDX；由发射器显式提交。
    x64_expect_single(IdivReg { divisor: Rcx }, [0x48, 0xF7, 0xF9])
    x64_expect_single(DivReg { divisor: Rcx }, [0x48, 0xF7, 0xF1])
    x64_expect_single(Cqo, [0x48, 0x99])
    x64_expect_single(Cdq, [0x99])
    x64_expect_single(IdivReg32 { divisor: Rcx }, [0xF7, 0xF9])
    x64_expect_single(IdivReg32 { divisor: R8 }, [0x41, 0xF7, 0xF8])
    x64_expect_single(XorReg64 { dst: Rdx, src: Rdx }, [0x48, 0x31, 0xD2])
}

[test]
micro test_x64_setcc_is_only_setcc_and_byte_rex() -> unit {
    x64_expect_single(Setcc { cc: Equal, dst: Rax }, [0x0F, 0x94, 0xC0])
    x64_expect_single(Setcc { cc: Below, dst: Rax }, [0x0F, 0x92, 0xC0])
    x64_expect_single(Setcc { cc: AboveEqual, dst: Rax }, [0x0F, 0x93, 0xC0])
    # SPL/BPL/SIL/DIL 作为低 8 位寄存器必须带 REX 前缀，不能误编码为 AH/CH/DH/BH。
    x64_expect_single(Setcc { cc: Equal, dst: Rsp }, [0x40, 0x0F, 0x94, 0xC4])
    x64_expect_single(Setcc { cc: Equal, dst: Rbp }, [0x40, 0x0F, 0x94, 0xC5])
    x64_expect_single(Setcc { cc: Equal, dst: Rsi }, [0x40, 0x0F, 0x94, 0xC6])
    x64_expect_single(Setcc { cc: Equal, dst: Rdi }, [0x40, 0x0F, 0x94, 0xC7])
    x64_expect_single(MovzxRegReg8 { dst: Rax, src: Rax }, [0x48, 0x0F, 0xB6, 0xC0])
    x64_expect_single(MovzxRegReg8 { dst: Rax, src: Rsp }, [0x48, 0x0F, 0xB6, 0xC4])
}

[test]
micro test_x64_byte_memory_operand_rex() -> unit {
    x64_expect_single(MovMem8Reg { base: Rax, offset: 0, src: Rcx }, [0x88, 0x08])
    x64_expect_single(MovMem8Reg { base: Rax, offset: 0, src: Rsp }, [0x40, 0x88, 0x20])
    x64_expect_single(MovMem8Reg { base: Rax, offset: 0, src: Rdi }, [0x40, 0x88, 0x38])
}

[test]
micro test_x64_narrow_extend_forms() -> unit {
    x64_expect_single(SignExtend8, [0x48, 0x0F, 0xBE, 0xC0])
    x64_expect_single(SignExtend16, [0x48, 0x0F, 0xBF, 0xC0])
    x64_expect_single(SignExtend32, [0x48, 0x63, 0xC0])
    x64_expect_single(ZeroExtend8, [0x0F, 0xB6, 0xC0])
    x64_expect_single(ZeroExtend16, [0x0F, 0xB7, 0xC0])
    x64_expect_single(ZeroExtend32, [0x89, 0xC0])
}

[test]
micro test_x64_memory_operand_disp_forms() -> unit {
    x64_expect_single(MovRegMemReg { dst: Rax, base: Rcx, offset: 0 }, [0x48, 0x8B, 0x01])
    x64_expect_single(MovRegMemReg { dst: Rax, base: Rcx, offset: 16 }, [0x48, 0x8B, 0x41, 0x10])
    x64_expect_single(MovRegMemReg { dst: Rax, base: Rcx, offset: 0x100 }, [0x48, 0x8B, 0x81, 0x00, 0x01, 0x00, 0x00])
    x64_expect_single(MovRegMemReg { dst: Rax, base: Rsp, offset: 0 }, [0x48, 0x8B, 0x04, 0x24])
    x64_expect_single(MovRegMemReg { dst: Rax, base: Rbp, offset: 0 }, [0x48, 0x8B, 0x45, 0x00])
    x64_expect_single(MovRegMemReg { dst: Rax, base: R13, offset: 0 }, [0x49, 0x8B, 0x45, 0x00])
    x64_expect_single(MovMemRegReg { base: Rcx, offset: 8, src: Rdx }, [0x48, 0x89, 0x51, 0x08])
    x64_expect_single(LeaRegMem { dst: Rdx, base: Rcx, offset: 0x20 }, [0x48, 0x8D, 0x51, 0x20])
    x64_expect_single(MovMemRegImm32 { base: Rax, offset: 0x100, value: 7 }, [0xC7, 0x80, 0x00, 0x01, 0x00, 0x00, 0x07, 0x00, 0x00, 0x00])
    x64_expect_single(MovRspOffsetImm32 { offset: 32, value: 7 }, [0x48, 0xC7, 0x84, 0x24, 0x20, 0x00, 0x00, 0x00, 0x07, 0x00, 0x00, 0x00])
}

[test]
micro test_x64_imul_reg_reg_semantics() -> unit {
    x64_expect_single(ImulRegReg { dst: Rax, src: Rcx }, [0x48, 0x0F, 0xAF, 0xC1])
    x64_expect_single(ImulRegReg { dst: R9, src: R10 }, [0x4D, 0x0F, 0xAF, 0xCA])
}

[test]
micro test_x64_relative_displacement_fields_are_reported() -> unit {
    let lea: X64EncodedInstruction = x64_encode_ok(LeaRipRelative { dst: Rax })
    match lea.relative_displacement_offset {
        case Some(offset):
            if offset != 3 {
                panic("LEA RIP 相对位移字段应在第 3 字节")
            }
        case None:
            panic("LEA RIP 必须报告位移字段")
    }
    let call_import: X64EncodedInstruction = x64_encode_ok(CallRipRelativeMem)
    match call_import.relative_displacement_offset {
        case Some(offset):
            if offset != 2 {
                panic("CALL RIP 相对位移字段应在第 2 字节")
            }
        case None:
            panic("CALL RIP 必须报告位移字段")
    }
    let jump: X64EncodedInstruction = x64_encode_ok(JmpRel32)
    match jump.relative_displacement_offset {
        case Some(offset):
            if offset != 1 {
                panic("JMP rel32 字段应在第 1 字节")
            }
        case None:
            panic("JMP rel32 必须报告位移字段")
    }
    let branch: X64EncodedInstruction = x64_encode_ok(JccRel32 { cc: Equal })
    match branch.relative_displacement_offset {
        case Some(offset):
            if offset != 2 {
                panic("Jcc rel32 字段应在第 2 字节")
            }
        case None:
            panic("Jcc rel32 必须报告位移字段")
    }
}

[test]
micro test_x64_decoder_length_matches_encoder() -> unit {
    x64_expect_length_matches(SubRsp { imm: 0x20 })
    x64_expect_length_matches(MovRegImm64 { reg: R8, imm: 0x1122334455667788 })
    x64_expect_length_matches(MovRegMemReg { dst: Rax, base: Rsp, offset: 16 })
    x64_expect_length_matches(LeaRipRelative { dst: Rax })
    x64_expect_length_matches(CallRipRelativeMem)
    x64_expect_length_matches(JccRel32 { cc: Equal })
    x64_expect_length_matches(Setcc { cc: Equal, dst: Rsp })
    x64_expect_length_matches(MovMem8Reg { base: Rax, offset: 0, src: Rsp })
    x64_expect_length_matches(MovzxRegReg8 { dst: Rax, src: Rsp })
    x64_expect_length_matches(Ret)
    x64_expect_length_matches(Cqo)
    x64_expect_length_matches(Cdq)
    x64_expect_length_matches(IdivReg32 { divisor: Rcx })
}

[test]
micro test_x64_immediate_boundary_values() -> unit {
    # 64 位立即数两端：全 1 与最高位置位；8 字节立即数必须完整编码。
    x64_expect_single(MovRegImm64 { reg: Rax, imm: 0xFFFFFFFFFFFFFFFF }, [
        0x48, 0xB8, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF
    ])
    x64_expect_single(MovRegImm64 { reg: Rax, imm: 0x8000000000000000 }, [
        0x48, 0xB8, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x80
    ])
    x64_expect_single(MovRegImm32 { reg: Rax, imm: 0xFFFFFFFF }, [
        0xB8, 0xFF, 0xFF, 0xFF, 0xFF
    ])
    x64_expect_single(MovRegImm32 { reg: R8, imm: 0x80000000 }, [
        0x41, 0xB8, 0x00, 0x00, 0x00, 0x80
    ])
    x64_expect_length_matches(MovRegImm64 { reg: Rax, imm: 0xFFFFFFFFFFFFFFFF })
    x64_expect_length_matches(MovRegImm64 { reg: Rax, imm: 0x8000000000000000 })
}

[test]
micro test_x64_memory_operand_covers_all_base_registers() -> unit {
    # 传统基址与扩展基址逐一核对 ModR/M；RSP/R12 走 SIB，RBP/R13 不用 mod=0 无位移形式。
    x64_expect_single(MovRegMemReg { dst: Rax, base: Rbx, offset: 0 }, [0x48, 0x8B, 0x03])
    x64_expect_single(MovRegMemReg { dst: Rax, base: Rsi, offset: 0 }, [0x48, 0x8B, 0x06])
    x64_expect_single(MovRegMemReg { dst: Rax, base: Rdi, offset: 0 }, [0x48, 0x8B, 0x07])
    x64_expect_single(MovRegMemReg { dst: Rax, base: R8, offset: 0 }, [0x49, 0x8B, 0x00])
    x64_expect_single(MovRegMemReg { dst: Rax, base: R10, offset: 0 }, [0x49, 0x8B, 0x02])
    x64_expect_single(MovRegMemReg { dst: Rax, base: R11, offset: 0 }, [0x49, 0x8B, 0x03])
    x64_expect_single(MovRegMemReg { dst: Rax, base: R12, offset: 0 }, [0x49, 0x8B, 0x04, 0x24])
    x64_expect_single(MovRegMemReg { dst: Rax, base: R14, offset: 0 }, [0x49, 0x8B, 0x06])
    x64_expect_single(MovRegMemReg { dst: Rax, base: R15, offset: 0 }, [0x49, 0x8B, 0x07])
    # 负 disp8 与负 disp32 长度形式。
    x64_expect_single(MovRegMemReg { dst: Rax, base: Rcx, offset: -1 }, [0x48, 0x8B, 0x41, 0xFF])
    x64_expect_single(MovRegMemReg { dst: Rax, base: Rcx, offset: -256 }, [
        0x48, 0x8B, 0x81, 0x00, 0xFF, 0xFF, 0xFF
    ])
    # R12/R13 带 disp8：R12 仍须 SIB，R13 用 mod=1 rm=5。
    x64_expect_single(MovRegMemReg { dst: Rax, base: R12, offset: 8 }, [0x49, 0x8B, 0x44, 0x24, 0x08])
    x64_expect_single(MovRegMemReg { dst: Rax, base: R13, offset: 8 }, [0x49, 0x8B, 0x45, 0x08])
    x64_expect_length_matches(MovRegMemReg { dst: Rax, base: R12, offset: 0 })
    x64_expect_length_matches(MovRegMemReg { dst: Rax, base: R12, offset: 8 })
    x64_expect_length_matches(MovRegMemReg { dst: Rax, base: R13, offset: 8 })
}

[test]
micro test_x64_extended_register_division_and_byte_rex() -> unit {
    # 扩展寄存器上的 IDIV/DIV 仍是单条 F7 /7、/6，REX.B 扩展 rm 字段。
    x64_expect_single(IdivReg { divisor: R8 }, [0x49, 0xF7, 0xF8])
    x64_expect_single(DivReg { divisor: R9 }, [0x49, 0xF7, 0xF1])
    # 字节目标 R12/R13/R14/R15 必须由 REX.B 带出，不能回落到低字节名。
    x64_expect_single(Setcc { cc: Equal, dst: R12 }, [0x41, 0x0F, 0x94, 0xC4])
    x64_expect_single(Setcc { cc: Equal, dst: R13 }, [0x41, 0x0F, 0x94, 0xC5])
    x64_expect_single(Setcc { cc: Equal, dst: R14 }, [0x41, 0x0F, 0x94, 0xC6])
    x64_expect_single(Setcc { cc: Equal, dst: R15 }, [0x41, 0x0F, 0x94, 0xC7])
    x64_expect_length_matches(IdivReg { divisor: R8 })
    x64_expect_length_matches(DivReg { divisor: R9 })
}

[test]
micro test_x64_decoder_rejects_unknown_or_truncated_bytes() -> unit {
    # 未知单字节 opcode 必须拒绝。
    x64_expect_decode_reject([0x90])
    # REX + opcode 后缺 ModR/M。
    x64_expect_decode_reject([0x48, 0x8B])
    # 0F 双字节第二字节未知。
    x64_expect_decode_reject([0x0F, 0x01])
    # 0F 前缀截断。
    x64_expect_decode_reject([0x0F])
    # 0F 9x 缺 ModR/M。
    x64_expect_decode_reject([0x0F, 0x94])
    # rel32 立即数截断。
    x64_expect_decode_reject([0xE9, 0x00, 0x00])
    # r64 立即数截断。
    x64_expect_decode_reject([0xB8, 0x01, 0x02])
    # ModR/M 指向 SIB 但 SIB 缺失。
    x64_expect_decode_reject([0x48, 0x8B, 0x04])
}
