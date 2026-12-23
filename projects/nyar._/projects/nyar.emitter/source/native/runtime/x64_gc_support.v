namespace nyar.emitter.native.runtime;

using nyar.emitter.native.runtime;
using std.collection.{ArrayList};
using std.data.binary.x64.{
    LabelId, label_id, X64Instruction, LeaRipRelative,
    MovRegImm32, MovRegRspOffset, MovRspOffsetReg32, Rax
};

# GC 区域描述符装配：发射器布局/描述符写入，GC 堆算法不属于本文件。
# 描述符在栈上构造：bytes / reference_offsets / reference_count 三个 qword 槽。

structure NativeOptionalLabel {
    present: bool
    label: LabelId
}

micro native_optional_label_none() -> NativeOptionalLabel {
    return NativeOptionalLabel { present: false, label: label_id(0 as u32) }
}

micro native_optional_label_some(id: LabelId) -> NativeOptionalLabel {
    return NativeOptionalLabel { present: true, label: id }
}

micro native_gc_write_region(
    desc_offset: i32,
    bytes: u32,
    reference_offsets_label: NativeOptionalLabel,
    reference_count: u32,
    mut out: ArrayList<X64Instruction>
) -> unit {
    out.push(MovRegImm32 { reg: Rax, imm: bytes })
    out.push(MovRspOffsetReg32 { offset: desc_offset, src: Rax })
    if reference_offsets_label.present {
        out.push(LeaRipRelative { dst: Rax, label: reference_offsets_label.label })
    }
    else {
        out.push(MovRegImm32 { reg: Rax, imm: 0 as u32 })
    }
    out.push(MovRspOffsetReg32 { offset: desc_offset + 8, src: Rax })
    out.push(MovRegImm32 { reg: Rax, imm: reference_count })
    out.push(MovRspOffsetReg32 { offset: desc_offset + 16, src: Rax })
}

micro native_gc_write_region_dynamic(
    desc_offset: i32,
    bytes_offset: i32,
    reference_offsets_label: NativeOptionalLabel,
    reference_count: u32,
    mut out: ArrayList<X64Instruction>
) -> unit {
    out.push(MovRegRspOffset { dst: Rax, offset: bytes_offset })
    out.push(MovRspOffsetReg32 { offset: desc_offset, src: Rax })
    if reference_offsets_label.present {
        out.push(LeaRipRelative { dst: Rax, label: reference_offsets_label.label })
    }
    else {
        out.push(MovRegImm32 { reg: Rax, imm: 0 as u32 })
    }
    out.push(MovRspOffsetReg32 { offset: desc_offset + 8, src: Rax })
    out.push(MovRegImm32 { reg: Rax, imm: reference_count })
    out.push(MovRspOffsetReg32 { offset: desc_offset + 16, src: Rax })
}