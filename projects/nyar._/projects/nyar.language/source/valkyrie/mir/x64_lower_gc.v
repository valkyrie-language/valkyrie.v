namespace nyar.language.valkyrie.mir;

using nyar.language.valkyrie.mir;

using std.collection::{ArrayList};
using std.data.text.valkyrie;
using std.data.binary.x64::{X64Instruction, Label, LeaDataRelative, LeaRspOffset, LeaRipRelative};
using std.data.binary.x64::{MovRegImm32, MovRegReg, MovRegMemReg, MovMemRegReg, MovMemRegImm32};
using std.data.binary.x64::{MovRegRspOffset, MovRspOffsetReg32, MovRspOffsetImm32, CmpRegImm32, Je, Jne, CallImport};
using std.data.binary.x64::{Reg64, Rax, Rcx, Rdx, R8};

# 原生目标共享托管堆 ABI 合同（v0）。
# 对应宿主运行时导出：
#   nyar_gc_v0_create() -> *mut Heap
#   nyar_gc_v0_destroy(heap)
#   nyar_gc_v0_push_frame(heap, slots) -> Status
#   nyar_gc_v0_set_root(heap, slot, base) -> Status
#   nyar_gc_v0_pop_frame(heap) -> Status
#   nyar_gc_v0_allocate(heap, alignment, prefix, element, count, out) -> Status
#   nyar_gc_v0_collect(heap, swept) -> Status
#   nyar_gc_v0_hold_host_root / resolve_host_root / release_host_root
#
# 堆句柄保存在 `.data` 节 `__gc_heap` 槽中，首次进入时懒创建；对象分配统一走
# `nyar_gc_v0_allocate`，根通过每个函数的根帧发布，回收只在显式安全点触发。
# 描述符 `RegionV0 { bytes, reference_offsets, reference_count }` 在调用点栈上构造，
# 运行时会复制描述符，因此栈槽可在调用返回后复用。

micro x64_lower_gc_dll() -> utf8 {
    return "interpreter_runtime_native.dll"
}

micro x64_lower_gc_heap_label() -> utf8 {
    return "__gc_heap"
}

micro x64_lower_gc_import_create(state: X64LowerState) -> usize {
    return x64_lower_ensure_import(state, "@gc:nyar_gc_v0_create", x64_lower_gc_dll(), "nyar_gc_v0_create")
}

micro x64_lower_gc_import_destroy(state: X64LowerState) -> usize {
    return x64_lower_ensure_import(state, "@gc:nyar_gc_v0_destroy", x64_lower_gc_dll(), "nyar_gc_v0_destroy")
}

micro x64_lower_gc_import_push_frame(state: X64LowerState) -> usize {
    return x64_lower_ensure_import(state, "@gc:nyar_gc_v0_push_frame", x64_lower_gc_dll(), "nyar_gc_v0_push_frame")
}

micro x64_lower_gc_import_set_root(state: X64LowerState) -> usize {
    return x64_lower_ensure_import(state, "@gc:nyar_gc_v0_set_root", x64_lower_gc_dll(), "nyar_gc_v0_set_root")
}

micro x64_lower_gc_import_pop_frame(state: X64LowerState) -> usize {
    return x64_lower_ensure_import(state, "@gc:nyar_gc_v0_pop_frame", x64_lower_gc_dll(), "nyar_gc_v0_pop_frame")
}

micro x64_lower_gc_import_allocate(state: X64LowerState) -> usize {
    return x64_lower_ensure_import(state, "@gc:nyar_gc_v0_allocate", x64_lower_gc_dll(), "nyar_gc_v0_allocate")
}

micro x64_lower_gc_import_collect(state: X64LowerState) -> usize {
    return x64_lower_ensure_import(state, "@gc:nyar_gc_v0_collect", x64_lower_gc_dll(), "nyar_gc_v0_collect")
}

micro x64_lower_gc_import_stats(state: X64LowerState) -> usize {
    return x64_lower_ensure_import(state, "@gc:nyar_gc_v0_stats", x64_lower_gc_dll(), "nyar_gc_v0_stats")
}

# 懒创建堆句柄：`__gc_heap` 为空时调用 create 并写回 `.data` 槽。
micro x64_lower_gc_ensure_heap(state: X64LowerState, mut out: ArrayList<X64Instruction>) -> unit {
    let heap_label: utf8 = x64_lower_gc_heap_label()
    x64_lower_add_data_slot(state, heap_label)
    let create_slot: usize = x64_lower_gc_import_create(state)
    let ready_label: utf8 = x64_lower_next_label(state, "gc:heap")
    out.push(LeaDataRelative { dst: Rax, label: heap_label })
    out.push(MovRegMemReg { dst: Rcx, base: Rax, offset: 0 })
    out.push(CmpRegImm32 { reg: Rcx, imm: 0 as u32 })
    out.push(Jne { label: ready_label })
    out.push(CallImport { slot: create_slot })
    out.push(MovRegReg { dst: Rcx, src: Rax })
    out.push(LeaDataRelative { dst: Rax, label: heap_label })
    out.push(MovMemRegReg { base: Rax, offset: 0, src: Rcx })
    out.push(Label { name: ready_label })
}

# 读取堆句柄到目标寄存器。
micro x64_lower_gc_load_heap(out: ArrayList<X64Instruction>, dst: Reg64) -> unit {
    out.push(LeaDataRelative { dst: Rax, label: x64_lower_gc_heap_label() })
    out.push(MovRegMemReg { dst: dst, base: Rax, offset: 0 })
}

# 函数序言：进入根帧并预留 `slot_count` 个根槽（运行时将槽清零）。
micro x64_lower_gc_enter_frame(state: X64LowerState, slot_count: usize, mut out: ArrayList<X64Instruction>) -> unit {
    x64_lower_gc_ensure_heap(state, out)
    let push_slot: usize = x64_lower_gc_import_push_frame(state)
    x64_lower_gc_load_heap(out, Rcx)
    out.push(MovRegImm32 { reg: Rdx, imm: slot_count as u32 })
    out.push(CallImport { slot: push_slot })
}

# 函数所有返回路径：退出根帧。调用会破坏易失寄存器，返回值应在调用后从栈槽恢复。
micro x64_lower_gc_leave_frame(state: X64LowerState, mut out: ArrayList<X64Instruction>) -> unit {
    let pop_slot: usize = x64_lower_gc_import_pop_frame(state)
    x64_lower_gc_load_heap(out, Rcx)
    out.push(CallImport { slot: pop_slot })
}

# 发布/清除当前帧的根槽：`value_offset` 指向保存对象基址的栈槽，0 表示清槽。
# 非堆地址（整数、静态 rdata 地址）会被运行时拒绝且不改变槽，调用方可忽略返回值。
micro x64_lower_gc_publish_root(
    state: X64LowerState,
    slot_index: usize,
    value_offset: i32,
    mut out: ArrayList<X64Instruction>
) -> unit {
    let set_slot: usize = x64_lower_gc_import_set_root(state)
    x64_lower_gc_load_heap(out, Rcx)
    out.push(MovRegImm32 { reg: Rdx, imm: slot_index as u32 })
    out.push(MovRegRspOffset { dst: R8, offset: value_offset })
    out.push(CallImport { slot: set_slot })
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
    reference_offsets_label: utf8,
    reference_count: u32,
    mut out: ArrayList<X64Instruction>
) -> unit {
    out.push(MovRegImm32 { reg: Rax, imm: bytes })
    out.push(MovRspOffsetReg32 { offset: desc_offset, src: Rax })
    if reference_offsets_label.length() > 0 {
        out.push(LeaRipRelative { dst: Rax, label: reference_offsets_label })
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
    reference_offsets_label: utf8,
    reference_count: u32,
    mut out: ArrayList<X64Instruction>
) -> unit {
    out.push(MovRegRspOffset { dst: Rax, offset: bytes_offset })
    out.push(MovRspOffsetReg32 { offset: desc_offset, src: Rax })
    if reference_offsets_label.length() > 0 {
        out.push(LeaRipRelative { dst: Rax, label: reference_offsets_label })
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
    reference_offsets_label: utf8,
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
    reference_offsets_label: utf8,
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
    prefix_refs_label: utf8,
    prefix_ref_count: u32,
    element_refs_label: utf8,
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
    let alloc_slot: usize = x64_lower_gc_import_allocate(state)
    x64_lower_gc_load_heap(out, Rcx)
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
    out.push(CallImport { slot: alloc_slot })
    # 输出槽仅在成功时有效：非零状态先清空输出槽，再统一加载到 Rax。
    let alloc_ok_label: utf8 = x64_lower_next_label(state, "gc:alloc")
    out.push(CmpRegImm32 { reg: Rax, imm: 0 as u32 })
    out.push(Je { label: alloc_ok_label })
    out.push(MovRspOffsetImm32 { offset: out_offset, value: 0 as u32 })
    out.push(Label { name: alloc_ok_label })
    out.push(MovRegRspOffset { dst: Rax, offset: out_offset })
}

# 显式安全点回收：所有存活对象必须已通过根帧发布；`swept_offset` 接收回收计数。
micro x64_lower_gc_collect(state: X64LowerState, swept_offset: i32, mut out: ArrayList<X64Instruction>) -> unit {
    let collect_slot: usize = x64_lower_gc_import_collect(state)
    x64_lower_gc_load_heap(out, Rcx)
    out.push(LeaRspOffset { dst: Rdx, offset: swept_offset })
    out.push(CallImport { slot: collect_slot })
}

# 查询分阶段统计：`stats_offset` 指向 5 个连续 qword 槽，依次写入
# allocated、live、collected、bytes_live、bytes_allocated。
micro x64_lower_gc_query_stats(state: X64LowerState, stats_offset: i32, mut out: ArrayList<X64Instruction>) -> unit {
    let stats_slot: usize = x64_lower_gc_import_stats(state)
    x64_lower_gc_load_heap(out, Rcx)
    out.push(LeaRspOffset { dst: Rdx, offset: stats_offset })
    out.push(CallImport { slot: stats_slot })
}

micro x64_lower_gc_stats_label() -> utf8 {
    return "__gc_stats"
}

# 确保 `.data` 中统计区（5 个 qword）存在。
micro x64_lower_gc_ensure_stats(state: X64LowerState) -> unit {
    x64_lower_add_data_bytes(state, x64_lower_gc_stats_label(), 40 as u32)
}

# 直接写入 `.data` 统计区：供导出统计查询函数读取，无需调用方栈槽。
micro x64_lower_gc_query_stats_direct(state: X64LowerState, mut out: ArrayList<X64Instruction>) -> unit {
    x64_lower_gc_ensure_stats(state)
    let stats_slot: usize = x64_lower_gc_import_stats(state)
    x64_lower_gc_load_heap(out, Rcx)
    out.push(LeaDataRelative { dst: Rdx, label: x64_lower_gc_stats_label() })
    out.push(CallImport { slot: stats_slot })
}

# 模块卸载路径：销毁堆句柄并清零 `.data` 槽。
micro x64_lower_gc_destroy_heap(state: X64LowerState, mut out: ArrayList<X64Instruction>) -> unit {
    let heap_label: utf8 = x64_lower_gc_heap_label()
    x64_lower_add_data_slot(state, heap_label)
    let destroy_slot: usize = x64_lower_gc_import_destroy(state)
    let done_label: utf8 = x64_lower_next_label(state, "gc:destroy")
    out.push(LeaDataRelative { dst: Rax, label: heap_label })
    out.push(MovRegMemReg { dst: Rcx, base: Rax, offset: 0 })
    out.push(CmpRegImm32 { reg: Rcx, imm: 0 as u32 })
    out.push(Je { label: done_label })
    out.push(CallImport { slot: destroy_slot })
    out.push(LeaDataRelative { dst: Rax, label: heap_label })
    out.push(MovRegImm32 { reg: Rcx, imm: 0 as u32 })
    out.push(MovMemRegReg { base: Rax, offset: 0, src: Rcx })
    out.push(Label { name: done_label })
}
