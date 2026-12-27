namespace nyar.emitter.native.x64.frame;

using nyar.emitter.native.x64.abi.{X64Abi, X64CallLayout, X64ParamPlacement, X64StackPolicy,
    x64_abi_layout_for_count, x64_stack_policy, x64_slot_bytes, x64_return_address_bytes, x64_align_stack};
using std.types.{Result, Fine, Fail};

# x86-64 统一帧计划：entry_rsp 是刚进入函数时的 RSP（返回地址在 [entry_rsp]）。
# 建帧 F 字节后 current_rsp = entry_rsp - F。
#  - 局部值位于 [current_rsp + local_base + slot*8]
#  - 被调方入口栈参数位于 [current_rsp + frame_size + entry_rsp_offset]
#  - 调用方写实参栈槽位于 [current_rsp + entry_rsp_offset - 8]
# 其中最后一条来自：调用前 RSP S = entry_rsp + 8（call 压入返回地址）。
# 所有 32/16 对齐、影子空间与返回地址偏移只在 ABI 布局与帧计划中计算一次。
structure X64FramePlan {
    frame_size: i32
    local_base: i32
    call_stack_area: i32
}

# Bound counts before allocating placements or narrowing to byte offsets.
# Alignment applies to the caller's stack pointer, including the return PC.
micro x64_plan_frame(abi: X64Abi, max_call_args: usize, local_count: usize) -> Result<X64FramePlan, utf8> {
    let policy: X64StackPolicy = x64_stack_policy(abi)
    let capacity: usize = (policy.probe_interval / x64_slot_bytes()) as usize
    if local_count >= capacity || (max_call_args > policy.register_arguments
        && max_call_args - policy.register_arguments >= capacity) { return Fail("frame requires stack probing") }
    let layout: X64CallLayout = x64_abi_layout_for_count(abi, max_call_args)
    let outgoing: i32 = layout.stack_area_bytes
    let required: i32 = outgoing + (local_count as i32) * x64_slot_bytes()
    let pc: i32 = x64_return_address_bytes()
    let size: i32 = x64_align_stack(required + pc, policy.alignment) - pc
    if size >= policy.probe_interval { return Fail("frame requires stack probing") }
    return Fine(X64FramePlan { frame_size: size, local_base: outgoing, call_stack_area: outgoing })
}

micro x64_frame_local_offset(plan: X64FramePlan, slot_index: u32) -> i32 {
    return plan.local_base + (slot_index as i32) * x64_slot_bytes()
}

micro x64_frame_parameter_offset(plan: X64FramePlan, placement: X64ParamPlacement) -> Result<i32, utf8> {
    match placement {
        case Register { reg }:
            return Fail("寄存器参数不应进入入口栈读取路径")
        case Stack { entry_rsp_offset }:
            return Fine(plan.frame_size + entry_rsp_offset)
    }
}

micro x64_frame_call_stack_offset(placement: X64ParamPlacement) -> Result<i32, utf8> {
    match placement {
        case Register { reg }:
            return Fail("寄存器实参不应写入调用栈槽")
        case Stack { entry_rsp_offset }:
            return Fine(entry_rsp_offset - x64_return_address_bytes())
    }
}
