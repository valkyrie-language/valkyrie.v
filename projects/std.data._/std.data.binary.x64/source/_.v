namespace std.data.binary.x64;

using std.data.binary.x64;

using std.collection::{ArrayList};
using std.types::{Result};

# std.data.binary.x64 — x86-64 指令编码（V 侧原生后端的第二块）。
# 只拥有指令到机器码的两遍编码、标签与 fixup 记录、以及布局确定后的回填。
# 目标布局（PE/ELF）与 MIR 降低由上层拥有；本模块不读取源码、不猜测目标，也不调用宿主工具。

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

# x86-64 条件码，用于 SetccRax。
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

micro x64_setcc_opcode(cc: ConditionCode) -> u8 {
    match cc {
        case Equal: return 0x94 as u8
        case NotEqual: return 0x95 as u8
        case Less: return 0x9C as u8
        case LessEqual: return 0x9E as u8
        case Greater: return 0x9F as u8
        case GreaterEqual: return 0x9D as u8
        case Below: return 0x92 as u8
        case BelowEqual: return 0x96 as u8
        case Above: return 0x97 as u8
        case AboveEqual: return 0x93 as u8
        else: return 0x94 as u8
    }
}

# x86-64 指令 IR。偏移字段统一为 i32；内存操作数偏移在编码时截断为 disp8。
unite X64Instruction {
    [constructor]
    Label { name: utf8 }
    [constructor]
    SubRsp { imm: u32 }
    [constructor]
    AddRsp { imm: u32 }
    [constructor]
    MovRegImm32 { reg: Reg64, imm: u32 }
    [constructor]
    MovRegImm64 { reg: Reg64, imm: u64 }
    [constructor]
    MovRegReg { dst: Reg64, src: Reg64 }
    [constructor]
    XorReg { dst: Reg64, src: Reg64 }
    [constructor]
    LeaRipRelative { dst: Reg64, label: utf8 }
    LeaDataRelative { dst: Reg64, label: utf8 }
    LeaTextRelative { dst: Reg64, label: utf8 }
    [constructor]
    CallImport { slot: usize }
    [constructor]
    MovStackArgQword { value: u64 }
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
    MovMemRegImm32 { base: Reg64, offset: i32, value: u32 }
    [constructor]
    MovRspOffsetImm32 { offset: i32, value: u32 }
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
    DivReg { divisor: Reg64 }
    [constructor]
    CmpRegReg { dst: Reg64, src: Reg64 }
    [constructor]
    SetccRax { cc: ConditionCode }
    [constructor]
    NegReg { dst: Reg64 }
    SignExtend8
    SignExtend16
    SignExtend32
    ZeroExtend8
    ZeroExtend16
    ZeroExtend32
    [constructor]
    CmpRegImm32 { reg: Reg64, imm: u32 }
    [constructor]
    TestRegReg { dst: Reg64, src: Reg64 }
    [constructor]
    Je { label: utf8 }
    [constructor]
    Jne { label: utf8 }
    [constructor]
    Jmp { label: utf8 }
    [constructor]
    CallLabel { label: utf8 }
    [constructor]
    CallReg { reg: Reg64 }
    Syscall
    Ret
}

# fixup 种类。
unite X64FixupKind {
    [constructor]
    RipRelativeRData { label: utf8 }
    [constructor]
    RipRelativeData { label: utf8 }
    [constructor]
    ImportSlot { slot: usize }
    [constructor]
    TextRelative { label: utf8 }
}

structure X64Fixup {
    offset: u32
    kind: X64FixupKind
}

structure X64Label {
    name: utf8
    offset: u32
}

structure EncodedModule {
    text: [u8]
    fixups: [X64Fixup]
    labels: [X64Label]
}

# `.text` 标签指针修复记录：容器装配层在数据段指定偏移写入目标标签地址。
structure X64TextPtrFixup {
    offset: u32
    label: utf8
}

class X64ByteWriter {
    bytes: ArrayList<u8>
}

imply X64ByteWriter {
    micro push_u8(mut self, value: u8) -> unit {
        self.bytes.push(value)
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

    micro overwrite_u32_le(mut self, offset: usize, value: u32) -> unit {
        self.bytes⁅offset⁆ = (value & 255 as u32) as u8
        self.bytes⁅offset + 1⁆ = ((value >> 8) & 255 as u32) as u8
        self.bytes⁅offset + 2⁆ = ((value >> 16) & 255 as u32) as u8
        self.bytes⁅offset + 3⁆ = ((value >> 24) & 255 as u32) as u8
    }

    micro position(self) -> usize {
        return self.bytes.length()
    }

    micro finish(self) -> [u8] {
        return self.bytes.to_array()
    }
}

micro x64_byte_writer() -> X64ByteWriter {
    return X64ByteWriter { bytes: ArrayList::new(0) }
}

micro x64_emit_rex(mut out: X64ByteWriter, w: bool, r: bool, x: bool, b: bool) -> unit {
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
    if value != 0x40 as u8 {
        out.push_u8(value)
    }
}

micro x64_modrm(mod_: u8, reg: u8, rm: u8) -> u8 {
    return (mod_ << 6) | ((reg & 7 as u8) << 3) | (rm & 7 as u8)
}

micro x64_modrm_reg_reg(dst: Reg64, src: Reg64) -> u8 {
    return x64_modrm(3 as u8, x64_reg_low3(src), x64_reg_low3(dst))
}

micro x64_emit_sub_rsp(mut out: X64ByteWriter, imm: u32) -> unit {
    if imm == 0 {
        return
    }
    if imm <= 0x7F {
        out.push_u8(0x48 as u8)
        out.push_u8(0x83 as u8)
        out.push_u8(0xEC as u8)
        out.push_u8(imm as u8)
    } else {
        out.push_u8(0x48 as u8)
        out.push_u8(0x81 as u8)
        out.push_u8(0xEC as u8)
        out.push_u32_le(imm)
    }
}

micro x64_emit_add_rsp(mut out: X64ByteWriter, imm: u32) -> unit {
    if imm == 0 {
        return
    }
    if imm <= 0x7F {
        out.push_u8(0x48 as u8)
        out.push_u8(0x83 as u8)
        out.push_u8(0xC4 as u8)
        out.push_u8(imm as u8)
    } else {
        out.push_u8(0x48 as u8)
        out.push_u8(0x81 as u8)
        out.push_u8(0xC4 as u8)
        out.push_u32_le(imm)
    }
}

micro x64_emit_mov_reg_imm32(mut out: X64ByteWriter, reg: Reg64, imm: u32) -> unit {
    # `B8+rd id`：MOV r32, imm32（零扩展到 64 位）；不置 REX.W。
    x64_emit_rex(out, false, false, false, x64_reg_is_extended(reg))
    out.push_u8((0xB8 as u8) + x64_reg_low3(reg))
    out.push_u32_le(imm)
}

micro x64_emit_mov_reg_imm64(mut out: X64ByteWriter, reg: Reg64, imm: u64) -> unit {
    x64_emit_rex(out, true, false, false, x64_reg_is_extended(reg))
    out.push_u8((0xB8 as u8) + x64_reg_low3(reg))
    out.push_u64_le(imm)
}

micro x64_emit_mov_reg_reg(mut out: X64ByteWriter, dst: Reg64, src: Reg64) -> unit {
    # `89 /r`: MOV r/m64, r64 — ModRM.reg = src, ModRM.rm = dst
    x64_emit_rex(out, true, x64_reg_is_extended(src), false, x64_reg_is_extended(dst))
    out.push_u8(0x89 as u8)
    out.push_u8(x64_modrm_reg_reg(dst, src))
}

micro x64_emit_xor_reg(mut out: X64ByteWriter, dst: Reg64, src: Reg64) -> unit {
    # `31 /r`: XOR r/m32, r32 — ModRM.reg = src, ModRM.rm = dst
    x64_emit_rex(out, false, x64_reg_is_extended(src), false, x64_reg_is_extended(dst))
    out.push_u8(0x31 as u8)
    out.push_u8(x64_modrm_reg_reg(dst, src))
}

micro x64_emit_lea_rip_relative(mut out: X64ByteWriter, dst: Reg64) -> unit {
    x64_emit_rex(out, true, x64_reg_is_extended(dst), false, false)
    out.push_u8(0x8D as u8)
    out.push_u8(x64_modrm(0 as u8, x64_reg_low3(dst), 5 as u8))
    out.push_u32_le(0 as u32)
}

micro x64_emit_call_import(mut out: X64ByteWriter) -> unit {
    out.push_u8(0xFF as u8)
    out.push_u8(0x15 as u8)
    out.push_u32_le(0 as u32)
}

micro x64_emit_mov_qword_rsp32(mut out: X64ByteWriter, value: u64) -> unit {
    out.push_u8(0x48 as u8)
    out.push_u8(0xC7 as u8)
    out.push_u8(0x44 as u8)
    out.push_u8(0x24 as u8)
    out.push_u8(0x20 as u8)
    out.push_u32_le(value as u32)
}

micro x64_emit_lea_rsp_offset(mut out: X64ByteWriter, dst: Reg64, offset: i32) -> unit {
    x64_emit_rex(out, true, x64_reg_is_extended(dst), false, false)
    out.push_u8(0x8D as u8)
    # mod=10 (disp32), rm=100 (SIB), reg=dst
    out.push_u8(x64_modrm(2 as u8, x64_reg_low3(dst), 4 as u8))
    # SIB: scale=0, index=100 (none), base=100 (RSP)
    out.push_u8(0x24 as u8)
    out.push_u32_le(offset as u32)
}

# `[base + offset]` 的 ModRM/SIB/disp 编码：偏移为 0 或 8 位以内用紧凑形式，否则用 disp32。
# `base` 为 `RSP`/`R12` 时必须带 SIB（base=100）；`RBP`/`R13` 在 mod=0 下表示 RIP 相对，故强制 disp8。
micro x64_emit_mem_operand(mut out: X64ByteWriter, reg_field: u8, base: Reg64, offset: i32) -> unit {
    let base_low: u8 = x64_reg_low3(base)
    let needs_sib: bool = base_low == 4 as u8
    let rm: u8 = if needs_sib { 4 as u8 } else { base_low }
    if offset == 0 && base_low != 5 as u8 {
        out.push_u8(x64_modrm(0 as u8, reg_field, rm))
        if needs_sib {
            out.push_u8(0x24 as u8)
        }
    } else if offset >= -128 && offset <= 127 {
        out.push_u8(x64_modrm(1 as u8, reg_field, rm))
        if needs_sib {
            out.push_u8(0x24 as u8)
        }
        out.push_u8(offset as u8)
    } else {
        out.push_u8(x64_modrm(2 as u8, reg_field, rm))
        if needs_sib {
            out.push_u8(0x24 as u8)
        }
        out.push_u32_le(offset as u32)
    }
}

micro x64_emit_mov_reg_mem_reg(mut out: X64ByteWriter, dst: Reg64, base: Reg64, offset: i32) -> unit {
    x64_emit_rex(out, true, x64_reg_is_extended(dst), false, x64_reg_is_extended(base))
    out.push_u8(0x8B as u8)
    x64_emit_mem_operand(out, x64_reg_low3(dst), base, offset)
}

micro x64_emit_movzx_reg_mem8(mut out: X64ByteWriter, dst: Reg64, base: Reg64, offset: i32) -> unit {
    x64_emit_rex(out, true, x64_reg_is_extended(dst), false, x64_reg_is_extended(base))
    out.push_u8(0x0F as u8)
    out.push_u8(0xB6 as u8)
    x64_emit_mem_operand(out, x64_reg_low3(dst), base, offset)
}

micro x64_emit_movzx_reg_mem16(mut out: X64ByteWriter, dst: Reg64, base: Reg64, offset: i32) -> unit {
    x64_emit_rex(out, true, x64_reg_is_extended(dst), false, x64_reg_is_extended(base))
    out.push_u8(0x0F as u8)
    out.push_u8(0xB7 as u8)
    x64_emit_mem_operand(out, x64_reg_low3(dst), base, offset)
}

# `mov r32, r/m32` 在 x86-64 下自动把高 32 位清零。
micro x64_emit_movzx_reg_mem32(mut out: X64ByteWriter, dst: Reg64, base: Reg64, offset: i32) -> unit {
    x64_emit_rex(out, false, x64_reg_is_extended(dst), false, x64_reg_is_extended(base))
    out.push_u8(0x8B as u8)
    x64_emit_mem_operand(out, x64_reg_low3(dst), base, offset)
}

micro x64_emit_mov_mem8_reg(mut out: X64ByteWriter, base: Reg64, offset: i32, src: Reg64) -> unit {
    x64_emit_rex(out, false, x64_reg_is_extended(src), false, x64_reg_is_extended(base))
    out.push_u8(0x88 as u8)
    x64_emit_mem_operand(out, x64_reg_low3(src), base, offset)
}

micro x64_emit_mov_mem16_reg(mut out: X64ByteWriter, base: Reg64, offset: i32, src: Reg64) -> unit {
    out.push_u8(0x66 as u8)
    x64_emit_rex(out, false, x64_reg_is_extended(src), false, x64_reg_is_extended(base))
    out.push_u8(0x89 as u8)
    x64_emit_mem_operand(out, x64_reg_low3(src), base, offset)
}

micro x64_emit_mov_mem32_reg(mut out: X64ByteWriter, base: Reg64, offset: i32, src: Reg64) -> unit {
    x64_emit_rex(out, false, x64_reg_is_extended(src), false, x64_reg_is_extended(base))
    out.push_u8(0x89 as u8)
    x64_emit_mem_operand(out, x64_reg_low3(src), base, offset)
}

micro x64_emit_mov_mem_reg_reg(mut out: X64ByteWriter, base: Reg64, offset: i32, src: Reg64) -> unit {
    x64_emit_rex(out, true, x64_reg_is_extended(src), false, x64_reg_is_extended(base))
    out.push_u8(0x89 as u8)
    x64_emit_mem_operand(out, x64_reg_low3(src), base, offset)
}

micro x64_emit_lea_reg_mem(mut out: X64ByteWriter, dst: Reg64, base: Reg64, offset: i32) -> unit {
    x64_emit_rex(out, true, x64_reg_is_extended(dst), false, x64_reg_is_extended(base))
    out.push_u8(0x8D as u8)
    x64_emit_mem_operand(out, x64_reg_low3(dst), base, offset)
}

micro x64_emit_call_reg(mut out: X64ByteWriter, reg: Reg64) -> unit {
    x64_emit_rex(out, false, false, false, x64_reg_is_extended(reg))
    out.push_u8(0xFF as u8)
    out.push_u8(x64_modrm(3 as u8, 2 as u8, x64_reg_low3(reg)))
}

micro x64_emit_mov_reg_rsp_offset(mut out: X64ByteWriter, dst: Reg64, offset: i32) -> unit {
    x64_emit_rex(out, true, x64_reg_is_extended(dst), false, false)
    out.push_u8(0x8B as u8)
    out.push_u8(x64_modrm(2 as u8, x64_reg_low3(dst), 4 as u8))
    out.push_u8(0x24 as u8)
    out.push_u32_le(offset as u32)
}

micro x64_emit_mov_rsp_offset_imm32(mut out: X64ByteWriter, offset: i32, value: u32) -> unit {
    out.push_u8(0x48 as u8)
    out.push_u8(0xC7 as u8)
    out.push_u8(0x84 as u8)
    out.push_u8(0x24 as u8)
    out.push_u32_le(offset as u32)
    out.push_u32_le(value)
}

micro x64_emit_mov_mem_reg_imm32(mut out: X64ByteWriter, base: Reg64, offset: i32, value: u32) -> unit {
    x64_emit_rex(out, false, false, false, x64_reg_is_extended(base))
    out.push_u8(0xC7 as u8)
    x64_emit_mem_operand(out, 0 as u8, base, offset)
    out.push_u32_le(value)
}

micro x64_emit_cmp_reg_imm32(mut out: X64ByteWriter, reg: Reg64, imm: u32) -> unit {
    x64_emit_rex(out, true, false, false, x64_reg_is_extended(reg))
    out.push_u8(0x81 as u8)
    out.push_u8(x64_modrm(3 as u8, 7 as u8, x64_reg_low3(reg)))
    out.push_u32_le(imm)
}

micro x64_emit_test_reg_reg(mut out: X64ByteWriter, dst: Reg64, src: Reg64) -> unit {
    x64_emit_rex(out, true, x64_reg_is_extended(src), false, x64_reg_is_extended(dst))
    out.push_u8(0x85 as u8)
    out.push_u8(x64_modrm_reg_reg(dst, src))
}

micro x64_emit_jmp_rel32(mut out: X64ByteWriter) -> unit {
    out.push_u8(0xE9 as u8)
    out.push_u32_le(0 as u32)
}

micro x64_emit_call_rel32(mut out: X64ByteWriter) -> unit {
    out.push_u8(0xE8 as u8)
    out.push_u32_le(0 as u32)
}

micro x64_emit_jcc_rel32(mut out: X64ByteWriter, condition: u8) -> unit {
    out.push_u8(0x0F as u8)
    out.push_u8(condition)
    out.push_u32_le(0 as u32)
}

# `mov qword [rsp + disp32], src`（64 位写，与 64 位加载对称）。
micro x64_emit_mov_rsp_offset_reg32(mut out: X64ByteWriter, offset: i32, src: Reg64) -> unit {
    x64_emit_rex(out, true, x64_reg_is_extended(src), false, false)
    out.push_u8(0x89 as u8)
    out.push_u8(x64_modrm(2 as u8, x64_reg_low3(src), 4 as u8))
    out.push_u8(0x24 as u8)
    out.push_u32_le(offset as u32)
}

micro x64_emit_add_reg_reg(mut out: X64ByteWriter, dst: Reg64, src: Reg64) -> unit {
    x64_emit_rex(out, true, x64_reg_is_extended(src), false, x64_reg_is_extended(dst))
    out.push_u8(0x01 as u8)
    out.push_u8(x64_modrm_reg_reg(dst, src))
}

micro x64_emit_sub_reg_reg(mut out: X64ByteWriter, dst: Reg64, src: Reg64) -> unit {
    x64_emit_rex(out, true, x64_reg_is_extended(src), false, x64_reg_is_extended(dst))
    out.push_u8(0x29 as u8)
    out.push_u8(x64_modrm_reg_reg(dst, src))
}

micro x64_emit_and_reg_reg(mut out: X64ByteWriter, dst: Reg64, src: Reg64) -> unit {
    x64_emit_rex(out, true, x64_reg_is_extended(src), false, x64_reg_is_extended(dst))
    out.push_u8(0x21 as u8)
    out.push_u8(x64_modrm_reg_reg(dst, src))
}

micro x64_emit_or_reg_reg(mut out: X64ByteWriter, dst: Reg64, src: Reg64) -> unit {
    x64_emit_rex(out, true, x64_reg_is_extended(src), false, x64_reg_is_extended(dst))
    out.push_u8(0x09 as u8)
    out.push_u8(x64_modrm_reg_reg(dst, src))
}

micro x64_emit_xor_reg64(mut out: X64ByteWriter, dst: Reg64, src: Reg64) -> unit {
    x64_emit_rex(out, true, x64_reg_is_extended(src), false, x64_reg_is_extended(dst))
    out.push_u8(0x31 as u8)
    out.push_u8(x64_modrm_reg_reg(dst, src))
}

micro x64_emit_not_reg(mut out: X64ByteWriter, dst: Reg64) -> unit {
    x64_emit_rex(out, true, false, false, x64_reg_is_extended(dst))
    out.push_u8(0xF7 as u8)
    out.push_u8(x64_modrm(3 as u8, 2 as u8, x64_reg_low3(dst)))
}

# 移位量取自 `CL`，`extension` 为 `D3 /extension` 的操作码扩展位。
micro x64_emit_shift_cl(mut out: X64ByteWriter, dst: Reg64, extension: u8) -> unit {
    x64_emit_rex(out, true, false, false, x64_reg_is_extended(dst))
    out.push_u8(0xD3 as u8)
    out.push_u8(x64_modrm(3 as u8, extension, x64_reg_low3(dst)))
}

micro x64_emit_div_reg(mut out: X64ByteWriter, divisor: Reg64) -> unit {
    # `xor edx, edx` 清零高半部，再 `div r/m64`（商在 RAX，余数在 RDX）。
    out.push_u8(0x31 as u8)
    out.push_u8(0xD2 as u8)
    x64_emit_rex(out, true, false, false, x64_reg_is_extended(divisor))
    out.push_u8(0xF7 as u8)
    out.push_u8(x64_modrm(3 as u8, 6 as u8, x64_reg_low3(divisor)))
}

micro x64_emit_imul_reg_reg(mut out: X64ByteWriter, dst: Reg64, src: Reg64) -> unit {
    x64_emit_rex(out, true, x64_reg_is_extended(dst), false, x64_reg_is_extended(src))
    out.push_u8(0x0F as u8)
    out.push_u8(0xAF as u8)
    out.push_u8(x64_modrm(3 as u8, x64_reg_low3(dst), x64_reg_low3(src)))
}

# `cqo; idiv divisor`（64 位有符号除法）。
micro x64_emit_idiv_reg(mut out: X64ByteWriter, divisor: Reg64) -> unit {
    out.push_u8(0x48 as u8)
    out.push_u8(0x99 as u8)
    x64_emit_rex(out, true, false, false, x64_reg_is_extended(divisor))
    out.push_u8(0xF7 as u8)
    out.push_u8(x64_modrm(3 as u8, 7 as u8, x64_reg_low3(divisor)))
}

micro x64_emit_cmp_reg_reg(mut out: X64ByteWriter, dst: Reg64, src: Reg64) -> unit {
    x64_emit_rex(out, true, x64_reg_is_extended(src), false, x64_reg_is_extended(dst))
    out.push_u8(0x39 as u8)
    out.push_u8(x64_modrm_reg_reg(dst, src))
}

# `setcc al; movzx rax, al`（将比较结果转为 0/1 存入 RAX）。
micro x64_emit_setcc_rax(mut out: X64ByteWriter, cc: ConditionCode) -> unit {
    out.push_u8(0x0F as u8)
    out.push_u8(x64_setcc_opcode(cc))
    out.push_u8(0xC0 as u8)
    out.push_u8(0x48 as u8)
    out.push_u8(0x0F as u8)
    out.push_u8(0xB6 as u8)
    out.push_u8(0xC0 as u8)
}

micro x64_emit_neg_reg(mut out: X64ByteWriter, dst: Reg64) -> unit {
    x64_emit_rex(out, true, false, false, x64_reg_is_extended(dst))
    out.push_u8(0xF7 as u8)
    out.push_u8(x64_modrm(3 as u8, 3 as u8, x64_reg_low3(dst)))
}

micro x64_label_offset(labels: [X64Label], name: utf8) -> i32 {
    let mut index: usize = 0
    while index < labels.length() {
        if labels⁅index⁆.name == name {
            return labels⁅index⁆.offset as i32
        }
        index = index + 1
    }
    return -1
}

micro x64_set_label(mut labels: ArrayList<X64Label>, name: utf8, offset: u32) -> unit {
    let mut index: usize = 0
    while index < labels.length() {
        if labels⁅index⁆.name == name {
            labels⁅index⁆ = X64Label { name: name, offset: offset }
            return
        }
        index = index + 1
    }
    labels.push(X64Label { name: name, offset: offset })
}

structure X64LabelIndex {
    keys: [utf8]
    values: [i32]
    capacity: usize
}

micro x64_label_hash(text: utf8) -> usize {
    let length: usize = text.byte_length()
    let mut hash: usize = 2166136261
    let mut index: usize = 0
    while index < length {
        hash = hash ^ (text.byte_at(index) as usize)
        hash = hash * 16777619
        index = index + 1
    }
    return hash
}

micro x64_label_index_new(hint: usize) -> X64LabelIndex {
    let mut capacity: usize = 16
    while capacity < hint * 2 + 8 {
        capacity = capacity * 2
    }
    let mut keys: ArrayList<utf8> = ArrayList::new(capacity)
    let mut values: ArrayList<i32> = ArrayList::new(capacity)
    let mut index: usize = 0
    while index < capacity {
        keys.push("")
        values.push(-1)
        index = index + 1
    }
    return X64LabelIndex {
        keys: keys.to_array(),
        values: values.to_array(),
        capacity: capacity
    }
}

micro x64_label_index_get(index: X64LabelIndex, name: utf8) -> i32 {
    if name.length() == 0 || index.capacity == 0 {
        return -1
    }
    let mut slot: usize = x64_label_hash(name) % index.capacity
    let mut probes: usize = 0
    while probes < index.capacity {
        let current: utf8 = index.keys⁅slot⁆
        if current.length() == 0 {
            return -1
        }
        if current == name {
            return index.values⁅slot⁆
        }
        slot = (slot + 1) % index.capacity
        probes = probes + 1
    }
    return -1
}

micro x64_label_index_put(index: X64LabelIndex, name: utf8, value: i32) -> X64LabelIndex {
    if name.length() == 0 || index.capacity == 0 {
        return index
    }
    let mut slot: usize = x64_label_hash(name) % index.capacity
    let mut probes: usize = 0
    while probes < index.capacity {
        let current: utf8 = index.keys⁅slot⁆
        if current.length() == 0 || current == name {
            index.keys⁅slot⁆ = name
            index.values⁅slot⁆ = value
            return index
        }
        slot = (slot + 1) % index.capacity
        probes = probes + 1
    }
    return index
}

class X64Encoder {
    instructions: ArrayList<X64Instruction>
}

imply X64Encoder {
    micro push(mut self, instruction: X64Instruction) -> unit {
        self.instructions.push(instruction)
    }

    # 第一遍编码：记录标签与 fixup，不解析跨节地址。
    micro finish(self) -> EncodedModule {
        let mut out: X64ByteWriter = x64_byte_writer()
        let mut fixups: ArrayList<X64Fixup> = ArrayList::new(0)
        let mut labels: ArrayList<X64Label> = ArrayList::new(0)
        let mut label_indices: X64LabelIndex = x64_label_index_new(self.instructions.length())
        let mut index: usize = 0
        while index < self.instructions.length() {
            let instruction: X64Instruction = self.instructions⁅index⁆
            match instruction {
                case Label { name }:
                    let position: u32 = out.position() as u32
                    let existing: i32 = x64_label_index_get(label_indices, name)
                    if existing >= 0 {
                        let slot: usize = existing as usize
                        labels⁅slot⁆ = X64Label { name: name, offset: position }
                    }
                    else {
                        let slot: i32 = labels.length() as i32
                        labels.push(X64Label { name: name, offset: position })
                        label_indices = x64_label_index_put(label_indices, name, slot)
                    }
                case SubRsp { imm }:
                    x64_emit_sub_rsp(out, imm)
                case AddRsp { imm }:
                    x64_emit_add_rsp(out, imm)
                case MovRegImm32 { reg, imm }:
                    x64_emit_mov_reg_imm32(out, reg, imm)
                case MovRegImm64 { reg, imm }:
                    x64_emit_mov_reg_imm64(out, reg, imm)
                case MovRegReg { dst, src }:
                    x64_emit_mov_reg_reg(out, dst, src)
                case XorReg { dst, src }:
                    x64_emit_xor_reg(out, dst, src)
                case LeaRipRelative { dst, label }:
                    let offset: u32 = out.position() as u32
                    x64_emit_lea_rip_relative(out, dst)
                    fixups.push(X64Fixup {
                        offset: offset + 3 as u32,
                        kind: RipRelativeRData { label: label }
                    })
                case LeaDataRelative { dst, label }:
                    let offset: u32 = out.position() as u32
                    x64_emit_lea_rip_relative(out, dst)
                    fixups.push(X64Fixup {
                        offset: offset + 3 as u32,
                        kind: RipRelativeData { label: label }
                    })
                case LeaTextRelative { dst, label }:
                    let offset: u32 = out.position() as u32
                    x64_emit_lea_rip_relative(out, dst)
                    fixups.push(X64Fixup {
                        offset: offset + 3 as u32,
                        kind: TextRelative { label: label }
                    })
                case CallImport { slot }:
                    let offset: u32 = out.position() as u32
                    x64_emit_call_import(out)
                    fixups.push(X64Fixup {
                        offset: offset + 2 as u32,
                        kind: ImportSlot { slot: slot }
                    })
                case MovStackArgQword { value }:
                    x64_emit_mov_qword_rsp32(out, value)
                case LeaRspOffset { dst, offset }:
                    x64_emit_lea_rsp_offset(out, dst, offset)
                case MovRegMemReg { dst, base, offset }:
                    x64_emit_mov_reg_mem_reg(out, dst, base, offset)
                case MovzxRegMem8 { dst, base, offset }:
                    x64_emit_movzx_reg_mem8(out, dst, base, offset)
                case MovzxRegMem16 { dst, base, offset }:
                    x64_emit_movzx_reg_mem16(out, dst, base, offset)
                case MovzxRegMem32 { dst, base, offset }:
                    x64_emit_movzx_reg_mem32(out, dst, base, offset)
                case MovMem8Reg { base, offset, src }:
                    x64_emit_mov_mem8_reg(out, base, offset, src)
                case MovMem16Reg { base, offset, src }:
                    x64_emit_mov_mem16_reg(out, base, offset, src)
                case MovMem32Reg { base, offset, src }:
                    x64_emit_mov_mem32_reg(out, base, offset, src)
                case MovMemRegReg { base, offset, src }:
                    x64_emit_mov_mem_reg_reg(out, base, offset, src)
                case LeaRegMem { dst, base, offset }:
                    x64_emit_lea_reg_mem(out, dst, base, offset)
                case MovRegRspOffset { dst, offset }:
                    x64_emit_mov_reg_rsp_offset(out, dst, offset)
                case MovRspOffsetImm32 { offset, value }:
                    x64_emit_mov_rsp_offset_imm32(out, offset, value)
                case MovMemRegImm32 { base, offset, value }:
                    x64_emit_mov_mem_reg_imm32(out, base, offset, value)
                case MovRspOffsetReg32 { offset, src }:
                    x64_emit_mov_rsp_offset_reg32(out, offset, src)
                case AddRegReg { dst, src }:
                    x64_emit_add_reg_reg(out, dst, src)
                case SubRegReg { dst, src }:
                    x64_emit_sub_reg_reg(out, dst, src)
                case AndRegReg { dst, src }:
                    x64_emit_and_reg_reg(out, dst, src)
                case OrRegReg { dst, src }:
                    x64_emit_or_reg_reg(out, dst, src)
                case XorReg64 { dst, src }:
                    x64_emit_xor_reg64(out, dst, src)
                case NotReg { dst }:
                    x64_emit_not_reg(out, dst)
                case ShiftLeftCl { dst }:
                    x64_emit_shift_cl(out, dst, 4 as u8)
                case ShiftRightArithmeticCl { dst }:
                    x64_emit_shift_cl(out, dst, 7 as u8)
                case ShiftRightLogicalCl { dst }:
                    x64_emit_shift_cl(out, dst, 5 as u8)
                case ImulRegReg { dst, src }:
                    x64_emit_imul_reg_reg(out, dst, src)
                case IdivReg { divisor }:
                    x64_emit_idiv_reg(out, divisor)
                case DivReg { divisor }:
                    x64_emit_div_reg(out, divisor)
                case CmpRegReg { dst, src }:
                    x64_emit_cmp_reg_reg(out, dst, src)
                case SetccRax { cc }:
                    x64_emit_setcc_rax(out, cc)
                case NegReg { dst }:
                    x64_emit_neg_reg(out, dst)
                case SignExtend8:
                    out.push_bytes([0x48, 0x0F, 0xBE, 0xC0])
                case SignExtend16:
                    out.push_bytes([0x48, 0x0F, 0xBF, 0xC0])
                case SignExtend32:
                    out.push_bytes([0x48, 0x63, 0xC0])
                case ZeroExtend8:
                    out.push_bytes([0x0F, 0xB6, 0xC0])
                case ZeroExtend16:
                    out.push_bytes([0x0F, 0xB7, 0xC0])
                case ZeroExtend32:
                    out.push_bytes([0x89, 0xC0])
                case CmpRegImm32 { reg, imm }:
                    x64_emit_cmp_reg_imm32(out, reg, imm)
                case TestRegReg { dst, src }:
                    x64_emit_test_reg_reg(out, dst, src)
                case Je { label }:
                    let offset: u32 = out.position() as u32
                    x64_emit_jcc_rel32(out, 0x84 as u8)
                    fixups.push(X64Fixup {
                        offset: offset + 2 as u32,
                        kind: TextRelative { label: label }
                    })
                case Jne { label }:
                    let offset: u32 = out.position() as u32
                    x64_emit_jcc_rel32(out, 0x85 as u8)
                    fixups.push(X64Fixup {
                        offset: offset + 2 as u32,
                        kind: TextRelative { label: label }
                    })
                case Jmp { label }:
                    let offset: u32 = out.position() as u32
                    x64_emit_jmp_rel32(out)
                    fixups.push(X64Fixup {
                        offset: offset + 1 as u32,
                        kind: TextRelative { label: label }
                    })
                case CallLabel { label }:
                    let offset: u32 = out.position() as u32
                    x64_emit_call_rel32(out)
                    fixups.push(X64Fixup {
                        offset: offset + 1 as u32,
                        kind: TextRelative { label: label }
                    })
                case CallReg { reg }:
                    x64_emit_call_reg(out, reg)
                case Syscall:
                    out.push_u8(0x0F as u8)
                    out.push_u8(0x05 as u8)
                case Ret:
                    out.push_u8(0xC3 as u8)
                else:
                    ()
            }
            index = index + 1
        }
        return EncodedModule {
            text: out.finish(),
            fixups: fixups.to_array(),
            labels: labels.to_array()
        }
    }
}

micro x64_encoder() -> X64Encoder {
    return X64Encoder { instructions: ArrayList::new(0) }
}

micro x64_encode(instructions: [X64Instruction]) -> EncodedModule {
    let mut encoder: X64Encoder = x64_encoder()
    let mut index: usize = 0
    while index < instructions.length() {
        encoder.push(instructions⁅index⁆)
        index = index + 1
    }
    return encoder.finish()
}

# 应用 fixup：给定 `.text` rva、`.rdata`/`.data` 标签偏移与基址、IAT rva 列表。
micro x64_apply_fixups(
    module: EncodedModule,
    text_rva: u32,
    rdata_offsets: [X64Label],
    rdata_rva: u32,
    data_offsets: [X64Label],
    data_rva: u32,
    iat_rvas: [u32]
) -> Result<[u8], utf8> {
    let mut out: X64ByteWriter = x64_byte_writer()
    out.push_bytes(module.text)
    let min_disp: i64 = 0 - 2147483647 - 1
    let max_disp: i64 = 2147483647
    let mut text_labels: X64LabelIndex = x64_label_index_new(module.labels.length())
    let mut text_label_index: usize = 0
    while text_label_index < module.labels.length() {
        let label: X64Label = module.labels⁅text_label_index⁆
        if x64_label_index_get(text_labels, label.name) < 0 {
            text_labels = x64_label_index_put(text_labels, label.name, label.offset as i32)
        }
        text_label_index = text_label_index + 1
    }
    let mut rdata_label_map: X64LabelIndex = x64_label_index_new(rdata_offsets.length())
    let mut rdata_label_index: usize = 0
    while rdata_label_index < rdata_offsets.length() {
        let label: X64Label = rdata_offsets⁅rdata_label_index⁆
        if x64_label_index_get(rdata_label_map, label.name) < 0 {
            rdata_label_map = x64_label_index_put(rdata_label_map, label.name, label.offset as i32)
        }
        rdata_label_index = rdata_label_index + 1
    }
    let mut data_label_map: X64LabelIndex = x64_label_index_new(data_offsets.length())
    let mut data_label_index: usize = 0
    while data_label_index < data_offsets.length() {
        let label: X64Label = data_offsets⁅data_label_index⁆
        if x64_label_index_get(data_label_map, label.name) < 0 {
            data_label_map = x64_label_index_put(data_label_map, label.name, label.offset as i32)
        }
        data_label_index = data_label_index + 1
    }
    let mut index: usize = 0
    while index < module.fixups.length() {
        let fixup: X64Fixup = module.fixups⁅index⁆
        match fixup.kind {
            case RipRelativeRData { label }:
                let target_offset: i32 = x64_label_index_get(rdata_label_map, label)
                if target_offset < 0 {
                    return Fail("缺少 .rdata 标签：" ++ label)
                }
                let instr_end: u32 = fixup.offset + 4 as u32
                let target_rva: u32 = rdata_rva + target_offset as u32
                let rip: u32 = text_rva + instr_end
                let delta: i64 = target_rva as i64 - rip as i64
                if delta < min_disp || delta > max_disp {
                    return Fail(".rdata rip-relative 溢出")
                }
                out.overwrite_u32_le(fixup.offset as usize, (delta as i32) as u32)
            case RipRelativeData { label }:
                let target_offset: i32 = x64_label_index_get(data_label_map, label)
                if target_offset < 0 {
                    return Fail("缺少 .data 标签：" ++ label)
                }
                let instr_end: u32 = fixup.offset + 4 as u32
                let target_rva: u32 = data_rva + target_offset as u32
                let rip: u32 = text_rva + instr_end
                let delta: i64 = target_rva as i64 - rip as i64
                if delta < min_disp || delta > max_disp {
                    return Fail(".data rip-relative 溢出")
                }
                out.overwrite_u32_le(fixup.offset as usize, (delta as i32) as u32)
            case ImportSlot { slot }:
                if slot >= iat_rvas.length() {
                    return Fail("导入槽不存在：{slot}")
                }
                let iat_rva: u32 = iat_rvas⁅slot⁆
                let instr_end: u32 = fixup.offset + 4 as u32
                let rip: u32 = text_rva + instr_end
                let delta: i64 = iat_rva as i64 - rip as i64
                if delta < min_disp || delta > max_disp {
                    return Fail("IAT rip-relative 溢出")
                }
                out.overwrite_u32_le(fixup.offset as usize, (delta as i32) as u32)
            case TextRelative { label }:
                let target_offset: i32 = x64_label_index_get(text_labels, label)
                if target_offset < 0 {
                    return Fail("缺少 .text 标签：" ++ label)
                }
                # 目标与下一条指令同处 `.text`，节基址相消，直接用节内偏移求差。
                let instr_end: u32 = fixup.offset + 4 as u32
                let delta: i64 = target_offset as i64 - instr_end as i64
                if delta < min_disp || delta > max_disp {
                    return Fail(".text 相对跳转溢出")
                }
                out.overwrite_u32_le(fixup.offset as usize, (delta as i32) as u32)
            else:
                ()
        }
        index = index + 1
    }
    return Fine(out.finish())
}
