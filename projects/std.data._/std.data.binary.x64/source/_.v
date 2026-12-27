namespace std.data.binary.x64;

using std.data.binary.x64;
using std.data.binary.{DataByteBuffer, data_byte_buffer};
using std.collection.{ArrayList};
using std.types.{Result, Fine, Fail, Option, Some, None};

# std.data.binary.x64 — x86-64 真实指令格式库。
# 本模块只认识单条机器指令与操作数编码：寄存器、条件码、REX/ModR/M/SIB、
# opcode、立即数/位移字段、长度与合法性验证。它不知道标签、节、导入、ABI、
# 链接或程序布局；这些由具体平台发射与链接层拥有。
# 编码器不生成额外指令：CQO、零扩展与寄存器清零由调用方作为独立指令提交。

enums Reg64 {
    Rax
    Rcx
    Rdx
    Rbx
    Rsp
    Rbp
    Rsi
    Rdi
    R8
    R9
    R10
    R11
    R12
    R13
    R14
    R15
}

micro x64_reg_low3(reg: Reg64) -> u8 {
    match reg {
        case Rax: return 0 as u8
        case Rcx: return 1 as u8
        case Rdx: return 2 as u8
        case Rbx: return 3 as u8
        case Rsp: return 4 as u8
        case Rbp: return 5 as u8
        case Rsi: return 6 as u8
        case Rdi: return 7 as u8
        case R8: return 0 as u8
        case R9: return 1 as u8
        case R10: return 2 as u8
        case R11: return 3 as u8
        case R12: return 4 as u8
        case R13: return 5 as u8
        case R14: return 6 as u8
        case R15: return 7 as u8
        else: return 0 as u8
    }
}

micro x64_reg_is_extended(reg: Reg64) -> bool {
    match reg {
        case R8: return true
        case R9: return true
        case R10: return true
        case R11: return true
        case R12: return true
        case R13: return true
        case R14: return true
        case R15: return true
        else: return false
    }
}

# 8 位操作数使用 r/x/b 编码时，低 3 位为 4..7 的寄存器（SPL/BPL/SIL/DIL）
# 必须出现 REX 前缀，否则会被解释成 AH/CH/DH/BH；这是编码器必须承担的真实规则。
micro x64_reg_byte_requires_rex(reg: Reg64) -> bool {
    match reg {
        case Rsp: return true
        case Rbp: return true
        case Rsi: return true
        case Rdi: return true
        else: return false
    }
}

enums ConditionCode {
    Equal
    NotEqual
    Less
    LessEqual
    Greater
    GreaterEqual
    Below
    BelowEqual
    Above
    AboveEqual
}

# 0x0F 0x9x 的 setcc 低 4 位；jcc rel32 为同值减 0x10。
micro x64_condition_cc(cc: ConditionCode) -> u8 {
    match cc {
        case Equal: return 0x4 as u8
        case NotEqual: return 0x5 as u8
        case Less: return 0xC as u8
        case LessEqual: return 0xE as u8
        case Greater: return 0xF as u8
        case GreaterEqual: return 0xD as u8
        case Below: return 0x2 as u8
        case BelowEqual: return 0x6 as u8
        case Above: return 0x7 as u8
        case AboveEqual: return 0x3 as u8
        else: return 0x4 as u8
    }
}

# 编码失败原因：禁止静默截断或伪装成合法指令。
enums X64EncodingError {
    ImmediateOutOfRange
    InvalidInstructionEncoding
}

micro x64_encoding_error_text(error: X64EncodingError) -> utf8 {
    match error {
        case ImmediateOutOfRange:
            return "x86-64 立即数超出指令可表示范围"
        case InvalidInstructionEncoding:
            return "x86-64 指令编码非法"
    }
}

# 单条真实指令。所有分支/相对引用只编码 rel32/disp32 字段本身；
# 返回的位移字段位置由上层绑定结构化目标引用，不在本库保存标签或修复计划。
unite X64Instruction {
    [constructor]
    SubRsp { imm: i32 }
    [constructor]
    AddRsp { imm: i32 }
    [constructor]
    MovRegImm32 { reg: Reg64, imm: u32 }
    [constructor]
    MovRegImm64 { reg: Reg64, imm: u64 }
    [constructor]
    MovRegReg { dst: Reg64, src: Reg64 }
    [constructor]
    XorReg { dst: Reg64, src: Reg64 }
    [constructor]
    LeaRipRelative { dst: Reg64 }
    [constructor]
    LeaRspOffset { dst: Reg64, offset: i32 }
    [constructor]
    MovRegMemReg { dst: Reg64, base: Reg64, offset: i32 }
    [constructor]
    MovzxRegMem8 { dst: Reg64, base: Reg64, offset: i32 }
    [constructor]
    MovzxRegMem16 { dst: Reg64, base: Reg64, offset: i32 }
    [constructor]
    MovzxRegMem32 { dst: Reg64, base: Reg64, offset: i32 }
    [constructor]
    MovMem8Reg { base: Reg64, offset: i32, src: Reg64 }
    [constructor]
    MovMem16Reg { base: Reg64, offset: i32, src: Reg64 }
    [constructor]
    MovMem32Reg { base: Reg64, offset: i32, src: Reg64 }
    [constructor]
    MovMemRegReg { base: Reg64, offset: i32, src: Reg64 }
    [constructor]
    LeaRegMem { dst: Reg64, base: Reg64, offset: i32 }
    [constructor]
    MovRegRspOffset { dst: Reg64, offset: i32 }
    [constructor]
    MovRspOffsetReg32 { offset: i32, src: Reg64 }
    [constructor]
    MovMemRegImm32 { base: Reg64, offset: i32, value: i32 }
    [constructor]
    MovRspOffsetImm32 { offset: i32, value: i32 }
    [constructor]
    AddRegReg { dst: Reg64, src: Reg64 }
    [constructor]
    SubRegReg { dst: Reg64, src: Reg64 }
    [constructor]
    AndRegReg { dst: Reg64, src: Reg64 }
    [constructor]
    OrRegReg { dst: Reg64, src: Reg64 }
    [constructor]
    XorReg64 { dst: Reg64, src: Reg64 }
    [constructor]
    NotReg { dst: Reg64 }
    [constructor]
    ShiftLeftCl { dst: Reg64 }
    [constructor]
    ShiftRightArithmeticCl { dst: Reg64 }
    [constructor]
    ShiftRightLogicalCl { dst: Reg64 }
    [constructor]
    ImulRegReg { dst: Reg64, src: Reg64 }
    [constructor]
    IdivReg { divisor: Reg64 }
    [constructor]
    IdivReg32 { divisor: Reg64 }
    [constructor]
    DivReg { divisor: Reg64 }
    Cqo
    Cdq
    [constructor]
    CmpRegReg { dst: Reg64, src: Reg64 }
    [constructor]
    Setcc { cc: ConditionCode, dst: Reg64 }
    [constructor]
    MovzxRegReg8 { dst: Reg64, src: Reg64 }
    [constructor]
    NegReg { dst: Reg64 }
    SignExtend8
    SignExtend16
    SignExtend32
    ZeroExtend8
    ZeroExtend16
    ZeroExtend32
    [constructor]
    CmpRegImm32 { reg: Reg64, imm: i32 }
    [constructor]
    TestRegReg { dst: Reg64, src: Reg64 }
    JmpRel32
    JeRel32
    JneRel32
    [constructor]
    JccRel32 { cc: ConditionCode }
    CallRel32
    CallRipRelativeMem
    [constructor]
    CallReg { reg: Reg64 }
    Syscall
    Ret
    Ud2
}

structure X64EncodedInstruction {
    bytes: [u8]
    relative_displacement_offset: Option<usize>
}

structure X64DecodedInstruction {
    length: usize
    relative_displacement_offset: Option<usize>
}

micro x64_emit_rex(mut out: DataByteBuffer, w: bool, r: bool, x: bool, b: bool, force_byte_rex: bool) -> unit {
    let mut value: u8 = 0x40 as u8
    if w {
        value = value | 0x08 as u8
    }
    if r {
        value = value | 0x04 as u8
    }
    if x {
        value = value | 0x02 as u8
    }
    if b {
        value = value | 0x01 as u8
    }
    if value != 0x40 as u8 || force_byte_rex {
        out.push_u8(value)
    }
}

micro x64_modrm(mod_: u8, reg: u8, rm: u8) -> u8 {
    return (mod_ << 6) | ((reg & 7 as u8) << 3) | (rm & 7 as u8)
}

micro x64_modrm_reg_reg(dst: Reg64, src: Reg64) -> u8 {
    return x64_modrm(3 as u8, x64_reg_low3(src), x64_reg_low3(dst))
}

micro x64_emit_sub_rsp(mut out: DataByteBuffer, imm: i32) -> Result<unit, X64EncodingError> {
    if imm < 0 {
        return Fail(ImmediateOutOfRange)
    }
    if imm <= 127 {
        out.push_u8(0x48 as u8)
        out.push_u8(0x83 as u8)
        out.push_u8(0xEC as u8)
        out.push_u8(imm as u8)
    }
    else {
        out.push_u8(0x48 as u8)
        out.push_u8(0x81 as u8)
        out.push_u8(0xEC as u8)
        out.push_u32_le(imm as u32)
    }
    return Fine(())
}

micro x64_emit_add_rsp(mut out: DataByteBuffer, imm: i32) -> Result<unit, X64EncodingError> {
    if imm < 0 {
        return Fail(ImmediateOutOfRange)
    }
    if imm <= 127 {
        out.push_u8(0x48 as u8)
        out.push_u8(0x83 as u8)
        out.push_u8(0xC4 as u8)
        out.push_u8(imm as u8)
    }
    else {
        out.push_u8(0x48 as u8)
        out.push_u8(0x81 as u8)
        out.push_u8(0xC4 as u8)
        out.push_u32_le(imm as u32)
    }
    return Fine(())
}

micro x64_emit_mov_reg_imm32(mut out: DataByteBuffer, reg: Reg64, imm: u32) -> unit {
    x64_emit_rex(out, false, false, false, x64_reg_is_extended(reg), false)
    out.push_u8((0xB8 as u8) + x64_reg_low3(reg))
    out.push_u32_le(imm)
}

micro x64_emit_mov_reg_imm64(mut out: DataByteBuffer, reg: Reg64, imm: u64) -> unit {
    x64_emit_rex(out, true, false, false, x64_reg_is_extended(reg), false)
    out.push_u8((0xB8 as u8) + x64_reg_low3(reg))
    out.push_u64_le(imm)
}

micro x64_emit_mov_reg_reg(mut out: DataByteBuffer, dst: Reg64, src: Reg64) -> unit {
    x64_emit_rex(out, true, x64_reg_is_extended(src), false, x64_reg_is_extended(dst), false)
    out.push_u8(0x89 as u8)
    out.push_u8(x64_modrm_reg_reg(dst, src))
}

micro x64_emit_xor_reg(mut out: DataByteBuffer, dst: Reg64, src: Reg64) -> unit {
    x64_emit_rex(out, false, x64_reg_is_extended(src), false, x64_reg_is_extended(dst), false)
    out.push_u8(0x31 as u8)
    out.push_u8(x64_modrm_reg_reg(dst, src))
}

micro x64_emit_lea_rip_relative(mut out: DataByteBuffer, dst: Reg64) -> unit {
    x64_emit_rex(out, true, x64_reg_is_extended(dst), false, false, false)
    out.push_u8(0x8D as u8)
    out.push_u8(x64_modrm(0 as u8, x64_reg_low3(dst), 5 as u8))
    out.push_u32_le(0 as u32)
}

micro x64_emit_call_rip_relative_mem(mut out: DataByteBuffer) -> unit {
    out.push_u8(0xFF as u8)
    out.push_u8(0x15 as u8)
    out.push_u32_le(0 as u32)
}

micro x64_emit_lea_rsp_offset(mut out: DataByteBuffer, dst: Reg64, offset: i32) -> unit {
    x64_emit_rex(out, true, x64_reg_is_extended(dst), false, false, false)
    out.push_u8(0x8D as u8)
    out.push_u8(x64_modrm(2 as u8, x64_reg_low3(dst), 4 as u8))
    out.push_u8(0x24 as u8)
    out.push_u32_le(offset as u32)
}

# `[base + offset]` 的 ModRM/SIB/disp 编码；RSP/R12 必须带 SIB，RBP/R13 的 mod=0 为 RIP 相对。
micro x64_emit_mem_operand(mut out: DataByteBuffer, reg_field: u8, base: Reg64, offset: i32) -> unit {
    let base_low: u8 = x64_reg_low3(base)
    let needs_sib: bool = base_low == 4 as u8
    let rm: u8 = if needs_sib { 4 as u8 } else { base_low }
    if offset == 0 && base_low != 5 as u8 {
        out.push_u8(x64_modrm(0 as u8, reg_field, rm))
        if needs_sib {
            out.push_u8(0x24 as u8)
        }
    }
    else if offset >= -128 && offset <= 127 {
        out.push_u8(x64_modrm(1 as u8, reg_field, rm))
        if needs_sib {
            out.push_u8(0x24 as u8)
        }
        out.push_u8(offset as u8)
    }
    else {
        out.push_u8(x64_modrm(2 as u8, reg_field, rm))
        if needs_sib {
            out.push_u8(0x24 as u8)
        }
        out.push_u32_le(offset as u32)
    }
}

micro x64_emit_mov_reg_mem_reg(mut out: DataByteBuffer, dst: Reg64, base: Reg64, offset: i32) -> unit {
    x64_emit_rex(out, true, x64_reg_is_extended(dst), false, x64_reg_is_extended(base), false)
    out.push_u8(0x8B as u8)
    x64_emit_mem_operand(out, x64_reg_low3(dst), base, offset)
}

micro x64_emit_movzx_reg_mem8(mut out: DataByteBuffer, dst: Reg64, base: Reg64, offset: i32) -> unit {
    x64_emit_rex(out, true, x64_reg_is_extended(dst), false, x64_reg_is_extended(base), false)
    out.push_u8(0x0F as u8)
    out.push_u8(0xB6 as u8)
    x64_emit_mem_operand(out, x64_reg_low3(dst), base, offset)
}

micro x64_emit_movzx_reg_mem16(mut out: DataByteBuffer, dst: Reg64, base: Reg64, offset: i32) -> unit {
    x64_emit_rex(out, true, x64_reg_is_extended(dst), false, x64_reg_is_extended(base), false)
    out.push_u8(0x0F as u8)
    out.push_u8(0xB7 as u8)
    x64_emit_mem_operand(out, x64_reg_low3(dst), base, offset)
}

micro x64_emit_movzx_reg_mem32(mut out: DataByteBuffer, dst: Reg64, base: Reg64, offset: i32) -> unit {
    x64_emit_rex(out, false, x64_reg_is_extended(dst), false, x64_reg_is_extended(base), false)
    out.push_u8(0x8B as u8)
    x64_emit_mem_operand(out, x64_reg_low3(dst), base, offset)
}

micro x64_emit_mov_mem8_reg(mut out: DataByteBuffer, base: Reg64, offset: i32, src: Reg64) -> unit {
    x64_emit_rex(out, false, x64_reg_is_extended(src), false, x64_reg_is_extended(base), x64_reg_byte_requires_rex(src))
    out.push_u8(0x88 as u8)
    x64_emit_mem_operand(out, x64_reg_low3(src), base, offset)
}

micro x64_emit_mov_mem16_reg(mut out: DataByteBuffer, base: Reg64, offset: i32, src: Reg64) -> unit {
    out.push_u8(0x66 as u8)
    x64_emit_rex(out, false, x64_reg_is_extended(src), false, x64_reg_is_extended(base), false)
    out.push_u8(0x89 as u8)
    x64_emit_mem_operand(out, x64_reg_low3(src), base, offset)
}

micro x64_emit_mov_mem32_reg(mut out: DataByteBuffer, base: Reg64, offset: i32, src: Reg64) -> unit {
    x64_emit_rex(out, false, x64_reg_is_extended(src), false, x64_reg_is_extended(base), false)
    out.push_u8(0x89 as u8)
    x64_emit_mem_operand(out, x64_reg_low3(src), base, offset)
}

micro x64_emit_mov_mem_reg_reg(mut out: DataByteBuffer, base: Reg64, offset: i32, src: Reg64) -> unit {
    x64_emit_rex(out, true, x64_reg_is_extended(src), false, x64_reg_is_extended(base), false)
    out.push_u8(0x89 as u8)
    x64_emit_mem_operand(out, x64_reg_low3(src), base, offset)
}

micro x64_emit_lea_reg_mem(mut out: DataByteBuffer, dst: Reg64, base: Reg64, offset: i32) -> unit {
    x64_emit_rex(out, true, x64_reg_is_extended(dst), false, x64_reg_is_extended(base), false)
    out.push_u8(0x8D as u8)
    x64_emit_mem_operand(out, x64_reg_low3(dst), base, offset)
}

micro x64_emit_call_reg(mut out: DataByteBuffer, reg: Reg64) -> unit {
    x64_emit_rex(out, false, false, false, x64_reg_is_extended(reg), false)
    out.push_u8(0xFF as u8)
    out.push_u8(x64_modrm(3 as u8, 2 as u8, x64_reg_low3(reg)))
}

micro x64_emit_mov_reg_rsp_offset(mut out: DataByteBuffer, dst: Reg64, offset: i32) -> unit {
    x64_emit_rex(out, true, x64_reg_is_extended(dst), false, false, false)
    out.push_u8(0x8B as u8)
    out.push_u8(x64_modrm(2 as u8, x64_reg_low3(dst), 4 as u8))
    out.push_u8(0x24 as u8)
    out.push_u32_le(offset as u32)
}

micro x64_emit_mov_rsp_offset_imm32(mut out: DataByteBuffer, offset: i32, value: i32) -> unit {
    out.push_u8(0x48 as u8)
    out.push_u8(0xC7 as u8)
    out.push_u8(0x84 as u8)
    out.push_u8(0x24 as u8)
    out.push_u32_le(offset as u32)
    out.push_u32_le(value as u32)
}

micro x64_emit_mov_mem_reg_imm32(mut out: DataByteBuffer, base: Reg64, offset: i32, value: i32) -> unit {
    x64_emit_rex(out, false, false, false, x64_reg_is_extended(base), false)
    out.push_u8(0xC7 as u8)
    x64_emit_mem_operand(out, 0 as u8, base, offset)
    out.push_u32_le(value as u32)
}

micro x64_emit_cmp_reg_imm32(mut out: DataByteBuffer, reg: Reg64, imm: i32) -> unit {
    x64_emit_rex(out, true, false, false, x64_reg_is_extended(reg), false)
    out.push_u8(0x81 as u8)
    out.push_u8(x64_modrm(3 as u8, 7 as u8, x64_reg_low3(reg)))
    out.push_u32_le(imm as u32)
}

micro x64_emit_test_reg_reg(mut out: DataByteBuffer, dst: Reg64, src: Reg64) -> unit {
    x64_emit_rex(out, true, x64_reg_is_extended(src), false, x64_reg_is_extended(dst), false)
    out.push_u8(0x85 as u8)
    out.push_u8(x64_modrm_reg_reg(dst, src))
}

micro x64_emit_jmp_rel32(mut out: DataByteBuffer) -> unit {
    out.push_u8(0xE9 as u8)
    out.push_u32_le(0 as u32)
}

micro x64_emit_call_rel32(mut out: DataByteBuffer) -> unit {
    out.push_u8(0xE8 as u8)
    out.push_u32_le(0 as u32)
}

micro x64_emit_jcc_rel32(mut out: DataByteBuffer, cc: ConditionCode) -> unit {
    out.push_u8(0x0F as u8)
    out.push_u8((0x80 as u8) + x64_condition_cc(cc))
    out.push_u32_le(0 as u32)
}

micro x64_emit_mov_rsp_offset_reg(mut out: DataByteBuffer, offset: i32, src: Reg64) -> unit {
    x64_emit_rex(out, true, x64_reg_is_extended(src), false, false, false)
    out.push_u8(0x89 as u8)
    out.push_u8(x64_modrm(2 as u8, x64_reg_low3(src), 4 as u8))
    out.push_u8(0x24 as u8)
    out.push_u32_le(offset as u32)
}

micro x64_emit_add_reg_reg(mut out: DataByteBuffer, dst: Reg64, src: Reg64) -> unit {
    x64_emit_rex(out, true, x64_reg_is_extended(src), false, x64_reg_is_extended(dst), false)
    out.push_u8(0x01 as u8)
    out.push_u8(x64_modrm_reg_reg(dst, src))
}

micro x64_emit_sub_reg_reg(mut out: DataByteBuffer, dst: Reg64, src: Reg64) -> unit {
    x64_emit_rex(out, true, x64_reg_is_extended(src), false, x64_reg_is_extended(dst), false)
    out.push_u8(0x29 as u8)
    out.push_u8(x64_modrm_reg_reg(dst, src))
}

micro x64_emit_and_reg_reg(mut out: DataByteBuffer, dst: Reg64, src: Reg64) -> unit {
    x64_emit_rex(out, true, x64_reg_is_extended(src), false, x64_reg_is_extended(dst), false)
    out.push_u8(0x21 as u8)
    out.push_u8(x64_modrm_reg_reg(dst, src))
}

micro x64_emit_or_reg_reg(mut out: DataByteBuffer, dst: Reg64, src: Reg64) -> unit {
    x64_emit_rex(out, true, x64_reg_is_extended(src), false, x64_reg_is_extended(dst), false)
    out.push_u8(0x09 as u8)
    out.push_u8(x64_modrm_reg_reg(dst, src))
}

micro x64_emit_xor_reg64(mut out: DataByteBuffer, dst: Reg64, src: Reg64) -> unit {
    x64_emit_rex(out, true, x64_reg_is_extended(src), false, x64_reg_is_extended(dst), false)
    out.push_u8(0x31 as u8)
    out.push_u8(x64_modrm_reg_reg(dst, src))
}

micro x64_emit_not_reg(mut out: DataByteBuffer, dst: Reg64) -> unit {
    x64_emit_rex(out, true, false, false, x64_reg_is_extended(dst), false)
    out.push_u8(0xF7 as u8)
    out.push_u8(x64_modrm(3 as u8, 2 as u8, x64_reg_low3(dst)))
}

micro x64_emit_shift_cl(mut out: DataByteBuffer, dst: Reg64, extension: u8) -> unit {
    x64_emit_rex(out, true, false, false, x64_reg_is_extended(dst), false)
    out.push_u8(0xD3 as u8)
    out.push_u8(x64_modrm(3 as u8, extension, x64_reg_low3(dst)))
}

micro x64_emit_div_reg(mut out: DataByteBuffer, divisor: Reg64) -> unit {
    x64_emit_rex(out, true, false, false, x64_reg_is_extended(divisor), false)
    out.push_u8(0xF7 as u8)
    out.push_u8(x64_modrm(3 as u8, 6 as u8, x64_reg_low3(divisor)))
}

micro x64_emit_imul_reg_reg(mut out: DataByteBuffer, dst: Reg64, src: Reg64) -> unit {
    x64_emit_rex(out, true, x64_reg_is_extended(dst), false, x64_reg_is_extended(src), false)
    out.push_u8(0x0F as u8)
    out.push_u8(0xAF as u8)
    out.push_u8(x64_modrm(3 as u8, x64_reg_low3(dst), x64_reg_low3(src)))
}

micro x64_emit_idiv_reg(mut out: DataByteBuffer, divisor: Reg64, wide: bool) -> unit {
    x64_emit_rex(out, wide, false, false, x64_reg_is_extended(divisor), false)
    out.push_u8(0xF7 as u8)
    out.push_u8(x64_modrm(3 as u8, 7 as u8, x64_reg_low3(divisor)))
}

micro x64_emit_cmp_reg_reg(mut out: DataByteBuffer, dst: Reg64, src: Reg64) -> unit {
    x64_emit_rex(out, true, x64_reg_is_extended(src), false, x64_reg_is_extended(dst), false)
    out.push_u8(0x39 as u8)
    out.push_u8(x64_modrm_reg_reg(dst, src))
}

# 单条 SETcc：只写低 8 位，零扩展由发射器另行选择 MOVZX。
micro x64_emit_setcc(mut out: DataByteBuffer, cc: ConditionCode, dst: Reg64) -> unit {
    x64_emit_rex(out, false, false, false, x64_reg_is_extended(dst), x64_reg_byte_requires_rex(dst))
    out.push_u8(0x0F as u8)
    out.push_u8((0x90 as u8) + x64_condition_cc(cc))
    out.push_u8(x64_modrm(3 as u8, 0 as u8, x64_reg_low3(dst)))
}

micro x64_emit_movzx_reg_reg8(mut out: DataByteBuffer, dst: Reg64, src: Reg64) -> unit {
    x64_emit_rex(out, true, x64_reg_is_extended(dst), false, x64_reg_is_extended(src), false)
    out.push_u8(0x0F as u8)
    out.push_u8(0xB6 as u8)
    out.push_u8(x64_modrm(3 as u8, x64_reg_low3(dst), x64_reg_low3(src)))
}

micro x64_emit_neg_reg(mut out: DataByteBuffer, dst: Reg64) -> unit {
    x64_emit_rex(out, true, false, false, x64_reg_is_extended(dst), false)
    out.push_u8(0xF7 as u8)
    out.push_u8(x64_modrm(3 as u8, 3 as u8, x64_reg_low3(dst)))
}

# 编码单条指令并报告相对位移字段起始偏移（若该指令含 rel32/disp32）。
micro x64_encode_instruction(instruction: X64Instruction) -> Result<X64EncodedInstruction, X64EncodingError> {
    let mut out: DataByteBuffer = data_byte_buffer()
    let mut displacement: Option<usize> = None
    match instruction {
        case SubRsp { imm }:
            match x64_emit_sub_rsp(out, imm) {
                case Fine(_): ()
                case Fail(error): return Fail(error)
            }
        case AddRsp { imm }:
            match x64_emit_add_rsp(out, imm) {
                case Fine(_): ()
                case Fail(error): return Fail(error)
            }
        case MovRegImm32 { reg, imm }: x64_emit_mov_reg_imm32(out, reg, imm)
        case MovRegImm64 { reg, imm }: x64_emit_mov_reg_imm64(out, reg, imm)
        case MovRegReg { dst, src }: x64_emit_mov_reg_reg(out, dst, src)
        case XorReg { dst, src }: x64_emit_xor_reg(out, dst, src)
        case LeaRipRelative { dst }:
            displacement = Some(out.position() + 3)
            x64_emit_lea_rip_relative(out, dst)
        case LeaRspOffset { dst, offset }: x64_emit_lea_rsp_offset(out, dst, offset)
        case MovRegMemReg { dst, base, offset }: x64_emit_mov_reg_mem_reg(out, dst, base, offset)
        case MovzxRegMem8 { dst, base, offset }: x64_emit_movzx_reg_mem8(out, dst, base, offset)
        case MovzxRegMem16 { dst, base, offset }: x64_emit_movzx_reg_mem16(out, dst, base, offset)
        case MovzxRegMem32 { dst, base, offset }: x64_emit_movzx_reg_mem32(out, dst, base, offset)
        case MovMem8Reg { base, offset, src }: x64_emit_mov_mem8_reg(out, base, offset, src)
        case MovMem16Reg { base, offset, src }: x64_emit_mov_mem16_reg(out, base, offset, src)
        case MovMem32Reg { base, offset, src }: x64_emit_mov_mem32_reg(out, base, offset, src)
        case MovMemRegReg { base, offset, src }: x64_emit_mov_mem_reg_reg(out, base, offset, src)
        case LeaRegMem { dst, base, offset }: x64_emit_lea_reg_mem(out, dst, base, offset)
        case MovRegRspOffset { dst, offset }: x64_emit_mov_reg_rsp_offset(out, dst, offset)
        case MovRspOffsetReg32 { offset, src }: x64_emit_mov_rsp_offset_reg(out, offset, src)
        case MovMemRegImm32 { base, offset, value }: x64_emit_mov_mem_reg_imm32(out, base, offset, value)
        case MovRspOffsetImm32 { offset, value }: x64_emit_mov_rsp_offset_imm32(out, offset, value)
        case AddRegReg { dst, src }: x64_emit_add_reg_reg(out, dst, src)
        case SubRegReg { dst, src }: x64_emit_sub_reg_reg(out, dst, src)
        case AndRegReg { dst, src }: x64_emit_and_reg_reg(out, dst, src)
        case OrRegReg { dst, src }: x64_emit_or_reg_reg(out, dst, src)
        case XorReg64 { dst, src }: x64_emit_xor_reg64(out, dst, src)
        case NotReg { dst }: x64_emit_not_reg(out, dst)
        case ShiftLeftCl { dst }: x64_emit_shift_cl(out, dst, 4 as u8)
        case ShiftRightArithmeticCl { dst }: x64_emit_shift_cl(out, dst, 7 as u8)
        case ShiftRightLogicalCl { dst }: x64_emit_shift_cl(out, dst, 5 as u8)
        case ImulRegReg { dst, src }: x64_emit_imul_reg_reg(out, dst, src)
        case IdivReg { divisor }: x64_emit_idiv_reg(out, divisor, true)
        case IdivReg32 { divisor }: x64_emit_idiv_reg(out, divisor, false)
        case DivReg { divisor }: x64_emit_div_reg(out, divisor)
        case Cqo: out.push_bytes([0x48, 0x99])
        case Cdq: out.push_u8(0x99 as u8)
        case CmpRegReg { dst, src }: x64_emit_cmp_reg_reg(out, dst, src)
        case Setcc { cc, dst }: x64_emit_setcc(out, cc, dst)
        case MovzxRegReg8 { dst, src }: x64_emit_movzx_reg_reg8(out, dst, src)
        case NegReg { dst }: x64_emit_neg_reg(out, dst)
        case SignExtend8: out.push_bytes([0x48, 0x0F, 0xBE, 0xC0])
        case SignExtend16: out.push_bytes([0x48, 0x0F, 0xBF, 0xC0])
        case SignExtend32: out.push_bytes([0x48, 0x63, 0xC0])
        case ZeroExtend8: out.push_bytes([0x0F, 0xB6, 0xC0])
        case ZeroExtend16: out.push_bytes([0x0F, 0xB7, 0xC0])
        case ZeroExtend32: out.push_bytes([0x89, 0xC0])
        case CmpRegImm32 { reg, imm }: x64_emit_cmp_reg_imm32(out, reg, imm)
        case TestRegReg { dst, src }: x64_emit_test_reg_reg(out, dst, src)
        case JmpRel32:
            displacement = Some(out.position() + 1)
            x64_emit_jmp_rel32(out)
        case JeRel32:
            displacement = Some(out.position() + 2)
            x64_emit_jcc_rel32(out, Equal)
        case JneRel32:
            displacement = Some(out.position() + 2)
            x64_emit_jcc_rel32(out, NotEqual)
        case JccRel32 { cc }:
            displacement = Some(out.position() + 2)
            x64_emit_jcc_rel32(out, cc)
        case CallRel32:
            displacement = Some(out.position() + 1)
            x64_emit_call_rel32(out)
        case CallRipRelativeMem:
            displacement = Some(out.position() + 2)
            x64_emit_call_rip_relative_mem(out)
        case CallReg { reg }: x64_emit_call_reg(out, reg)
        case Syscall: out.push_bytes([0x0F, 0x05])
        case Ret: out.push_u8(0xC3 as u8)
        case Ud2:
            out.push_u8(0x0F as u8)
            out.push_u8(0x0B as u8)
    }
    return Fine(X64EncodedInstruction {
        bytes: out.finish(),
        relative_displacement_offset: displacement
    })
}

micro x64_measure_instruction(instruction: X64Instruction) -> Result<usize, X64EncodingError> {
    match x64_encode_instruction(instruction) {
        case Fine(encoded):
            return Fine(encoded.bytes.length())
        case Fail(error):
            return Fail(error)
    }
}

# 解码/长度验证：识别 REX/66 前缀、0F 双字节 opcode 与 ModR/M/SIB/disp/imm 长度；
# 返回指令总长度与相对位移字段位置。未知 opcode 明确失败，不猜测吞字节。
micro x64_decode_instruction(bytes: [u8], start: usize) -> Result<X64DecodedInstruction, X64EncodingError> {
    let mut cursor: usize = start
    let mut operand16: bool = false
    let mut rex: u8 = 0 as u8
    if cursor < bytes.length() && bytes⁅cursor⁆ == 0x66 as u8 {
        operand16 = true
        cursor = cursor + 1
    }
    if cursor < bytes.length() && bytes⁅cursor⁆ >= 0x40 as u8 && bytes⁅cursor⁆ <= 0x4F as u8 {
        rex = bytes⁅cursor⁆
        cursor = cursor + 1
    }
    if cursor >= bytes.length() {
        return Fail(InvalidInstructionEncoding)
    }
    let opcode: u8 = bytes⁅cursor⁆
    cursor = cursor + 1
    let mut displacement_offset: Option<usize> = None
    let mut has_modrm: bool = false
    let mut imm_bytes: usize = 0
    if opcode == 0x0F as u8 {
        if cursor >= bytes.length() {
            return Fail(InvalidInstructionEncoding)
        }
        let second: u8 = bytes⁅cursor⁆
        cursor = cursor + 1
        if second == 0x05 as u8 || second == 0x0B as u8 {
            return Fine(X64DecodedInstruction { length: cursor - start, relative_displacement_offset: None })
        }
        if second == 0x84 as u8 || second == 0x85 as u8 || second == 0x8C as u8 || second == 0x8E as u8 || second == 0x8F as u8 || second == 0x8D as u8 || second == 0x82 as u8 || second == 0x86 as u8 || second == 0x87 as u8 || second == 0x83 as u8 {
            displacement_offset = Some(cursor)
            cursor = cursor + 4
            if cursor > bytes.length() {
                return Fail(InvalidInstructionEncoding)
            }
            return Fine(X64DecodedInstruction { length: cursor - start, relative_displacement_offset: displacement_offset })
        }
        if second == 0x94 as u8 || second == 0x95 as u8 || second == 0x9C as u8 || second == 0x9E as u8 || second == 0x9F as u8 || second == 0x9D as u8 || second == 0x92 as u8 || second == 0x96 as u8 || second == 0x97 as u8 || second == 0x93 as u8 {
            has_modrm = true
        }
        else if second == 0xB6 as u8 || second == 0xB7 as u8 || second == 0xBE as u8 || second == 0xBF as u8 || second == 0xAF as u8 {
            has_modrm = true
        }
        else {
            return Fail(InvalidInstructionEncoding)
        }
    }
    else {
        if opcode == 0x99 as u8 {
            return Fine(X64DecodedInstruction { length: cursor - start, relative_displacement_offset: None })
        }
        if opcode == 0x63 as u8 || opcode == 0x31 as u8 || opcode == 0x39 as u8 || opcode == 0x84 as u8 || opcode == 0x85 as u8 || opcode == 0x88 as u8 || opcode == 0x89 as u8 || opcode == 0x8B as u8 || opcode == 0x8D as u8 || opcode == 0x01 as u8 || opcode == 0x29 as u8 || opcode == 0x21 as u8 || opcode == 0x09 as u8 || opcode == 0xD3 as u8 || opcode == 0xF7 as u8 {
            has_modrm = true
        }
        else if opcode == 0x83 as u8 {
            has_modrm = true
            imm_bytes = 1
        }
        else if opcode == 0x81 as u8 {
            has_modrm = true
            imm_bytes = 4
        }
        else if opcode == 0xC7 as u8 {
            has_modrm = true
            imm_bytes = 4
        }
        else if opcode >= 0xB8 as u8 && opcode <= 0xBF as u8 {
            if (rex & 0x08 as u8) != 0 {
                imm_bytes = 8
            }
            else {
                imm_bytes = 4
            }
        }
        else if opcode == 0xE8 as u8 || opcode == 0xE9 as u8 {
            displacement_offset = Some(cursor)
            cursor = cursor + 4
            if cursor > bytes.length() {
                return Fail(InvalidInstructionEncoding)
            }
            return Fine(X64DecodedInstruction { length: cursor - start, relative_displacement_offset: displacement_offset })
        }
        else if opcode == 0xFF as u8 {
            has_modrm = true
        }
        else if opcode == 0xC3 as u8 {
            return Fine(X64DecodedInstruction { length: cursor - start, relative_displacement_offset: None })
        }
        else {
            return Fail(InvalidInstructionEncoding)
        }
    }
    if has_modrm {
        if cursor >= bytes.length() {
            return Fail(InvalidInstructionEncoding)
        }
        let modrm: u8 = bytes⁅cursor⁆
        cursor = cursor + 1
        let mod_bits: u8 = (modrm >> 6) & 3 as u8
        let rm: u8 = modrm & 7 as u8
        if mod_bits != 3 {
            if rm == 4 as u8 {
                if cursor >= bytes.length() {
                    return Fail(InvalidInstructionEncoding)
                }
                let sib: u8 = bytes⁅cursor⁆
                cursor = cursor + 1
                if mod_bits == 0 && (sib & 7 as u8) == 5 as u8 {
                    if displacement_offset.is_none() {
                        displacement_offset = Some(cursor)
                    }
                    cursor = cursor + 4
                }
            }
            else if mod_bits == 0 && rm == 5 as u8 {
                if displacement_offset.is_none() {
                    displacement_offset = Some(cursor)
                }
                cursor = cursor + 4
            }
            if mod_bits == 1 {
                cursor = cursor + 1
            }
            else if mod_bits == 2 {
                cursor = cursor + 4
            }
        }
    }
    cursor = cursor + imm_bytes
    if cursor > bytes.length() {
        return Fail(InvalidInstructionEncoding)
    }
    return Fine(X64DecodedInstruction {
        length: cursor - start,
        relative_displacement_offset: displacement_offset
    })
}
