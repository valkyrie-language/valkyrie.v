namespace nyar.emitter.native.host.node;

using nyar.emitter.native.host.node;

using nyar.emitter.native.x64.frame.{X64FramePlan, x64_frame_local_offset};

# Node 宿主桥栈帧槽位：槽位由具体 x64 帧计划计算，宿主演适配层不自行算 32/16 常量。
micro node_host_frame_slot(plan: X64FramePlan, index: u32) -> i32 {
    return x64_frame_local_offset(plan, index)
}
