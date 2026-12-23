namespace nyar.emitter.native.host.node;

using nyar.emitter.native.host.node;
using nyar.emitter.native.abi.{native_abi_slot_offset};

# Node 宿主桥栈帧槽位：只把宿主槽序号交给 Native ABI 帧布局服务。

micro node_host_frame_slot(base: u32, index: u32) -> i32 {
    return native_abi_slot_offset(base, index as usize)
}