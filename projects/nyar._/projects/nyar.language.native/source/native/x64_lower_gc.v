namespace nyar.language.native.mir;

using nyar.language.native.mir;
using nyar.language.valkyrie.mir;

using std.collection.{ArrayList};
using std.data.text.valkyrie;
using std.data.binary.x64.{X64Instruction, Label, LeaDataRelative, LeaRspOffset, LeaRipRelative};
using std.data.binary.x64.{SubRsp, AddRsp, MovRegImm32, MovRegReg, MovRegMemReg, MovMemRegReg, MovMemRegImm32};
using std.data.binary.x64.{MovRegRspOffset, MovRspOffsetReg32, MovRspOffsetImm32, CmpRegImm32, CmpRegReg};
using std.data.binary.x64.{TestRegReg, XorReg, AddRegReg, SubRegReg, AndRegReg, ImulRegReg};
using std.data.binary.x64.{ShiftLeftCl, SetccRax, Je, Jne, Jmp, CallLabel, CallImport, Ret};
using std.data.binary.x64.{Reg64, Rax, Rcx, Rdx, R8, R9, R10, R11, Rbx, Rsp, R12, R13, R14, R15, Rsi, Rdi};
using std.data.binary.x64.{ConditionCode, Above, AboveEqual, Below, LabelId};

# 原生目标共享托管堆 ABI 合同（v0）。
# 运行期服务编入本映像的 `.text` 节，由 `gc:*` 内部标签提供；PE 只导入系统
# `kernel32.dll` 的进程堆原语（GetProcessHeap/HeapAlloc/HeapFree），不依赖
# 额外运行时 DLL。堆句柄保存在 `.data` 节 `__gc_heap` 槽中，首次进入时懒创建；
# 对象分配统一走 `gc:allocate`，根通过每个函数的根帧发布，回收只在显式安全点触发。
#
# 堆布局（均为 64 位槽）：
#   0 hHeap  8 frame_top  16 objects  24 allocated  32 live  40 collected
#   48 bytes_live  56 bytes_allocated  64 mark_base  72 mark_cap  80 mark_len
# 根帧：0 prev  8 slot_count  16 slots...
# 对象头（位于返回指针 `payload` 之前 80 字节）：
#   -80 next  -72 bytes  -64 prefix_bytes  -56 refs  -48 ref_count
#   -40 elem_refs  -32 elem_ref_count  -24 elem_count  -16 elem_bytes  -8 mark
# 对象负载从偏移 0 开始，与 MIR 结构/数组布局一致；标记清扫非移动。

micro x64_lower_gc_heap_label(state: X64LowerState) -> LabelId {
    return state.gc_heap_label
}

micro x64_lower_gc_create_label(state: X64LowerState) -> LabelId {
    return state.gc_create_label
}

micro x64_lower_gc_destroy_label(state: X64LowerState) -> LabelId {
    return state.gc_destroy_label
}

micro x64_lower_gc_push_frame_label(state: X64LowerState) -> LabelId {
    return state.gc_push_frame_label
}

micro x64_lower_gc_set_root_label(state: X64LowerState) -> LabelId {
    return state.gc_set_root_label
}

micro x64_lower_gc_pop_frame_label(state: X64LowerState) -> LabelId {
    return state.gc_pop_frame_label
}

micro x64_lower_gc_allocate_label(state: X64LowerState) -> LabelId {
    return state.gc_allocate_label
}

micro x64_lower_gc_collect_label(state: X64LowerState) -> LabelId {
    return state.gc_collect_label
}

micro x64_lower_gc_stats_label_fn(state: X64LowerState) -> LabelId {
    return state.gc_stats_label_entry
}

micro x64_lower_gc_mark_push_label(state: X64LowerState) -> LabelId {
    return state.gc_mark_push_label
}

# 懒创建堆句柄：`__gc_heap` 为空时调用 `gc:create` 并写回 `.data` 槽。
micro x64_lower_gc_ensure_heap(state: X64LowerState, mut out: ArrayList<X64Instruction>) -> unit {
    if state.gc_context_register {
        return
    }
    let heap_label: LabelId = x64_lower_gc_heap_label(state)
    x64_lower_add_data_slot(state, heap_label)
    let ready_label: LabelId = x64_lower_next_block(state)
    out.push(LeaDataRelative { dst: Rax, label: heap_label })
    out.push(MovRegMemReg { dst: Rcx, base: Rax, offset: 0 })
    out.push(CmpRegImm32 { reg: Rcx, imm: 0 as u32 })
    out.push(Jne { label: ready_label })
    out.push(CallLabel { label: x64_lower_gc_create_label(state) })
    out.push(MovRegReg { dst: Rcx, src: Rax })
    out.push(LeaDataRelative { dst: Rax, label: heap_label })
    out.push(MovMemRegReg { base: Rax, offset: 0, src: Rcx })
    out.push(Label { id: ready_label })
}

# 读取堆句柄到目标寄存器：Node 环境通过显式上下文寄存器 R15 传递，
# 其他目标使用模块 `.data` 槽懒创建的默认堆。
micro x64_lower_gc_load_heap(state: X64LowerState, out: ArrayList<X64Instruction>, dst: Reg64) -> unit {
    if state.gc_context_register {
        out.push(MovRegReg { dst: dst, src: R15 })
        return
    }
    out.push(LeaDataRelative { dst: Rax, label: x64_lower_gc_heap_label(state) })
    out.push(MovRegMemReg { dst: dst, base: Rax, offset: 0 })
}

# 函数序言：进入根帧并预留 `slot_count` 个根槽（运行时将槽清零）。
micro x64_lower_gc_enter_frame(state: X64LowerState, slot_count: usize, mut out: ArrayList<X64Instruction>) -> unit {
    x64_lower_gc_ensure_heap(state, out)
    let push_label: LabelId = x64_lower_gc_push_frame_label(state)
    x64_lower_gc_load_heap(state, out, Rcx)
    out.push(MovRegImm32 { reg: Rdx, imm: slot_count as u32 })
    out.push(CallLabel { label: push_label })
}

# 函数所有返回路径：退出根帧。调用会破坏易失寄存器，返回值应在调用后从栈槽恢复。
micro x64_lower_gc_leave_frame(state: X64LowerState, mut out: ArrayList<X64Instruction>) -> unit {
    let pop_label: LabelId = x64_lower_gc_pop_frame_label(state)
    x64_lower_gc_load_heap(state, out, Rcx)
    out.push(CallLabel { label: pop_label })
}

# 发布/清除当前帧的根槽：`value_offset` 指向保存对象基址的栈槽，0 表示清槽。
# 非堆地址（整数、静态 rdata 地址）会被运行时拒绝且不改变槽，调用方可忽略返回值。
micro x64_lower_gc_publish_root(
    state: X64LowerState,
    slot_index: usize,
    value_offset: i32,
    mut out: ArrayList<X64Instruction>
) -> unit {
    let set_label: LabelId = x64_lower_gc_set_root_label(state)
    x64_lower_gc_load_heap(state, out, Rcx)
    out.push(MovRegImm32 { reg: Rdx, imm: slot_index as u32 })
    out.push(MovRegRspOffset { dst: R8, offset: value_offset })
    out.push(CallLabel { label: set_label })
}

# 类型文本是否需要在根帧中追踪：与 MIR 布局的引用判定共用同一规则。
micro x64_lower_type_is_reference(ty: utf8) -> bool {
    return mir_type_is_reference(ty)
}

# 根槽保守判定：类型未知（空串）时按引用追踪，避免遗漏对象根；
# 实际值为整数或静态地址时运行时会拒绝发布且不改变根槽，不会产生悬垂。
micro x64_lower_type_may_track(ty: utf8) -> bool {
    let text: utf8 = ty.trim()
    if text.length() == 0 {
        return true
    }
    return mir_type_is_reference(text)
}

# 在栈上写一个 `RegionV0` 描述符：`bytes` 为区域字节数，`reference_offsets` 为
# 偏移数组标签（空串表示无引用），`reference_count` 为引用字数量。
micro x64_lower_gc_write_region(
    desc_offset: i32,
    bytes: u32,
    reference_offsets_label: X64OptionalLabel,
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

# 动态大小区域的描述符：`bytes_offset` 指向保存区域字节数的栈槽。
micro x64_lower_gc_write_region_dynamic(
    desc_offset: i32,
    bytes_offset: i32,
    reference_offsets_label: X64OptionalLabel,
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

# 固定大小对象分配：描述符在栈上构造后调用托管堆。
# `desc_offset` 需要 3 个连续 qword 临时槽。
micro x64_lower_gc_allocate_fixed(
    state: X64LowerState,
    alignment: u32,
    bytes: u32,
    reference_offsets_label: X64OptionalLabel,
    reference_count: u32,
    desc_offset: i32,
    out_offset: i32,
    mut out: ArrayList<X64Instruction>
) -> unit {
    x64_lower_gc_write_region(desc_offset, bytes, reference_offsets_label, reference_count, out)
    x64_lower_gc_allocate(state, alignment, desc_offset, -1, -1, out_offset, out)
}

# 动态大小对象分配：大小来自栈槽 `size_offset`。
micro x64_lower_gc_allocate_dynamic(
    state: X64LowerState,
    alignment: u32,
    size_offset: i32,
    reference_offsets_label: X64OptionalLabel,
    reference_count: u32,
    desc_offset: i32,
    out_offset: i32,
    mut out: ArrayList<X64Instruction>
) -> unit {
    x64_lower_gc_write_region_dynamic(desc_offset, size_offset, reference_offsets_label, reference_count, out)
    x64_lower_gc_allocate(state, alignment, desc_offset, -1, -1, out_offset, out)
}

# 重复元素区域分配：前缀（数组头）固定 `prefix_bytes`，元素区域每项 8 字节，
# 个数来自栈槽 `count_offset`；`prefix_desc_offset`/`element_desc_offset` 各需 3 个连续槽。
micro x64_lower_gc_allocate_repeated(
    state: X64LowerState,
    alignment: u32,
    prefix_bytes: u32,
    prefix_refs_label: X64OptionalLabel,
    prefix_ref_count: u32,
    element_refs_label: X64OptionalLabel,
    element_ref_count: u32,
    count_offset: i32,
    prefix_desc_offset: i32,
    element_desc_offset: i32,
    out_offset: i32,
    mut out: ArrayList<X64Instruction>
) -> unit {
    x64_lower_gc_write_region(prefix_desc_offset, prefix_bytes, prefix_refs_label, prefix_ref_count, out)
    x64_lower_gc_write_region(element_desc_offset, 8 as u32, element_refs_label, element_ref_count, out)
    x64_lower_gc_allocate(state, alignment, prefix_desc_offset, element_desc_offset, count_offset, out_offset, out)
}

# 统一分配入口：按 prefix 区域与可选重复 element 区域调用托管堆分配。
# 参数均为栈槽偏移：`prefix_offset` 指向 RegionV0，`element_offset` 为 -1 表示固定对象，
# `count_offset` 为 -1 表示 count=0，结果指针写入 `out_offset`。
micro x64_lower_gc_allocate(
    state: X64LowerState,
    alignment: u32,
    prefix_offset: i32,
    element_offset: i32,
    count_offset: i32,
    out_offset: i32,
    mut out: ArrayList<X64Instruction>
) -> unit {
    let alloc_label: LabelId = x64_lower_gc_allocate_label(state)
    x64_lower_gc_load_heap(state, out, Rcx)
    out.push(MovRegImm32 { reg: Rdx, imm: alignment })
    out.push(LeaRspOffset { dst: R8, offset: prefix_offset })
    if element_offset >= 0 {
        out.push(LeaRspOffset { dst: R9, offset: element_offset })
    }
    else {
        out.push(MovRegImm32 { reg: R9, imm: 0 as u32 })
    }
    if count_offset >= 0 {
        out.push(MovRegRspOffset { dst: Rax, offset: count_offset })
    }
    else {
        out.push(MovRegImm32 { reg: Rax, imm: 0 as u32 })
    }
    out.push(MovRspOffsetReg32 { offset: 32, src: Rax })
    out.push(LeaRspOffset { dst: Rax, offset: out_offset })
    out.push(MovRspOffsetReg32 { offset: 40, src: Rax })
    out.push(CallLabel { label: alloc_label })
    # 输出槽仅在成功时有效：非零状态先清空输出槽，再统一加载到 Rax。
    let alloc_ok_label: LabelId = x64_lower_next_block(state)
    out.push(CmpRegImm32 { reg: Rax, imm: 0 as u32 })
    out.push(Je { label: alloc_ok_label })
    out.push(MovRspOffsetImm32 { offset: out_offset, value: 0 as u32 })
    out.push(Label { id: alloc_ok_label })
    out.push(MovRegRspOffset { dst: Rax, offset: out_offset })
}

# 显式安全点回收：所有存活对象必须已通过根帧发布；`swept_offset` 接收回收计数。
micro x64_lower_gc_collect(state: X64LowerState, swept_offset: i32, mut out: ArrayList<X64Instruction>) -> unit {
    let collect_label: LabelId = x64_lower_gc_collect_label(state)
    x64_lower_gc_load_heap(state, out, Rcx)
    out.push(LeaRspOffset { dst: Rdx, offset: swept_offset })
    out.push(CallLabel { label: collect_label })
}

# 查询分阶段统计：`stats_offset` 指向 5 个连续 qword 槽，依次写入
# allocated、live、collected、bytes_live、bytes_allocated。
micro x64_lower_gc_query_stats(state: X64LowerState, stats_offset: i32, mut out: ArrayList<X64Instruction>) -> unit {
    let stats_label: LabelId = x64_lower_gc_stats_label_fn(state)
    x64_lower_gc_load_heap(state, out, Rcx)
    out.push(LeaRspOffset { dst: Rdx, offset: stats_offset })
    out.push(CallLabel { label: stats_label })
}

micro x64_lower_gc_stats_label(state: X64LowerState) -> LabelId {
    return state.gc_stats_label
}

# 确保 `.data` 中统计区（5 个 qword）存在。
micro x64_lower_gc_ensure_stats(state: X64LowerState) -> unit {
    x64_lower_add_data_bytes(state, x64_lower_gc_stats_label(state), 40 as u32)
}

# 直接写入 `.data` 统计区：供导出统计查询函数读取，无需调用方栈槽。
micro x64_lower_gc_query_stats_direct(state: X64LowerState, mut out: ArrayList<X64Instruction>) -> unit {
    x64_lower_gc_ensure_stats(state)
    let stats_label: LabelId = x64_lower_gc_stats_label_fn(state)
    x64_lower_gc_load_heap(state, out, Rcx)
    out.push(LeaDataRelative { dst: Rdx, label: x64_lower_gc_stats_label(state) })
    out.push(CallLabel { label: stats_label })
}

# 把当前上下文堆的统计镜像到 `.data` 统计区，供无环境参数的导出查询读取。
micro x64_lower_gc_mirror_stats(state: X64LowerState, mut out: ArrayList<X64Instruction>) -> unit {
    x64_lower_gc_ensure_stats(state)
    let stats_label: LabelId = x64_lower_gc_stats_label_fn(state)
    x64_lower_gc_load_heap(state, out, Rcx)
    out.push(LeaDataRelative { dst: Rdx, label: x64_lower_gc_stats_label(state) })
    out.push(CallLabel { label: stats_label })
}

# 模块卸载路径：销毁堆句柄并清零 `.data` 槽。
micro x64_lower_gc_destroy_heap(state: X64LowerState, mut out: ArrayList<X64Instruction>) -> unit {
    let heap_label: LabelId = x64_lower_gc_heap_label(state)
    x64_lower_add_data_slot(state, heap_label)
    let destroy_label: LabelId = x64_lower_gc_destroy_label(state)
    let done_label: LabelId = x64_lower_next_block(state)
    out.push(LeaDataRelative { dst: Rax, label: heap_label })
    out.push(MovRegMemReg { dst: Rcx, base: Rax, offset: 0 })
    out.push(CmpRegImm32 { reg: Rcx, imm: 0 as u32 })
    out.push(Je { label: done_label })
    out.push(CallLabel { label: destroy_label })
    out.push(LeaDataRelative { dst: Rax, label: heap_label })
    out.push(MovRegImm32 { reg: Rcx, imm: 0 as u32 })
    out.push(MovMemRegReg { base: Rax, offset: 0, src: Rcx })
    out.push(Label { id: done_label })
}

# ---------------------------------------------------------------------------
# 映像内托管堆运行时发射。所有辅助函数遵循 Win64 ABI：保留非易失寄存器，
# 参数使用 Rcx/Rdx/R8/R9 与调用者栈参数，状态码 0 成功、非零失败。
# ---------------------------------------------------------------------------

micro x64_lower_gc_emit_create(state: X64LowerState, 
    proc_heap_slot: usize,
    heap_alloc_slot: usize,
    mut out: ArrayList<X64Instruction>
) -> unit {
    let lbl_gc_create_done: LabelId = x64_lower_block_label(state, state.current_function, block_id(1 as u32))
    out.push(Label { id: state.gc_create_label })
    out.push(SubRsp { imm: 40 as u32 })
    out.push(CallImport { slot: proc_heap_slot })
    out.push(MovMemRegReg { base: Rsp, offset: 32, src: Rax })
    out.push(MovRegReg { dst: Rcx, src: Rax })
    out.push(MovRegImm32 { reg: Rdx, imm: 8 as u32 })
    out.push(MovRegImm32 { reg: R8, imm: 96 as u32 })
    out.push(CallImport { slot: heap_alloc_slot })
    out.push(TestRegReg { dst: Rax, src: Rax })
    out.push(Je { label: lbl_gc_create_done })
    out.push(MovRegRspOffset { dst: Rcx, offset: 32 })
    out.push(MovMemRegReg { base: Rax, offset: 0, src: Rcx })
    out.push(Label { id: lbl_gc_create_done })
    out.push(AddRsp { imm: 40 as u32 })
    out.push(Ret)
}

micro x64_lower_gc_emit_destroy(state: X64LowerState, 
    heap_free_slot: usize,
    mut out: ArrayList<X64Instruction>
) -> unit {
    let lbl_gc_destroy_ret: LabelId = x64_lower_block_label(state, state.current_function, block_id(1 as u32))
    let lbl_gc_destroy_obj: LabelId = x64_lower_block_label(state, state.current_function, block_id(2 as u32))
    let lbl_gc_destroy_obj_done: LabelId = x64_lower_block_label(state, state.current_function, block_id(3 as u32))
    let lbl_gc_destroy_frame: LabelId = x64_lower_block_label(state, state.current_function, block_id(4 as u32))
    let lbl_gc_destroy_frame_done: LabelId = x64_lower_block_label(state, state.current_function, block_id(5 as u32))
    let lbl_gc_destroy_mark_done: LabelId = x64_lower_block_label(state, state.current_function, block_id(6 as u32))
    out.push(Label { id: state.gc_destroy_label })
    out.push(TestRegReg { dst: Rcx, src: Rcx })
    out.push(Je { label: lbl_gc_destroy_ret })
    out.push(SubRsp { imm: 72 as u32 })
    out.push(MovRspOffsetReg32 { offset: 32, src: Rbx })
    out.push(MovRspOffsetReg32 { offset: 40, src: R12 })
    out.push(MovRspOffsetReg32 { offset: 48, src: R13 })
    out.push(MovRspOffsetReg32 { offset: 56, src: R14 })
    out.push(MovRegReg { dst: R12, src: Rcx })
    out.push(MovRegMemReg { dst: Rbx, base: R12, offset: 0 })
    # 释放对象链表。
    out.push(MovRegMemReg { dst: R13, base: R12, offset: 16 })
    out.push(Label { id: lbl_gc_destroy_obj })
    out.push(TestRegReg { dst: R13, src: R13 })
    out.push(Je { label: lbl_gc_destroy_obj_done })
    out.push(MovRegMemReg { dst: R14, base: R13, offset: -80 })
    out.push(MovRegReg { dst: Rcx, src: Rbx })
    out.push(MovRegImm32 { reg: Rdx, imm: 0 as u32 })
    out.push(MovRegReg { dst: R8, src: R13 })
    out.push(MovRegImm32 { reg: R9, imm: 80 as u32 })
    out.push(SubRegReg { dst: R8, src: R9 })
    out.push(CallImport { slot: heap_free_slot })
    out.push(MovRegReg { dst: R13, src: R14 })
    out.push(Jmp { label: lbl_gc_destroy_obj })
    out.push(Label { id: lbl_gc_destroy_obj_done })
    # 释放根帧链表。
    out.push(MovRegMemReg { dst: R13, base: R12, offset: 8 })
    out.push(Label { id: lbl_gc_destroy_frame })
    out.push(TestRegReg { dst: R13, src: R13 })
    out.push(Je { label: lbl_gc_destroy_frame_done })
    out.push(MovRegMemReg { dst: R14, base: R13, offset: 0 })
    out.push(MovRegReg { dst: Rcx, src: Rbx })
    out.push(MovRegImm32 { reg: Rdx, imm: 0 as u32 })
    out.push(MovRegReg { dst: R8, src: R13 })
    out.push(CallImport { slot: heap_free_slot })
    out.push(MovRegReg { dst: R13, src: R14 })
    out.push(Jmp { label: lbl_gc_destroy_frame })
    out.push(Label { id: lbl_gc_destroy_frame_done })
    # 释放标记栈。
    out.push(MovRegMemReg { dst: R13, base: R12, offset: 64 })
    out.push(TestRegReg { dst: R13, src: R13 })
    out.push(Je { label: lbl_gc_destroy_mark_done })
    out.push(MovRegReg { dst: Rcx, src: Rbx })
    out.push(MovRegImm32 { reg: Rdx, imm: 0 as u32 })
    out.push(MovRegReg { dst: R8, src: R13 })
    out.push(CallImport { slot: heap_free_slot })
    out.push(Label { id: lbl_gc_destroy_mark_done })
    # 释放堆结构本体。
    out.push(MovRegReg { dst: Rcx, src: Rbx })
    out.push(MovRegImm32 { reg: Rdx, imm: 0 as u32 })
    out.push(MovRegReg { dst: R8, src: R12 })
    out.push(CallImport { slot: heap_free_slot })
    out.push(MovRegRspOffset { dst: Rbx, offset: 32 })
    out.push(MovRegRspOffset { dst: R12, offset: 40 })
    out.push(MovRegRspOffset { dst: R13, offset: 48 })
    out.push(MovRegRspOffset { dst: R14, offset: 56 })
    out.push(AddRsp { imm: 72 as u32 })
    out.push(Label { id: lbl_gc_destroy_ret })
    out.push(Ret)
}

micro x64_lower_gc_emit_push_frame(state: X64LowerState, 
    heap_alloc_slot: usize,
    mut out: ArrayList<X64Instruction>
) -> unit {
    let lbl_gc_push_frame_heap: LabelId = x64_lower_block_label(state, state.current_function, block_id(1 as u32))
    let lbl_gc_push_frame_size: LabelId = x64_lower_block_label(state, state.current_function, block_id(2 as u32))
    let lbl_gc_push_frame_done: LabelId = x64_lower_block_label(state, state.current_function, block_id(3 as u32))
    let lbl_gc_push_frame_alloc: LabelId = x64_lower_block_label(state, state.current_function, block_id(4 as u32))
    out.push(Label { id: state.gc_push_frame_label })
    out.push(TestRegReg { dst: Rcx, src: Rcx })
    out.push(Jne { label: lbl_gc_push_frame_heap })
    out.push(MovRegImm32 { reg: Rax, imm: 1 as u32 })
    out.push(Ret)
    out.push(Label { id: lbl_gc_push_frame_heap })
    out.push(SubRsp { imm: 72 as u32 })
    out.push(MovRspOffsetReg32 { offset: 32, src: Rbx })
    out.push(MovRspOffsetReg32 { offset: 40, src: R12 })
    out.push(MovRspOffsetReg32 { offset: 48, src: R13 })
    out.push(MovRegReg { dst: R12, src: Rcx })
    out.push(MovRegReg { dst: R13, src: Rdx })
    out.push(MovRegImm32 { reg: Rax, imm: 1048576 as u32 })
    out.push(CmpRegReg { dst: R13, src: Rax })
    out.push(SetccRax { cc: Above })
    out.push(CmpRegImm32 { reg: Rax, imm: 0 as u32 })
    out.push(Je { label: lbl_gc_push_frame_size })
    out.push(MovRegImm32 { reg: Rax, imm: 5 as u32 })
    out.push(Jmp { label: lbl_gc_push_frame_done })
    out.push(Label { id: lbl_gc_push_frame_size })
    out.push(MovRegReg { dst: R8, src: R13 })
    out.push(MovRegImm32 { reg: Rcx, imm: 3 as u32 })
    out.push(ShiftLeftCl { dst: R8 })
    out.push(MovRegImm32 { reg: Rax, imm: 16 as u32 })
    out.push(AddRegReg { dst: R8, src: Rax })
    out.push(MovRegMemReg { dst: Rcx, base: R12, offset: 0 })
    out.push(MovRegImm32 { reg: Rdx, imm: 8 as u32 })
    out.push(CallImport { slot: heap_alloc_slot })
    out.push(TestRegReg { dst: Rax, src: Rax })
    out.push(Jne { label: lbl_gc_push_frame_alloc })
    out.push(MovRegImm32 { reg: Rax, imm: 5 as u32 })
    out.push(Jmp { label: lbl_gc_push_frame_done })
    out.push(Label { id: lbl_gc_push_frame_alloc })
    out.push(MovRegReg { dst: Rbx, src: Rax })
    out.push(MovRegMemReg { dst: Rax, base: R12, offset: 8 })
    out.push(MovMemRegReg { base: Rbx, offset: 0, src: Rax })
    out.push(MovMemRegReg { base: Rbx, offset: 8, src: R13 })
    out.push(MovMemRegReg { base: R12, offset: 8, src: Rbx })
    out.push(MovRegImm32 { reg: Rax, imm: 0 as u32 })
    out.push(Label { id: lbl_gc_push_frame_done })
    out.push(MovRegRspOffset { dst: Rbx, offset: 32 })
    out.push(MovRegRspOffset { dst: R12, offset: 40 })
    out.push(MovRegRspOffset { dst: R13, offset: 48 })
    out.push(AddRsp { imm: 72 as u32 })
    out.push(Ret)
}

micro x64_lower_gc_emit_set_root(state: X64LowerState, mut out: ArrayList<X64Instruction>) -> unit {
    let lbl_gc_set_root_heap: LabelId = x64_lower_block_label(state, state.current_function, block_id(1 as u32))
    let lbl_gc_set_root_frame: LabelId = x64_lower_block_label(state, state.current_function, block_id(2 as u32))
    let lbl_gc_set_root_slot: LabelId = x64_lower_block_label(state, state.current_function, block_id(3 as u32))
    let lbl_gc_set_root_object: LabelId = x64_lower_block_label(state, state.current_function, block_id(4 as u32))
    let lbl_gc_set_root_find: LabelId = x64_lower_block_label(state, state.current_function, block_id(5 as u32))
    let lbl_gc_set_root_check: LabelId = x64_lower_block_label(state, state.current_function, block_id(6 as u32))
    let lbl_gc_set_root_next: LabelId = x64_lower_block_label(state, state.current_function, block_id(7 as u32))
    out.push(Label { id: state.gc_set_root_label })
    out.push(TestRegReg { dst: Rcx, src: Rcx })
    out.push(Jne { label: lbl_gc_set_root_heap })
    out.push(MovRegImm32 { reg: Rax, imm: 1 as u32 })
    out.push(Ret)
    out.push(Label { id: lbl_gc_set_root_heap })
    out.push(MovRegReg { dst: R9, src: Rcx })
    out.push(MovRegMemReg { dst: R10, base: R9, offset: 8 })
    out.push(TestRegReg { dst: R10, src: R10 })
    out.push(Jne { label: lbl_gc_set_root_frame })
    out.push(MovRegImm32 { reg: Rax, imm: 3 as u32 })
    out.push(Ret)
    out.push(Label { id: lbl_gc_set_root_frame })
    out.push(MovRegMemReg { dst: R11, base: R10, offset: 8 })
    out.push(CmpRegReg { dst: Rdx, src: R11 })
    out.push(SetccRax { cc: AboveEqual })
    out.push(CmpRegImm32 { reg: Rax, imm: 0 as u32 })
    out.push(Je { label: lbl_gc_set_root_slot })
    out.push(MovRegImm32 { reg: Rax, imm: 3 as u32 })
    out.push(Ret)
    out.push(Label { id: lbl_gc_set_root_slot })
    out.push(MovRegReg { dst: Rax, src: Rdx })
    out.push(MovRegImm32 { reg: Rcx, imm: 3 as u32 })
    out.push(ShiftLeftCl { dst: Rax })
    out.push(AddRegReg { dst: Rax, src: R10 })
    out.push(MovRegImm32 { reg: Rcx, imm: 16 as u32 })
    out.push(AddRegReg { dst: Rax, src: Rcx })
    out.push(MovRegReg { dst: R10, src: Rax })
    out.push(TestRegReg { dst: R8, src: R8 })
    out.push(Jne { label: lbl_gc_set_root_object })
    out.push(MovRegImm32 { reg: R11, imm: 0 as u32 })
    out.push(MovMemRegReg { base: R10, offset: 0, src: R11 })
    out.push(MovRegImm32 { reg: Rax, imm: 0 as u32 })
    out.push(Ret)
    out.push(Label { id: lbl_gc_set_root_object })
    out.push(MovRegMemReg { dst: R11, base: R9, offset: 16 })
    out.push(Label { id: lbl_gc_set_root_find })
    out.push(TestRegReg { dst: R11, src: R11 })
    out.push(Jne { label: lbl_gc_set_root_check })
    out.push(MovRegImm32 { reg: Rax, imm: 4 as u32 })
    out.push(Ret)
    out.push(Label { id: lbl_gc_set_root_check })
    out.push(CmpRegReg { dst: R11, src: R8 })
    out.push(Jne { label: lbl_gc_set_root_next })
    out.push(MovMemRegReg { base: R10, offset: 0, src: R8 })
    out.push(MovRegImm32 { reg: Rax, imm: 0 as u32 })
    out.push(Ret)
    out.push(Label { id: lbl_gc_set_root_next })
    out.push(MovRegMemReg { dst: R11, base: R11, offset: -80 })
    out.push(Jmp { label: lbl_gc_set_root_find })
}

micro x64_lower_gc_emit_pop_frame(state: X64LowerState, 
    heap_free_slot: usize,
    mut out: ArrayList<X64Instruction>
) -> unit {
    let lbl_gc_pop_frame_heap: LabelId = x64_lower_block_label(state, state.current_function, block_id(1 as u32))
    let lbl_gc_pop_frame_frame: LabelId = x64_lower_block_label(state, state.current_function, block_id(2 as u32))
    let lbl_gc_pop_frame_done: LabelId = x64_lower_block_label(state, state.current_function, block_id(3 as u32))
    out.push(Label { id: state.gc_pop_frame_label })
    out.push(TestRegReg { dst: Rcx, src: Rcx })
    out.push(Jne { label: lbl_gc_pop_frame_heap })
    out.push(MovRegImm32 { reg: Rax, imm: 1 as u32 })
    out.push(Ret)
    out.push(Label { id: lbl_gc_pop_frame_heap })
    out.push(SubRsp { imm: 56 as u32 })
    out.push(MovRspOffsetReg32 { offset: 32, src: R12 })
    out.push(MovRspOffsetReg32 { offset: 40, src: R13 })
    out.push(MovRegReg { dst: R12, src: Rcx })
    out.push(MovRegMemReg { dst: R13, base: R12, offset: 8 })
    out.push(TestRegReg { dst: R13, src: R13 })
    out.push(Jne { label: lbl_gc_pop_frame_frame })
    out.push(MovRegImm32 { reg: Rax, imm: 3 as u32 })
    out.push(Jmp { label: lbl_gc_pop_frame_done })
    out.push(Label { id: lbl_gc_pop_frame_frame })
    out.push(MovRegMemReg { dst: Rax, base: R13, offset: 0 })
    out.push(MovMemRegReg { base: R12, offset: 8, src: Rax })
    out.push(MovRegMemReg { dst: Rcx, base: R12, offset: 0 })
    out.push(MovRegImm32 { reg: Rdx, imm: 0 as u32 })
    out.push(MovRegReg { dst: R8, src: R13 })
    out.push(CallImport { slot: heap_free_slot })
    out.push(MovRegImm32 { reg: Rax, imm: 0 as u32 })
    out.push(Label { id: lbl_gc_pop_frame_done })
    out.push(MovRegRspOffset { dst: R12, offset: 32 })
    out.push(MovRegRspOffset { dst: R13, offset: 40 })
    out.push(AddRsp { imm: 56 as u32 })
    out.push(Ret)
}

micro x64_lower_gc_emit_allocate(state: X64LowerState, 
    heap_alloc_slot: usize,
    mut out: ArrayList<X64Instruction>
) -> unit {
    let lbl_gc_allocate_heap: LabelId = x64_lower_block_label(state, state.current_function, block_id(1 as u32))
    let lbl_gc_allocate_bad_arg: LabelId = x64_lower_block_label(state, state.current_function, block_id(2 as u32))
    let lbl_gc_allocate_align: LabelId = x64_lower_block_label(state, state.current_function, block_id(3 as u32))
    let lbl_gc_allocate_bad_layout: LabelId = x64_lower_block_label(state, state.current_function, block_id(4 as u32))
    let lbl_gc_allocate_prefix: LabelId = x64_lower_block_label(state, state.current_function, block_id(5 as u32))
    let lbl_gc_allocate_out: LabelId = x64_lower_block_label(state, state.current_function, block_id(6 as u32))
    let lbl_gc_allocate_pref_loop: LabelId = x64_lower_block_label(state, state.current_function, block_id(7 as u32))
    let lbl_gc_allocate_pref_done: LabelId = x64_lower_block_label(state, state.current_function, block_id(8 as u32))
    let lbl_gc_allocate_pref_aligned: LabelId = x64_lower_block_label(state, state.current_function, block_id(9 as u32))
    let lbl_gc_allocate_pref_next: LabelId = x64_lower_block_label(state, state.current_function, block_id(10 as u32))
    let lbl_gc_allocate_elem_check: LabelId = x64_lower_block_label(state, state.current_function, block_id(11 as u32))
    let lbl_gc_allocate_elem_done: LabelId = x64_lower_block_label(state, state.current_function, block_id(12 as u32))
    let lbl_gc_allocate_elem_present: LabelId = x64_lower_block_label(state, state.current_function, block_id(13 as u32))
    let lbl_gc_allocate_elem_bytes: LabelId = x64_lower_block_label(state, state.current_function, block_id(14 as u32))
    let lbl_gc_allocate_elem_size: LabelId = x64_lower_block_label(state, state.current_function, block_id(15 as u32))
    let lbl_gc_allocate_elem_count: LabelId = x64_lower_block_label(state, state.current_function, block_id(16 as u32))
    let lbl_gc_allocate_bad_resource: LabelId = x64_lower_block_label(state, state.current_function, block_id(17 as u32))
    let lbl_gc_allocate_eref_loop: LabelId = x64_lower_block_label(state, state.current_function, block_id(18 as u32))
    let lbl_gc_allocate_eref_done: LabelId = x64_lower_block_label(state, state.current_function, block_id(19 as u32))
    let lbl_gc_allocate_eref_aligned: LabelId = x64_lower_block_label(state, state.current_function, block_id(20 as u32))
    let lbl_gc_allocate_eref_next: LabelId = x64_lower_block_label(state, state.current_function, block_id(21 as u32))
    let lbl_gc_allocate_size: LabelId = x64_lower_block_label(state, state.current_function, block_id(22 as u32))
    let lbl_gc_allocate_alloc: LabelId = x64_lower_block_label(state, state.current_function, block_id(23 as u32))
    let lbl_gc_allocate_hdr_elem: LabelId = x64_lower_block_label(state, state.current_function, block_id(24 as u32))
    let lbl_gc_allocate_hdr_stats: LabelId = x64_lower_block_label(state, state.current_function, block_id(25 as u32))
    let lbl_gc_allocate_done: LabelId = x64_lower_block_label(state, state.current_function, block_id(26 as u32))
    out.push(Label { id: state.gc_allocate_label })
    out.push(SubRsp { imm: 104 as u32 })
    out.push(MovRspOffsetReg32 { offset: 32, src: Rbx })
    out.push(MovRspOffsetReg32 { offset: 40, src: R12 })
    out.push(MovRspOffsetReg32 { offset: 48, src: R13 })
    out.push(MovRspOffsetReg32 { offset: 56, src: R14 })
    out.push(MovRegRspOffset { dst: Rax, offset: 144 })
    out.push(MovRspOffsetReg32 { offset: 64, src: Rax })
    out.push(MovRegRspOffset { dst: Rax, offset: 152 })
    out.push(MovRspOffsetReg32 { offset: 72, src: Rax })
    # 参数与描述符校验。
    out.push(TestRegReg { dst: Rcx, src: Rcx })
    out.push(Jne { label: lbl_gc_allocate_heap })
    out.push(Jmp { label: lbl_gc_allocate_bad_arg })
    out.push(Label { id: lbl_gc_allocate_heap })
    out.push(CmpRegImm32 { reg: Rdx, imm: 8 as u32 })
    out.push(Je { label: lbl_gc_allocate_align })
    out.push(Jmp { label: lbl_gc_allocate_bad_layout })
    out.push(Label { id: lbl_gc_allocate_align })
    out.push(TestRegReg { dst: R8, src: R8 })
    out.push(Jne { label: lbl_gc_allocate_prefix })
    out.push(Jmp { label: lbl_gc_allocate_bad_layout })
    out.push(Label { id: lbl_gc_allocate_prefix })
    out.push(MovRegRspOffset { dst: Rax, offset: 72 })
    out.push(TestRegReg { dst: Rax, src: Rax })
    out.push(Jne { label: lbl_gc_allocate_out })
    out.push(Jmp { label: lbl_gc_allocate_bad_arg })
    out.push(Label { id: lbl_gc_allocate_out })
    out.push(MovRegReg { dst: R12, src: Rcx })
    out.push(MovRegReg { dst: R13, src: R8 })
    out.push(MovRegReg { dst: R14, src: R9 })
    out.push(MovRegMemReg { dst: Rbx, base: R13, offset: 0 })
    # 校验 prefix 引用偏移表。
    out.push(MovRegMemReg { dst: R10, base: R13, offset: 8 })
    out.push(MovRegMemReg { dst: R11, base: R13, offset: 16 })
    out.push(MovRegImm32 { reg: R9, imm: 0 as u32 })
    out.push(Label { id: lbl_gc_allocate_pref_loop })
    out.push(CmpRegReg { dst: R9, src: R11 })
    out.push(Je { label: lbl_gc_allocate_pref_done })
    out.push(MovRegReg { dst: Rax, src: R9 })
    out.push(MovRegImm32 { reg: Rcx, imm: 3 as u32 })
    out.push(ShiftLeftCl { dst: Rax })
    out.push(AddRegReg { dst: Rax, src: R10 })
    out.push(MovRegMemReg { dst: Rax, base: Rax, offset: 0 })
    out.push(MovRegReg { dst: Rdx, src: Rax })
    out.push(MovRegImm32 { reg: Rcx, imm: 7 as u32 })
    out.push(AndRegReg { dst: Rdx, src: Rcx })
    out.push(TestRegReg { dst: Rdx, src: Rdx })
    out.push(Je { label: lbl_gc_allocate_pref_aligned })
    out.push(Jmp { label: lbl_gc_allocate_bad_layout })
    out.push(Label { id: lbl_gc_allocate_pref_aligned })
    out.push(MovRegImm32 { reg: Rcx, imm: 8 as u32 })
    out.push(AddRegReg { dst: Rax, src: Rcx })
    out.push(CmpRegReg { dst: Rax, src: Rbx })
    out.push(SetccRax { cc: Above })
    out.push(CmpRegImm32 { reg: Rax, imm: 0 as u32 })
    out.push(Je { label: lbl_gc_allocate_pref_next })
    out.push(Jmp { label: lbl_gc_allocate_bad_layout })
    out.push(Label { id: lbl_gc_allocate_pref_next })
    out.push(MovRegImm32 { reg: Rcx, imm: 1 as u32 })
    out.push(AddRegReg { dst: R9, src: Rcx })
    out.push(Jmp { label: lbl_gc_allocate_pref_loop })
    out.push(Label { id: lbl_gc_allocate_pref_done })
    # 可选重复元素区域。
    out.push(TestRegReg { dst: R14, src: R14 })
    out.push(Jne { label: lbl_gc_allocate_elem_check })
    out.push(Jmp { label: lbl_gc_allocate_elem_done })
    out.push(Label { id: lbl_gc_allocate_elem_check })
    out.push(MovRegRspOffset { dst: R10, offset: 64 })
    out.push(TestRegReg { dst: R10, src: R10 })
    out.push(Jne { label: lbl_gc_allocate_elem_present })
    out.push(Jmp { label: lbl_gc_allocate_elem_done })
    out.push(Label { id: lbl_gc_allocate_elem_present })
    out.push(MovRegMemReg { dst: R11, base: R14, offset: 0 })
    out.push(TestRegReg { dst: R11, src: R11 })
    out.push(Jne { label: lbl_gc_allocate_elem_bytes })
    out.push(Jmp { label: lbl_gc_allocate_bad_layout })
    out.push(Label { id: lbl_gc_allocate_elem_bytes })
    out.push(MovRegImm32 { reg: Rax, imm: 1048576 as u32 })
    out.push(CmpRegReg { dst: R11, src: Rax })
    out.push(SetccRax { cc: Above })
    out.push(CmpRegImm32 { reg: Rax, imm: 0 as u32 })
    out.push(Je { label: lbl_gc_allocate_elem_size })
    out.push(Jmp { label: lbl_gc_allocate_bad_layout })
    out.push(Label { id: lbl_gc_allocate_elem_size })
    out.push(MovRegImm32 { reg: Rax, imm: 268435456 as u32 })
    out.push(CmpRegReg { dst: R10, src: Rax })
    out.push(SetccRax { cc: Above })
    out.push(CmpRegImm32 { reg: Rax, imm: 0 as u32 })
    out.push(Je { label: lbl_gc_allocate_elem_count })
    out.push(Jmp { label: lbl_gc_allocate_bad_resource })
    out.push(Label { id: lbl_gc_allocate_elem_count })
    out.push(MovRegMemReg { dst: R10, base: R14, offset: 8 })
    out.push(MovRegMemReg { dst: R11, base: R14, offset: 16 })
    out.push(MovRegImm32 { reg: R9, imm: 0 as u32 })
    out.push(Label { id: lbl_gc_allocate_eref_loop })
    out.push(CmpRegReg { dst: R9, src: R11 })
    out.push(Je { label: lbl_gc_allocate_eref_done })
    out.push(MovRegReg { dst: Rax, src: R9 })
    out.push(MovRegImm32 { reg: Rcx, imm: 3 as u32 })
    out.push(ShiftLeftCl { dst: Rax })
    out.push(AddRegReg { dst: Rax, src: R10 })
    out.push(MovRegMemReg { dst: Rax, base: Rax, offset: 0 })
    out.push(MovRegReg { dst: Rdx, src: Rax })
    out.push(MovRegImm32 { reg: Rcx, imm: 7 as u32 })
    out.push(AndRegReg { dst: Rdx, src: Rcx })
    out.push(TestRegReg { dst: Rdx, src: Rdx })
    out.push(Je { label: lbl_gc_allocate_eref_aligned })
    out.push(Jmp { label: lbl_gc_allocate_bad_layout })
    out.push(Label { id: lbl_gc_allocate_eref_aligned })
    out.push(MovRegImm32 { reg: Rcx, imm: 8 as u32 })
    out.push(AddRegReg { dst: Rax, src: Rcx })
    out.push(MovRegMemReg { dst: Rdx, base: R14, offset: 0 })
    out.push(CmpRegReg { dst: Rax, src: Rdx })
    out.push(SetccRax { cc: Above })
    out.push(CmpRegImm32 { reg: Rax, imm: 0 as u32 })
    out.push(Je { label: lbl_gc_allocate_eref_next })
    out.push(Jmp { label: lbl_gc_allocate_bad_layout })
    out.push(Label { id: lbl_gc_allocate_eref_next })
    out.push(MovRegImm32 { reg: Rcx, imm: 1 as u32 })
    out.push(AddRegReg { dst: R9, src: Rcx })
    out.push(Jmp { label: lbl_gc_allocate_eref_loop })
    out.push(Label { id: lbl_gc_allocate_eref_done })
    out.push(MovRegRspOffset { dst: R10, offset: 64 })
    out.push(MovRegMemReg { dst: R11, base: R14, offset: 0 })
    out.push(MovRegReg { dst: Rax, src: R10 })
    out.push(ImulRegReg { dst: Rax, src: R11 })
    out.push(AddRegReg { dst: Rbx, src: Rax })
    out.push(Label { id: lbl_gc_allocate_elem_done })
    # 总量上界与分配。
    out.push(MovRegImm32 { reg: Rax, imm: 1073741824 as u32 })
    out.push(CmpRegReg { dst: Rbx, src: Rax })
    out.push(SetccRax { cc: Above })
    out.push(CmpRegImm32 { reg: Rax, imm: 0 as u32 })
    out.push(Je { label: lbl_gc_allocate_size })
    out.push(Jmp { label: lbl_gc_allocate_bad_resource })
    out.push(Label { id: lbl_gc_allocate_size })
    out.push(MovRspOffsetReg32 { offset: 80, src: Rbx })
    out.push(MovRegReg { dst: R8, src: Rbx })
    out.push(MovRegImm32 { reg: Rcx, imm: 80 as u32 })
    out.push(AddRegReg { dst: R8, src: Rcx })
    out.push(MovRegMemReg { dst: Rcx, base: R12, offset: 0 })
    out.push(MovRegImm32 { reg: Rdx, imm: 8 as u32 })
    out.push(CallImport { slot: heap_alloc_slot })
    out.push(TestRegReg { dst: Rax, src: Rax })
    out.push(Jne { label: lbl_gc_allocate_alloc })
    out.push(Jmp { label: lbl_gc_allocate_bad_resource })
    out.push(Label { id: lbl_gc_allocate_alloc })
    out.push(MovRegRspOffset { dst: R8, offset: 80 })
    out.push(MovRegReg { dst: R9, src: Rax })
    out.push(MovRegImm32 { reg: Rcx, imm: 80 as u32 })
    out.push(AddRegReg { dst: R9, src: Rcx })
    out.push(MovRegReg { dst: Rbx, src: R9 })
    # 写对象头并挂入链表。
    out.push(MovRegMemReg { dst: R10, base: R12, offset: 16 })
    out.push(MovMemRegReg { base: Rbx, offset: -80, src: R10 })
    out.push(MovMemRegReg { base: R12, offset: 16, src: Rbx })
    out.push(MovMemRegReg { base: Rbx, offset: -72, src: R8 })
    out.push(MovRegMemReg { dst: R10, base: R13, offset: 0 })
    out.push(MovMemRegReg { base: Rbx, offset: -64, src: R10 })
    out.push(MovRegMemReg { dst: R10, base: R13, offset: 8 })
    out.push(MovMemRegReg { base: Rbx, offset: -56, src: R10 })
    out.push(MovRegMemReg { dst: R10, base: R13, offset: 16 })
    out.push(MovMemRegReg { base: Rbx, offset: -48, src: R10 })
    out.push(TestRegReg { dst: R14, src: R14 })
    out.push(Jne { label: lbl_gc_allocate_hdr_elem })
    out.push(Jmp { label: lbl_gc_allocate_hdr_stats })
    out.push(Label { id: lbl_gc_allocate_hdr_elem })
    out.push(MovRegRspOffset { dst: R10, offset: 64 })
    out.push(TestRegReg { dst: R10, src: R10 })
    out.push(Je { label: lbl_gc_allocate_hdr_stats })
    out.push(MovRegMemReg { dst: R11, base: R14, offset: 8 })
    out.push(MovMemRegReg { base: Rbx, offset: -40, src: R11 })
    out.push(MovRegMemReg { dst: R11, base: R14, offset: 16 })
    out.push(MovMemRegReg { base: Rbx, offset: -32, src: R11 })
    out.push(MovMemRegReg { base: Rbx, offset: -24, src: R10 })
    out.push(MovRegMemReg { dst: R11, base: R14, offset: 0 })
    out.push(MovMemRegReg { base: Rbx, offset: -16, src: R11 })
    out.push(Label { id: lbl_gc_allocate_hdr_stats })
    # 更新统计。
    out.push(MovRegMemReg { dst: R10, base: R12, offset: 24 })
    out.push(MovRegImm32 { reg: Rcx, imm: 1 as u32 })
    out.push(AddRegReg { dst: R10, src: Rcx })
    out.push(MovMemRegReg { base: R12, offset: 24, src: R10 })
    out.push(MovRegMemReg { dst: R10, base: R12, offset: 32 })
    out.push(AddRegReg { dst: R10, src: Rcx })
    out.push(MovMemRegReg { base: R12, offset: 32, src: R10 })
    out.push(MovRegMemReg { dst: R10, base: R12, offset: 48 })
    out.push(AddRegReg { dst: R10, src: R8 })
    out.push(MovMemRegReg { base: R12, offset: 48, src: R10 })
    out.push(MovRegMemReg { dst: R10, base: R12, offset: 56 })
    out.push(AddRegReg { dst: R10, src: R8 })
    out.push(MovMemRegReg { base: R12, offset: 56, src: R10 })
    # 写回结果指针。
    out.push(MovRegRspOffset { dst: R10, offset: 72 })
    out.push(MovMemRegReg { base: R10, offset: 0, src: Rbx })
    out.push(MovRegImm32 { reg: Rax, imm: 0 as u32 })
    out.push(Jmp { label: lbl_gc_allocate_done })
    out.push(Label { id: lbl_gc_allocate_bad_arg })
    out.push(MovRegImm32 { reg: Rax, imm: 1 as u32 })
    out.push(Jmp { label: lbl_gc_allocate_done })
    out.push(Label { id: lbl_gc_allocate_bad_layout })
    out.push(MovRegImm32 { reg: Rax, imm: 2 as u32 })
    out.push(Jmp { label: lbl_gc_allocate_done })
    out.push(Label { id: lbl_gc_allocate_bad_resource })
    out.push(MovRegImm32 { reg: Rax, imm: 5 as u32 })
    out.push(Label { id: lbl_gc_allocate_done })
    out.push(MovRegRspOffset { dst: Rbx, offset: 32 })
    out.push(MovRegRspOffset { dst: R12, offset: 40 })
    out.push(MovRegRspOffset { dst: R13, offset: 48 })
    out.push(MovRegRspOffset { dst: R14, offset: 56 })
    out.push(AddRsp { imm: 104 as u32 })
    out.push(Ret)
}

micro x64_lower_gc_emit_mark_push(state: X64LowerState, 
    heap_alloc_slot: usize,
    heap_free_slot: usize,
    mut out: ArrayList<X64Instruction>
) -> unit {
    let lbl_gc_mark_push_obj: LabelId = x64_lower_block_label(state, state.current_function, block_id(1 as u32))
    let lbl_gc_mark_push_mark: LabelId = x64_lower_block_label(state, state.current_function, block_id(2 as u32))
    let lbl_gc_mark_push_done: LabelId = x64_lower_block_label(state, state.current_function, block_id(3 as u32))
    let lbl_gc_mark_push_has_cap: LabelId = x64_lower_block_label(state, state.current_function, block_id(4 as u32))
    let lbl_gc_mark_push_double: LabelId = x64_lower_block_label(state, state.current_function, block_id(5 as u32))
    let lbl_gc_mark_push_cap_ready: LabelId = x64_lower_block_label(state, state.current_function, block_id(6 as u32))
    let lbl_gc_mark_push_cap_ok: LabelId = x64_lower_block_label(state, state.current_function, block_id(7 as u32))
    let lbl_gc_mark_push_alloc: LabelId = x64_lower_block_label(state, state.current_function, block_id(8 as u32))
    let lbl_gc_mark_push_copy: LabelId = x64_lower_block_label(state, state.current_function, block_id(9 as u32))
    let lbl_gc_mark_push_copy_done: LabelId = x64_lower_block_label(state, state.current_function, block_id(10 as u32))
    let lbl_gc_mark_push_no_free: LabelId = x64_lower_block_label(state, state.current_function, block_id(11 as u32))
    let lbl_gc_mark_push_store: LabelId = x64_lower_block_label(state, state.current_function, block_id(12 as u32))
    out.push(Label { id: state.gc_mark_push_label })
    out.push(TestRegReg { dst: Rdx, src: Rdx })
    out.push(Jne { label: lbl_gc_mark_push_obj })
    out.push(MovRegImm32 { reg: Rax, imm: 0 as u32 })
    out.push(Ret)
    out.push(Label { id: lbl_gc_mark_push_obj })
    out.push(SubRsp { imm: 120 as u32 })
    out.push(MovRspOffsetReg32 { offset: 32, src: Rbx })
    out.push(MovRspOffsetReg32 { offset: 40, src: R12 })
    out.push(MovRspOffsetReg32 { offset: 48, src: R13 })
    out.push(MovRspOffsetReg32 { offset: 56, src: R14 })
    out.push(MovRspOffsetReg32 { offset: 64, src: Rdi })
    out.push(MovRspOffsetReg32 { offset: 72, src: Rsi })
    out.push(MovRegReg { dst: R12, src: Rcx })
    out.push(MovRegReg { dst: R13, src: Rdx })
    out.push(MovRegMemReg { dst: Rbx, base: R13, offset: -8 })
    out.push(TestRegReg { dst: Rbx, src: Rbx })
    out.push(Je { label: lbl_gc_mark_push_mark })
    out.push(MovRegImm32 { reg: Rax, imm: 0 as u32 })
    out.push(Jmp { label: lbl_gc_mark_push_done })
    out.push(Label { id: lbl_gc_mark_push_mark })
    out.push(MovRegImm32 { reg: Rbx, imm: 1 as u32 })
    out.push(MovMemRegReg { base: R13, offset: -8, src: Rbx })
    out.push(MovRegMemReg { dst: Rbx, base: R12, offset: 80 })
    out.push(MovRegMemReg { dst: R9, base: R12, offset: 72 })
    out.push(CmpRegReg { dst: Rbx, src: R9 })
    out.push(SetccRax { cc: Below })
    out.push(CmpRegImm32 { reg: Rax, imm: 0 as u32 })
    out.push(Jne { label: lbl_gc_mark_push_has_cap })
    # 扩容标记栈。
    out.push(MovRegImm32 { reg: R10, imm: 256 as u32 })
    out.push(TestRegReg { dst: R9, src: R9 })
    out.push(Jne { label: lbl_gc_mark_push_double })
    out.push(Jmp { label: lbl_gc_mark_push_cap_ready })
    out.push(Label { id: lbl_gc_mark_push_double })
    out.push(MovRegReg { dst: R10, src: R9 })
    out.push(MovRegReg { dst: R11, src: R9 })
    out.push(AddRegReg { dst: R10, src: R11 })
    out.push(Label { id: lbl_gc_mark_push_cap_ready })
    out.push(MovRegImm32 { reg: R11, imm: 268435456 as u32 })
    out.push(CmpRegReg { dst: R10, src: R11 })
    out.push(SetccRax { cc: Above })
    out.push(CmpRegImm32 { reg: Rax, imm: 0 as u32 })
    out.push(Je { label: lbl_gc_mark_push_cap_ok })
    out.push(MovRegImm32 { reg: Rax, imm: 5 as u32 })
    out.push(Jmp { label: lbl_gc_mark_push_done })
    out.push(Label { id: lbl_gc_mark_push_cap_ok })
    out.push(MovRspOffsetReg32 { offset: 80, src: R10 })
    out.push(MovRegReg { dst: R8, src: R10 })
    out.push(MovRegImm32 { reg: Rcx, imm: 3 as u32 })
    out.push(ShiftLeftCl { dst: R8 })
    out.push(MovRegMemReg { dst: Rcx, base: R12, offset: 0 })
    out.push(MovRegImm32 { reg: Rdx, imm: 8 as u32 })
    out.push(CallImport { slot: heap_alloc_slot })
    out.push(TestRegReg { dst: Rax, src: Rax })
    out.push(Jne { label: lbl_gc_mark_push_alloc })
    out.push(MovRegImm32 { reg: Rax, imm: 5 as u32 })
    out.push(Jmp { label: lbl_gc_mark_push_done })
    out.push(Label { id: lbl_gc_mark_push_alloc })
    out.push(MovRegReg { dst: R14, src: Rax })
    out.push(MovRegMemReg { dst: Rdi, base: R12, offset: 64 })
    out.push(MovRegImm32 { reg: Rsi, imm: 0 as u32 })
    out.push(Label { id: lbl_gc_mark_push_copy })
    out.push(CmpRegReg { dst: Rsi, src: Rbx })
    out.push(Je { label: lbl_gc_mark_push_copy_done })
    out.push(MovRegReg { dst: Rax, src: Rsi })
    out.push(MovRegImm32 { reg: Rcx, imm: 3 as u32 })
    out.push(ShiftLeftCl { dst: Rax })
    out.push(MovRegReg { dst: Rdx, src: Rdi })
    out.push(AddRegReg { dst: Rdx, src: Rax })
    out.push(MovRegMemReg { dst: R8, base: Rdx, offset: 0 })
    out.push(MovRegReg { dst: Rdx, src: R14 })
    out.push(AddRegReg { dst: Rdx, src: Rax })
    out.push(MovMemRegReg { base: Rdx, offset: 0, src: R8 })
    out.push(MovRegImm32 { reg: Rcx, imm: 1 as u32 })
    out.push(AddRegReg { dst: Rsi, src: Rcx })
    out.push(Jmp { label: lbl_gc_mark_push_copy })
    out.push(Label { id: lbl_gc_mark_push_copy_done })
    out.push(TestRegReg { dst: Rdi, src: Rdi })
    out.push(Je { label: lbl_gc_mark_push_no_free })
    out.push(MovRegMemReg { dst: Rcx, base: R12, offset: 0 })
    out.push(MovRegImm32 { reg: Rdx, imm: 0 as u32 })
    out.push(MovRegReg { dst: R8, src: Rdi })
    out.push(CallImport { slot: heap_free_slot })
    out.push(Label { id: lbl_gc_mark_push_no_free })
    out.push(MovRegRspOffset { dst: R10, offset: 80 })
    out.push(MovMemRegReg { base: R12, offset: 64, src: R14 })
    out.push(MovMemRegReg { base: R12, offset: 72, src: R10 })
    out.push(Jmp { label: lbl_gc_mark_push_store })
    out.push(Label { id: lbl_gc_mark_push_has_cap })
    out.push(MovRegMemReg { dst: R14, base: R12, offset: 64 })
    out.push(Label { id: lbl_gc_mark_push_store })
    out.push(MovRegReg { dst: Rax, src: Rbx })
    out.push(MovRegImm32 { reg: Rcx, imm: 3 as u32 })
    out.push(ShiftLeftCl { dst: Rax })
    out.push(AddRegReg { dst: R14, src: Rax })
    out.push(MovMemRegReg { base: R14, offset: 0, src: R13 })
    out.push(MovRegImm32 { reg: Rcx, imm: 1 as u32 })
    out.push(AddRegReg { dst: Rbx, src: Rcx })
    out.push(MovMemRegReg { base: R12, offset: 80, src: Rbx })
    out.push(MovRegImm32 { reg: Rax, imm: 0 as u32 })
    out.push(Label { id: lbl_gc_mark_push_done })
    out.push(MovRegRspOffset { dst: Rbx, offset: 32 })
    out.push(MovRegRspOffset { dst: R12, offset: 40 })
    out.push(MovRegRspOffset { dst: R13, offset: 48 })
    out.push(MovRegRspOffset { dst: R14, offset: 56 })
    out.push(MovRegRspOffset { dst: Rdi, offset: 64 })
    out.push(MovRegRspOffset { dst: Rsi, offset: 72 })
    out.push(AddRsp { imm: 120 as u32 })
    out.push(Ret)
}

micro x64_lower_gc_emit_collect(state: X64LowerState, 
    heap_free_slot: usize,
    mut out: ArrayList<X64Instruction>
) -> unit {
    let lbl_gc_collect_heap: LabelId = x64_lower_block_label(state, state.current_function, block_id(1 as u32))
    let lbl_gc_collect_clear: LabelId = x64_lower_block_label(state, state.current_function, block_id(2 as u32))
    let lbl_gc_collect_clear_done: LabelId = x64_lower_block_label(state, state.current_function, block_id(3 as u32))
    let lbl_gc_collect_frame: LabelId = x64_lower_block_label(state, state.current_function, block_id(4 as u32))
    let lbl_gc_collect_frame_done: LabelId = x64_lower_block_label(state, state.current_function, block_id(5 as u32))
    let lbl_gc_collect_slot: LabelId = x64_lower_block_label(state, state.current_function, block_id(6 as u32))
    let lbl_gc_collect_slot_done: LabelId = x64_lower_block_label(state, state.current_function, block_id(7 as u32))
    let lbl_gc_collect_slot_next: LabelId = x64_lower_block_label(state, state.current_function, block_id(8 as u32))
    let lbl_gc_collect_drain: LabelId = x64_lower_block_label(state, state.current_function, block_id(9 as u32))
    let lbl_gc_collect_drain_one: LabelId = x64_lower_block_label(state, state.current_function, block_id(10 as u32))
    let lbl_gc_collect_drain_done: LabelId = x64_lower_block_label(state, state.current_function, block_id(11 as u32))
    let lbl_gc_collect_pref_loop: LabelId = x64_lower_block_label(state, state.current_function, block_id(12 as u32))
    let lbl_gc_collect_pref_done: LabelId = x64_lower_block_label(state, state.current_function, block_id(13 as u32))
    let lbl_gc_collect_pref_next: LabelId = x64_lower_block_label(state, state.current_function, block_id(14 as u32))
    let lbl_gc_collect_elem_refs: LabelId = x64_lower_block_label(state, state.current_function, block_id(15 as u32))
    let lbl_gc_collect_elem_start: LabelId = x64_lower_block_label(state, state.current_function, block_id(16 as u32))
    let lbl_gc_collect_elem_outer: LabelId = x64_lower_block_label(state, state.current_function, block_id(17 as u32))
    let lbl_gc_collect_elem_inner: LabelId = x64_lower_block_label(state, state.current_function, block_id(18 as u32))
    let lbl_gc_collect_elem_inner_done: LabelId = x64_lower_block_label(state, state.current_function, block_id(19 as u32))
    let lbl_gc_collect_elem_next: LabelId = x64_lower_block_label(state, state.current_function, block_id(20 as u32))
    let lbl_gc_collect_sweep: LabelId = x64_lower_block_label(state, state.current_function, block_id(21 as u32))
    let lbl_gc_collect_sweep_done: LabelId = x64_lower_block_label(state, state.current_function, block_id(22 as u32))
    let lbl_gc_collect_sweep_live: LabelId = x64_lower_block_label(state, state.current_function, block_id(23 as u32))
    let lbl_gc_collect_done: LabelId = x64_lower_block_label(state, state.current_function, block_id(24 as u32))
    out.push(Label { id: state.gc_collect_label })
    out.push(TestRegReg { dst: Rcx, src: Rcx })
    out.push(Jne { label: lbl_gc_collect_heap })
    out.push(MovRegImm32 { reg: Rax, imm: 1 as u32 })
    out.push(Ret)
    out.push(Label { id: lbl_gc_collect_heap })
    out.push(SubRsp { imm: 152 as u32 })
    out.push(MovRspOffsetReg32 { offset: 32, src: Rbx })
    out.push(MovRspOffsetReg32 { offset: 40, src: R12 })
    out.push(MovRspOffsetReg32 { offset: 48, src: R13 })
    out.push(MovRspOffsetReg32 { offset: 56, src: R14 })
    out.push(MovRspOffsetReg32 { offset: 64, src: Rsi })
    out.push(MovRspOffsetReg32 { offset: 72, src: Rdi })
    out.push(MovRegReg { dst: R12, src: Rcx })
    out.push(MovRspOffsetReg32 { offset: 80, src: Rdx })
    # 阶段 1：清除旧标记。
    out.push(MovRegMemReg { dst: R13, base: R12, offset: 16 })
    out.push(Label { id: lbl_gc_collect_clear })
    out.push(TestRegReg { dst: R13, src: R13 })
    out.push(Je { label: lbl_gc_collect_clear_done })
    out.push(MovRegImm32 { reg: Rbx, imm: 0 as u32 })
    out.push(MovMemRegReg { base: R13, offset: -8, src: Rbx })
    out.push(MovRegMemReg { dst: R13, base: R13, offset: -80 })
    out.push(Jmp { label: lbl_gc_collect_clear })
    out.push(Label { id: lbl_gc_collect_clear_done })
    # 阶段 2：扫描根帧发布标记。
    out.push(MovRegMemReg { dst: R13, base: R12, offset: 8 })
    out.push(Label { id: lbl_gc_collect_frame })
    out.push(TestRegReg { dst: R13, src: R13 })
    out.push(Je { label: lbl_gc_collect_frame_done })
    out.push(MovRegMemReg { dst: R14, base: R13, offset: 8 })
    out.push(MovRegImm32 { reg: Rsi, imm: 0 as u32 })
    out.push(Label { id: lbl_gc_collect_slot })
    out.push(CmpRegReg { dst: Rsi, src: R14 })
    out.push(Je { label: lbl_gc_collect_slot_done })
    out.push(MovRegReg { dst: Rbx, src: Rsi })
    out.push(MovRegImm32 { reg: Rcx, imm: 3 as u32 })
    out.push(ShiftLeftCl { dst: Rbx })
    out.push(AddRegReg { dst: Rbx, src: R13 })
    out.push(MovRegMemReg { dst: Rbx, base: Rbx, offset: 16 })
    out.push(TestRegReg { dst: Rbx, src: Rbx })
    out.push(Je { label: lbl_gc_collect_slot_next })
    out.push(MovRegReg { dst: Rcx, src: R12 })
    out.push(MovRegReg { dst: Rdx, src: Rbx })
    out.push(CallLabel { label: state.gc_mark_push_label })
    out.push(Label { id: lbl_gc_collect_slot_next })
    out.push(MovRegImm32 { reg: Rcx, imm: 1 as u32 })
    out.push(AddRegReg { dst: Rsi, src: Rcx })
    out.push(Jmp { label: lbl_gc_collect_slot })
    out.push(Label { id: lbl_gc_collect_slot_done })
    out.push(MovRegMemReg { dst: R13, base: R13, offset: 0 })
    out.push(Jmp { label: lbl_gc_collect_frame })
    out.push(Label { id: lbl_gc_collect_frame_done })
    # 阶段 3：排空标记栈并追踪对象引用。
    out.push(Label { id: lbl_gc_collect_drain })
    out.push(MovRegMemReg { dst: R14, base: R12, offset: 80 })
    out.push(TestRegReg { dst: R14, src: R14 })
    out.push(Jne { label: lbl_gc_collect_drain_one })
    out.push(Jmp { label: lbl_gc_collect_drain_done })
    out.push(Label { id: lbl_gc_collect_drain_one })
    out.push(MovRegImm32 { reg: Rcx, imm: 1 as u32 })
    out.push(SubRegReg { dst: R14, src: Rcx })
    out.push(MovMemRegReg { base: R12, offset: 80, src: R14 })
    out.push(MovRegMemReg { dst: R13, base: R12, offset: 64 })
    out.push(MovRegReg { dst: Rbx, src: R14 })
    out.push(MovRegImm32 { reg: Rcx, imm: 3 as u32 })
    out.push(ShiftLeftCl { dst: Rbx })
    out.push(AddRegReg { dst: R13, src: Rbx })
    out.push(MovRegMemReg { dst: R13, base: R13, offset: 0 })
    # 追踪前缀引用偏移。
    out.push(MovRegMemReg { dst: Rbx, base: R13, offset: -56 })
    out.push(MovRegMemReg { dst: R14, base: R13, offset: -48 })
    out.push(MovRegImm32 { reg: Rsi, imm: 0 as u32 })
    out.push(Label { id: lbl_gc_collect_pref_loop })
    out.push(CmpRegReg { dst: Rsi, src: R14 })
    out.push(Je { label: lbl_gc_collect_pref_done })
    out.push(MovRegReg { dst: R8, src: Rsi })
    out.push(MovRegImm32 { reg: Rcx, imm: 3 as u32 })
    out.push(ShiftLeftCl { dst: R8 })
    out.push(AddRegReg { dst: R8, src: Rbx })
    out.push(MovRegMemReg { dst: R9, base: R8, offset: 0 })
    out.push(AddRegReg { dst: R9, src: R13 })
    out.push(MovRegMemReg { dst: R10, base: R9, offset: 0 })
    out.push(TestRegReg { dst: R10, src: R10 })
    out.push(Je { label: lbl_gc_collect_pref_next })
    out.push(MovRegReg { dst: Rcx, src: R12 })
    out.push(MovRegReg { dst: Rdx, src: R10 })
    out.push(CallLabel { label: state.gc_mark_push_label })
    out.push(Label { id: lbl_gc_collect_pref_next })
    out.push(MovRegImm32 { reg: Rcx, imm: 1 as u32 })
    out.push(AddRegReg { dst: Rsi, src: Rcx })
    out.push(Jmp { label: lbl_gc_collect_pref_loop })
    out.push(Label { id: lbl_gc_collect_pref_done })
    # 追踪重复元素区域引用。
    out.push(MovRegMemReg { dst: R14, base: R13, offset: -24 })
    out.push(TestRegReg { dst: R14, src: R14 })
    out.push(Je { label: lbl_gc_collect_drain })
    out.push(MovRegMemReg { dst: R8, base: R13, offset: -40 })
    out.push(MovRspOffsetReg32 { offset: 96, src: R8 })
    out.push(MovRegMemReg { dst: R8, base: R13, offset: -32 })
    out.push(MovRspOffsetReg32 { offset: 104, src: R8 })
    out.push(TestRegReg { dst: R8, src: R8 })
    out.push(Jne { label: lbl_gc_collect_elem_refs })
    out.push(Jmp { label: lbl_gc_collect_drain })
    out.push(Label { id: lbl_gc_collect_elem_refs })
    out.push(MovRegMemReg { dst: R8, base: R13, offset: -16 })
    out.push(MovRspOffsetReg32 { offset: 112, src: R8 })
    out.push(Label { id: lbl_gc_collect_elem_start })
    out.push(MovRegImm32 { reg: R8, imm: 0 as u32 })
    out.push(MovRspOffsetReg32 { offset: 88, src: R8 })
    out.push(Label { id: lbl_gc_collect_elem_outer })
    out.push(MovRegRspOffset { dst: R8, offset: 88 })
    out.push(MovRegMemReg { dst: R14, base: R13, offset: -24 })
    out.push(CmpRegReg { dst: R8, src: R14 })
    out.push(Je { label: lbl_gc_collect_drain })
    out.push(MovRegMemReg { dst: R9, base: R13, offset: -64 })
    out.push(MovRegRspOffset { dst: R10, offset: 112 })
    out.push(MovRegReg { dst: R11, src: R8 })
    out.push(ImulRegReg { dst: R11, src: R10 })
    out.push(AddRegReg { dst: R9, src: R11 })
    out.push(AddRegReg { dst: R9, src: R13 })
    out.push(MovRspOffsetReg32 { offset: 128, src: R9 })
    out.push(MovRegImm32 { reg: R8, imm: 0 as u32 })
    out.push(MovRspOffsetReg32 { offset: 120, src: R8 })
    out.push(Label { id: lbl_gc_collect_elem_inner })
    out.push(MovRegRspOffset { dst: R8, offset: 120 })
    out.push(MovRegRspOffset { dst: R9, offset: 104 })
    out.push(CmpRegReg { dst: R8, src: R9 })
    out.push(Je { label: lbl_gc_collect_elem_inner_done })
    out.push(MovRegRspOffset { dst: R10, offset: 96 })
    out.push(MovRegReg { dst: R11, src: R8 })
    out.push(MovRegImm32 { reg: Rcx, imm: 3 as u32 })
    out.push(ShiftLeftCl { dst: R11 })
    out.push(AddRegReg { dst: R10, src: R11 })
    out.push(MovRegMemReg { dst: R10, base: R10, offset: 0 })
    out.push(MovRegRspOffset { dst: R9, offset: 128 })
    out.push(AddRegReg { dst: R9, src: R10 })
    out.push(MovRegMemReg { dst: R10, base: R9, offset: 0 })
    out.push(TestRegReg { dst: R10, src: R10 })
    out.push(Je { label: lbl_gc_collect_elem_next })
    out.push(MovRegReg { dst: Rcx, src: R12 })
    out.push(MovRegReg { dst: Rdx, src: R10 })
    out.push(CallLabel { label: state.gc_mark_push_label })
    out.push(Label { id: lbl_gc_collect_elem_next })
    out.push(MovRegRspOffset { dst: R8, offset: 120 })
    out.push(MovRegImm32 { reg: Rcx, imm: 1 as u32 })
    out.push(AddRegReg { dst: R8, src: Rcx })
    out.push(MovRspOffsetReg32 { offset: 120, src: R8 })
    out.push(Jmp { label: lbl_gc_collect_elem_inner })
    out.push(Label { id: lbl_gc_collect_elem_inner_done })
    out.push(MovRegRspOffset { dst: R8, offset: 88 })
    out.push(MovRegImm32 { reg: Rcx, imm: 1 as u32 })
    out.push(AddRegReg { dst: R8, src: Rcx })
    out.push(MovRspOffsetReg32 { offset: 88, src: R8 })
    out.push(Jmp { label: lbl_gc_collect_elem_outer })
    # 阶段 4：清扫未标记对象。
    out.push(Label { id: lbl_gc_collect_drain_done })
    out.push(MovRegImm32 { reg: Rdi, imm: 0 as u32 })
    out.push(MovRegReg { dst: Rsi, src: R12 })
    out.push(MovRegImm32 { reg: Rcx, imm: 16 as u32 })
    out.push(AddRegReg { dst: Rsi, src: Rcx })
    out.push(MovRegMemReg { dst: R13, base: R12, offset: 16 })
    out.push(Label { id: lbl_gc_collect_sweep })
    out.push(TestRegReg { dst: R13, src: R13 })
    out.push(Je { label: lbl_gc_collect_sweep_done })
    out.push(MovRegMemReg { dst: R14, base: R13, offset: -80 })
    out.push(MovRegMemReg { dst: Rbx, base: R13, offset: -8 })
    out.push(TestRegReg { dst: Rbx, src: Rbx })
    out.push(Jne { label: lbl_gc_collect_sweep_live })
    out.push(MovMemRegReg { base: Rsi, offset: 0, src: R14 })
    out.push(MovRegMemReg { dst: R8, base: R12, offset: 32 })
    out.push(MovRegImm32 { reg: Rcx, imm: 1 as u32 })
    out.push(SubRegReg { dst: R8, src: Rcx })
    out.push(MovMemRegReg { base: R12, offset: 32, src: R8 })
    out.push(MovRegMemReg { dst: R8, base: R12, offset: 40 })
    out.push(AddRegReg { dst: R8, src: Rcx })
    out.push(MovMemRegReg { base: R12, offset: 40, src: R8 })
    out.push(MovRegMemReg { dst: R8, base: R12, offset: 48 })
    out.push(MovRegMemReg { dst: R9, base: R13, offset: -72 })
    out.push(SubRegReg { dst: R8, src: R9 })
    out.push(MovMemRegReg { base: R12, offset: 48, src: R8 })
    out.push(MovRegImm32 { reg: Rcx, imm: 1 as u32 })
    out.push(AddRegReg { dst: Rdi, src: Rcx })
    out.push(MovRegMemReg { dst: Rcx, base: R12, offset: 0 })
    out.push(MovRegImm32 { reg: Rdx, imm: 0 as u32 })
    out.push(MovRegReg { dst: R8, src: R13 })
    out.push(MovRegImm32 { reg: R9, imm: 80 as u32 })
    out.push(SubRegReg { dst: R8, src: R9 })
    out.push(CallImport { slot: heap_free_slot })
    out.push(MovRegReg { dst: R13, src: R14 })
    out.push(Jmp { label: lbl_gc_collect_sweep })
    out.push(Label { id: lbl_gc_collect_sweep_live })
    out.push(MovRegImm32 { reg: Rbx, imm: 0 as u32 })
    out.push(MovMemRegReg { base: R13, offset: -8, src: Rbx })
    out.push(MovRegReg { dst: Rsi, src: R13 })
    out.push(MovRegImm32 { reg: Rcx, imm: 80 as u32 })
    out.push(SubRegReg { dst: Rsi, src: Rcx })
    out.push(MovRegReg { dst: R13, src: R14 })
    out.push(Jmp { label: lbl_gc_collect_sweep })
    out.push(Label { id: lbl_gc_collect_sweep_done })
    out.push(MovRegRspOffset { dst: R8, offset: 80 })
    out.push(TestRegReg { dst: R8, src: R8 })
    out.push(Je { label: lbl_gc_collect_done })
    out.push(MovMemRegReg { base: R8, offset: 0, src: Rdi })
    out.push(Label { id: lbl_gc_collect_done })
    out.push(MovRegImm32 { reg: Rax, imm: 0 as u32 })
    out.push(MovRegRspOffset { dst: Rbx, offset: 32 })
    out.push(MovRegRspOffset { dst: R12, offset: 40 })
    out.push(MovRegRspOffset { dst: R13, offset: 48 })
    out.push(MovRegRspOffset { dst: R14, offset: 56 })
    out.push(MovRegRspOffset { dst: Rsi, offset: 64 })
    out.push(MovRegRspOffset { dst: Rdi, offset: 72 })
    out.push(AddRsp { imm: 152 as u32 })
    out.push(Ret)
}

micro x64_lower_gc_emit_stats(state: X64LowerState, mut out: ArrayList<X64Instruction>) -> unit {
    let lbl_gc_stats_heap: LabelId = x64_lower_block_label(state, state.current_function, block_id(1 as u32))
    let lbl_gc_stats_out: LabelId = x64_lower_block_label(state, state.current_function, block_id(2 as u32))
    out.push(Label { id: state.gc_stats_label_entry })
    out.push(TestRegReg { dst: Rcx, src: Rcx })
    out.push(Jne { label: lbl_gc_stats_heap })
    out.push(MovRegImm32 { reg: Rax, imm: 1 as u32 })
    out.push(Ret)
    out.push(Label { id: lbl_gc_stats_heap })
    out.push(TestRegReg { dst: Rdx, src: Rdx })
    out.push(Jne { label: lbl_gc_stats_out })
    out.push(MovRegImm32 { reg: Rax, imm: 1 as u32 })
    out.push(Ret)
    out.push(Label { id: lbl_gc_stats_out })
    out.push(MovRegMemReg { dst: R8, base: Rcx, offset: 24 })
    out.push(MovMemRegReg { base: Rdx, offset: 0, src: R8 })
    out.push(MovRegMemReg { dst: R8, base: Rcx, offset: 32 })
    out.push(MovMemRegReg { base: Rdx, offset: 8, src: R8 })
    out.push(MovRegMemReg { dst: R8, base: Rcx, offset: 40 })
    out.push(MovMemRegReg { base: Rdx, offset: 16, src: R8 })
    out.push(MovRegMemReg { dst: R8, base: Rcx, offset: 48 })
    out.push(MovMemRegReg { base: Rdx, offset: 24, src: R8 })
    out.push(MovRegMemReg { dst: R8, base: Rcx, offset: 56 })
    out.push(MovMemRegReg { base: Rdx, offset: 32, src: R8 })
    out.push(MovRegImm32 { reg: Rax, imm: 0 as u32 })
    out.push(Ret)
}

# 在模块文本末尾一次性发射全部映像内 GC 服务。
micro x64_lower_gc_emit_runtime(mut state: X64LowerState) -> unit {
    if state.gc_runtime_emitted {
        return
    }
    state.gc_runtime_emitted = true
    let proc_heap_slot: usize = state.imports.ensure("@win32:GetProcessHeap", "kernel32.dll", "GetProcessHeap")
    let heap_alloc_slot: usize = state.imports.ensure("@win32:HeapAlloc", "kernel32.dll", "HeapAlloc")
    let heap_free_slot: usize = state.imports.ensure("@win32:HeapFree", "kernel32.dll", "HeapFree")
    let mut out: ArrayList<X64Instruction> = ArrayList::new(0)
    state.current_function = state.gc_create_function
    x64_lower_gc_emit_create(state, proc_heap_slot, heap_alloc_slot, out)
    state.current_function = state.gc_destroy_function
    x64_lower_gc_emit_destroy(state, heap_free_slot, out)
    state.current_function = state.gc_push_frame_function
    x64_lower_gc_emit_push_frame(state, heap_alloc_slot, out)
    state.current_function = state.gc_set_root_function
    x64_lower_gc_emit_set_root(state, out)
    state.current_function = state.gc_pop_frame_function
    x64_lower_gc_emit_pop_frame(state, heap_free_slot, out)
    state.current_function = state.gc_allocate_function
    x64_lower_gc_emit_allocate(state, heap_alloc_slot, out)
    state.current_function = state.gc_mark_push_function
    x64_lower_gc_emit_mark_push(state, heap_alloc_slot, heap_free_slot, out)
    state.current_function = state.gc_collect_function
    x64_lower_gc_emit_collect(state, heap_free_slot, out)
    state.current_function = state.gc_stats_function
    x64_lower_gc_emit_stats(state, out)
    let mut index: usize = 0
    while index < out.length() {
        state.encoder.push(out⁅index⁆)
        index = index + 1
    }
}
