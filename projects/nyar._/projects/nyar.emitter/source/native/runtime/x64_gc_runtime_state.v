namespace nyar.emitter.native.runtime;

using nyar.emitter.native.runtime;
using nyar.emitter.native.link.{EmitterImportBinder};

using std.collection.{ArrayList};
using std.data.binary.x64.{
    LabelId, label_id, X64Encoder, x64_encoder, X64Label, X64Instruction,
    x64_label_offset, x64_set_label
};

# 发射器 GC 运行时状态：共享标签分配、编码器、导入表与数据节；
# GC 堆、标记、清扫算法由 Runtime/GC 拥有，本状态只服务调用生成。

class X64LabelAllocator {
    next_label: u32
}

micro x64_label_allocator() -> X64LabelAllocator {
    return X64LabelAllocator { next_label: 0 as u32 }
}

micro x64_label_allocator_take(mut alloc: X64LabelAllocator) -> LabelId {
    let id: LabelId = label_id(alloc.next_label)
    alloc.next_label = alloc.next_label + 1 as u32
    return id
}

structure X64GcBlockLabel {
    function: u32
    block: u32
    label: LabelId
}

structure X64GcBlockCursor {
    function: u32
    next_block: u32
}

class X64GcRuntimeState {
    label_alloc: X64LabelAllocator
    encoder: X64Encoder
    imports: EmitterImportBinder
    data: ArrayList<u8>
    data_labels: ArrayList<X64Label>
    current_function: u32
    block_labels: ArrayList<X64GcBlockLabel>
    block_cursors: ArrayList<X64GcBlockCursor>
    gc_heap_label: LabelId
    gc_stats_label: LabelId
    gc_create_function: u32
    gc_destroy_function: u32
    gc_push_frame_function: u32
    gc_set_root_function: u32
    gc_pop_frame_function: u32
    gc_allocate_function: u32
    gc_collect_function: u32
    gc_stats_function: u32
    gc_mark_push_function: u32
    gc_create_label: LabelId
    gc_destroy_label: LabelId
    gc_push_frame_label: LabelId
    gc_set_root_label: LabelId
    gc_pop_frame_label: LabelId
    gc_allocate_label: LabelId
    gc_collect_label: LabelId
    gc_stats_label_entry: LabelId
    gc_mark_push_label: LabelId
    gc_runtime_emitted: bool
    gc_context_register: bool
}

micro x64_gc_runtime_state(
    alloc: X64LabelAllocator,
    encoder: X64Encoder,
    imports: EmitterImportBinder,
    data: ArrayList<u8>,
    data_labels: ArrayList<X64Label>
) -> X64GcRuntimeState {
    return X64GcRuntimeState {
        label_alloc: alloc,
        encoder: encoder,
        imports: imports,
        data: data,
        data_labels: data_labels,
        current_function: 0 as u32,
        block_labels: ArrayList::new(0),
        block_cursors: ArrayList::new(0),
        gc_heap_label: label_id(0 as u32),
        gc_stats_label: label_id(0 as u32),
        gc_create_function: 0 as u32,
        gc_destroy_function: 0 as u32,
        gc_push_frame_function: 0 as u32,
        gc_set_root_function: 0 as u32,
        gc_pop_frame_function: 0 as u32,
        gc_allocate_function: 0 as u32,
        gc_collect_function: 0 as u32,
        gc_stats_function: 0 as u32,
        gc_mark_push_function: 0 as u32,
        gc_create_label: label_id(0 as u32),
        gc_destroy_label: label_id(0 as u32),
        gc_push_frame_label: label_id(0 as u32),
        gc_set_root_label: label_id(0 as u32),
        gc_pop_frame_label: label_id(0 as u32),
        gc_allocate_label: label_id(0 as u32),
        gc_collect_label: label_id(0 as u32),
        gc_stats_label_entry: label_id(0 as u32),
        gc_mark_push_label: label_id(0 as u32),
        gc_runtime_emitted: false,
        gc_context_register: false
    }
}

micro x64_gc_new_label(mut state: X64GcRuntimeState) -> LabelId {
    return x64_label_allocator_take(state.label_alloc)
}

micro x64_gc_block_label(mut state: X64GcRuntimeState, function: u32, block: u32) -> LabelId {
    let mut index: usize = 0
    while index < state.block_labels.length() {
        let entry: X64GcBlockLabel = state.block_labels⁅index⁆
        if entry.function == function && entry.block == block {
            return entry.label
        }
        index = index + 1
    }
    let id: LabelId = x64_gc_new_label(state)
    state.block_labels.push(X64GcBlockLabel { function: function, block: block, label: id })
    return id
}

micro x64_gc_new_block(mut state: X64GcRuntimeState, function: u32) -> u32 {
    let mut index: usize = 0
    while index < state.block_cursors.length() {
        let cursor: X64GcBlockCursor = state.block_cursors⁅index⁆
        if cursor.function == function {
            let id: u32 = cursor.next_block
            state.block_cursors⁅index⁆ = X64GcBlockCursor {
                function: function,
                next_block: cursor.next_block + 1 as u32
            }
            return id
        }
        index = index + 1
    }
    state.block_cursors.push(X64GcBlockCursor { function: function, next_block: 1 as u32 })
    return 0 as u32
}

micro x64_gc_next_block(mut state: X64GcRuntimeState) -> LabelId {
    let block: u32 = x64_gc_new_block(state, state.current_function)
    return x64_gc_block_label(state, state.current_function, block)
}

micro x64_gc_add_data_bytes(mut state: X64GcRuntimeState, label: LabelId, bytes: u32) -> u32 {
    let existing: i32 = x64_label_offset(state.data_labels.to_array(), label)
    if existing >= 0 {
        return existing as u32
    }
    let offset: u32 = state.data.length() as u32
    x64_set_label(state.data_labels, label, offset)
    let mut index: usize = 0
    while index < bytes as usize {
        state.data.push(0 as u8)
        index = index + 1
    }
    return offset
}

micro x64_gc_add_data_slot(mut state: X64GcRuntimeState, label: LabelId) -> u32 {
    return x64_gc_add_data_bytes(state, label, 8 as u32)
}