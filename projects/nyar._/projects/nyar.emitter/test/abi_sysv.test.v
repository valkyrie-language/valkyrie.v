namespace nyar.emitter.native.x64.abi.sysv;

using nyar.emitter.native.x64.abi.{X64ParamPlacement, X64CallLayout, Register, Stack};
using nyar.emitter.native.x64.abi.sysv.{SysVAbi, sysv_abi, sysv_call_layout_for_count, sysv_find_placement};
using std.data.binary.x64.{Reg64, Rdi, Rsi, Rdx, Rcx, R8, R9};
using std.types.{Option, Some, None};

# System V AMD64 ABI 单元复核：六个整型参数寄存器、无影子空间、第 7 个参数入口偏移。

micro sysv_test_reg_is(expected: Reg64, actual: Reg64) -> bool {
    match expected {
        case Rdi:
            match actual {
                case Rdi: true
                case _: false
            }
        case Rsi:
            match actual {
                case Rsi: true
                case _: false
            }
        case Rdx:
            match actual {
                case Rdx: true
                case _: false
            }
        case Rcx:
            match actual {
                case Rcx: true
                case _: false
            }
        case R8:
            match actual {
                case R8: true
                case _: false
            }
        case R9:
            match actual {
                case R9: true
                case _: false
            }
        case _:
            false
    }
}

micro sysv_test_placement_reg(placement: X64ParamPlacement) -> Option<Reg64> {
    match placement {
        case Register { reg }:
            return Some(reg)
        case Stack { entry_rsp_offset }:
            return None
    }
}

micro sysv_test_stack_offset(placement: X64ParamPlacement) -> Option<i32> {
    match placement {
        case Register { reg }:
            return None
        case Stack { entry_rsp_offset }:
            return Some(entry_rsp_offset)
    }
}

[test]
micro test_sysv_six_integer_parameters_use_gp_registers() -> unit {
    let abi: SysVAbi = sysv_abi()
    let layout: X64CallLayout = sysv_call_layout_for_count(abi, 6 as usize)
    if layout.placements.length() != 6 as usize {
        panic("SysV 六个整型参数应全部落在寄存器")
    }
    let p0: Option<Reg64> = sysv_test_placement_reg(layout.placements⁅0⁆)
    let p1: Option<Reg64> = sysv_test_placement_reg(layout.placements⁅1⁆)
    let p2: Option<Reg64> = sysv_test_placement_reg(layout.placements⁅2⁆)
    let p3: Option<Reg64> = sysv_test_placement_reg(layout.placements⁅3⁆)
    let p4: Option<Reg64> = sysv_test_placement_reg(layout.placements⁅4⁆)
    let p5: Option<Reg64> = sysv_test_placement_reg(layout.placements⁅5⁆)
    match p0 { case Some(reg): if !sysv_test_reg_is(Rdi, reg) { panic("第 1 参数应在 RDI") } case None: panic("第 1 参数应在寄存器") }
    match p1 { case Some(reg): if !sysv_test_reg_is(Rsi, reg) { panic("第 2 参数应在 RSI") } case None: panic("第 2 参数应在寄存器") }
    match p2 { case Some(reg): if !sysv_test_reg_is(Rdx, reg) { panic("第 3 参数应在 RDX") } case None: panic("第 3 参数应在寄存器") }
    match p3 { case Some(reg): if !sysv_test_reg_is(Rcx, reg) { panic("第 4 参数应在 RCX") } case None: panic("第 4 参数应在寄存器") }
    match p4 { case Some(reg): if !sysv_test_reg_is(R8, reg) { panic("第 5 参数应在 R8") } case None: panic("第 5 参数应在寄存器") }
    match p5 { case Some(reg): if !sysv_test_reg_is(R9, reg) { panic("第 6 参数应在 R9") } case None: panic("第 6 参数应在寄存器") }
    if layout.shadow_space_bytes != 0 {
        panic("SysV 无影子空间")
    }
    if layout.stack_argument_bytes != 0 || layout.stack_area_bytes != 0 {
        panic("六个寄存器参数不应预留栈实参区")
    }
}

[test]
micro test_sysv_seventh_and_eighth_parameters_stack_offsets() -> unit {
    let abi: SysVAbi = sysv_abi()
    let layout: X64CallLayout = sysv_call_layout_for_count(abi, 8 as usize)
    if layout.placements.length() != 8 as usize {
        panic("八个参数应产生八个位置")
    }
    match sysv_test_stack_offset(layout.placements⁅6⁆) {
        case Some(offset):
            if offset != 8 { panic("第 7 参数入口偏移应为 entry_rsp+8") }
        case None:
            panic("第 7 参数应在栈上")
    }
    match sysv_test_stack_offset(layout.placements⁅7⁆) {
        case Some(offset):
            if offset != 16 { panic("第 8 参数入口偏移应为 entry_rsp+16") }
        case None:
            panic("第 8 参数应在栈上")
    }
    if layout.shadow_space_bytes != 0 {
        panic("SysV 无影子空间")
    }
    if layout.stack_argument_bytes != 16 {
        panic("两个栈参数应占 16 字节实参区")
    }
    if layout.stack_area_bytes != 16 {
        panic("栈实参区应按 16 字节对齐")
    }
}

[test]
micro test_sysv_zero_parameters_has_no_stack_area() -> unit {
    let abi: SysVAbi = sysv_abi()
    let layout: X64CallLayout = sysv_call_layout_for_count(abi, 0 as usize)
    if layout.placements.length() != 0 {
        panic("零参数不应产生位置")
    }
    if layout.shadow_space_bytes != 0 || layout.stack_argument_bytes != 0 || layout.stack_area_bytes != 0 {
        panic("零参数不应预留影子空间或栈区")
    }
}

[test]
micro test_sysv_find_placement_out_of_range_is_none() -> unit {
    let abi: SysVAbi = sysv_abi()
    let layout: X64CallLayout = sysv_call_layout_for_count(abi, 1 as usize)
    match sysv_find_placement(layout, 1 as usize) {
        case Some(_): panic("越界参数索引应返回 None")
        case None: ()
    }
}
