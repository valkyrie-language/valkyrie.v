namespace nyar.emitter.native.runtime;

using nyar.emitter.native.runtime;
using std.collection.{ArrayList};

# 运行时 GC ABI：发射器只计算布局追踪描述符、根位置与安全点，
# 并生成对 Runtime/GC 的调用；堆、标记、清扫、统计算法不在此层实现。

structure NativeGcHeapHandle {
    value: u64
}

structure NativeGcRootFrameId {
    value: u32
}

structure NativeGcDescriptorId {
    value: u32
}

structure NativeGcRootSlot {
    stack_offset: i32
    type_tag: u32
}

structure NativeGcTraceDescriptor {
    id: NativeGcDescriptorId
    object_bytes: u32
    reference_offsets: [u32]
}

structure NativeGcRootFrame {
    id: NativeGcRootFrameId
    slots: [NativeGcRootSlot]
}

unite NativeGcAbiOperation {
    CreateHeap
    DestroyHeap { heap: NativeGcHeapHandle }
    EnterRootFrame { frame: NativeGcRootFrameId }
    LeaveRootFrame { frame: NativeGcRootFrameId }
    AllocateObject {
        heap: NativeGcHeapHandle,
        descriptor: NativeGcDescriptorId,
        object_bytes: u32
    }
    Collect { heap: NativeGcHeapHandle }
    QueryStats { heap: NativeGcHeapHandle }
}

structure NativeGcAbiCall {
    operation: NativeGcAbiOperation
    safepoint_offset: u32
}

structure NativeGcTraceDescriptorTable {
    descriptors: [NativeGcTraceDescriptor]
}

micro native_gc_trace_descriptor(
    id_value: u32,
    object_bytes: u32,
    reference_offsets: [u32]
) -> NativeGcTraceDescriptor {
    return NativeGcTraceDescriptor {
        id: NativeGcDescriptorId { value: id_value },
        object_bytes: object_bytes,
        reference_offsets: reference_offsets
    }
}

micro native_gc_root_frame(id_value: u32, slots: [NativeGcRootSlot]) -> NativeGcRootFrame {
    return NativeGcRootFrame {
        id: NativeGcRootFrameId { value: id_value },
        slots: slots
    }
}

micro native_gc_abi_call_at(operation: NativeGcAbiOperation, safepoint_offset: u32) -> NativeGcAbiCall {
    return NativeGcAbiCall {
        operation: operation,
        safepoint_offset: safepoint_offset
    }
}