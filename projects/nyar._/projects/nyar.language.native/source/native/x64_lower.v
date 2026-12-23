namespace nyar.language.native.mir;

using nyar.language.native.mir;
using nyar.language.valkyrie.mir;

using std.collection.{ArrayList};
using std.types.{Result};
using std.data.text.valkyrie;
using std.data.binary.x64.{X64Encoder, EncodedModule, x64_encoder, X64Instruction};
using std.data.binary.x64.{Label, SubRsp, AddRsp, MovRegImm32, MovRegImm64, MovRegReg, XorReg, LeaRipRelative};
using std.data.binary.x64.{X64Label, x64_set_label, LabelId, label_id};
using std.data.binary.x64.{MovRegRspOffset, MovRspOffsetReg32, MovRspOffsetImm32, AddRegReg, SubRegReg, ImulRegReg, IdivReg};
using std.data.binary.x64.{MovMemRegReg, MovRegMemReg, LeaRegMem};
using std.data.binary.x64.{AndRegReg, OrRegReg, XorReg64, NotReg};
using std.data.binary.x64.{ShiftLeftCl, ShiftRightArithmeticCl, ShiftRightLogicalCl, DivReg};
using std.data.binary.x64.{CmpRegReg, SetccRax, CmpRegImm32, NegReg, Je, Jne, Jmp, CallLabel, Ret};
using std.data.binary.x64.{SignExtend8, SignExtend16, SignExtend32, ZeroExtend8, ZeroExtend16, ZeroExtend32};
using std.data.binary.x64.{Reg64, Rax, Rcx, Rdx, R8, R9, Rdi, Rsi};
using std.data.binary.x64.{ConditionCode, Equal, NotEqual, Less, LessEqual, Greater, GreaterEqual};
using std.data.binary.x64.{Below, BelowEqual, Above, AboveEqual};
using std.data.binary.x64.{CallImport, X64TextPtrFixup};
using nyar.emitter.native.abi.{native_abi_slot_offset};
using nyar.emitter.native.link.{EmitterImportBinder, emitter_import_binder};
using std.data.binary.pe.{PeNativeImportRequest};

# V 侧 MIR → x86-64 降低的首个可运行子集：
# 整数/布尔常量、局部变量槽、整数算术与比较、一元运算、内部调用、分支与返回。
# 所有 SSA 值与具名局部变量各占 8 字节栈槽；调用约定、帧布局与对齐由 nyar.emitter 的 ABI 服务给出。
# 未覆盖的 MIR 形状以明确错误闭合，不生成占位指令或伪造成功。

structure FunctionId {
    value: i32
}

micro function_id(value: i32) -> FunctionId {
    return FunctionId { value: value }
}

structure BlockId {
    value: u32
}

micro block_id(value: u32) -> BlockId {
    return BlockId { value: value }
}

# 目标计划拥有的函数/标签映射：声明或合成槽位只在这里换成 FunctionId。
structure X64FunctionEntry {
    declaration: i32
    function: FunctionId
}

structure X64FunctionLookup {
    found: bool
    function: FunctionId
}

structure X64FunctionOwnerEntry {
    owner: i32
    function: FunctionId
}

structure X64FunctionLabel {
    function: FunctionId
    label: LabelId
}

structure X64BlockLabel {
    function: FunctionId
    block: BlockId
    label: LabelId
}

structure X64BlockCursor {
    function: FunctionId
    next_block: u32
}

structure X64OptionalLabel {
    present: bool
    label: LabelId
}

micro x64_lower_no_label() -> X64OptionalLabel {
    return X64OptionalLabel { present: false, label: label_id(0) }
}

micro x64_lower_some_label(id: LabelId) -> X64OptionalLabel {
    return X64OptionalLabel { present: true, label: id }
}

structure ValkyrieX64LoweredModule {
    encoded: EncodedModule
    rdata: [u8]
    # 可写数据节：托管堆句柄、分配计数与根帧状态等可变全局槽。
    data: [u8]
    rdata_labels: [X64Label]
    data_labels: [X64Label]
    imports: [PeNativeImportRequest]
    text_ptr_fixups: [X64TextPtrFixup]
}

class X64LowerState {
    encoder: X64Encoder
    rdata: ArrayList<u8>
    rdata_labels: ArrayList<X64Label>
    data: ArrayList<u8>
    data_labels: ArrayList<X64Label>
    string_count: usize
    next_label_value: u32
    next_function_value: i32
    declared_functions: ArrayList<X64FunctionEntry>
    owner_functions: ArrayList<X64FunctionOwnerEntry>
    function_labels: ArrayList<X64FunctionLabel>
    block_labels: ArrayList<X64BlockLabel>
    block_cursors: ArrayList<X64BlockCursor>
    current_function: FunctionId
    gc_heap_label: LabelId
    gc_stats_label: LabelId
    gc_create_function: FunctionId
    gc_destroy_function: FunctionId
    gc_push_frame_function: FunctionId
    gc_set_root_function: FunctionId
    gc_pop_frame_function: FunctionId
    gc_allocate_function: FunctionId
    gc_collect_function: FunctionId
    gc_stats_function: FunctionId
    gc_mark_push_function: FunctionId
    locale_bundle_ptr_function: FunctionId
    locale_bundle_len_function: FunctionId
    stats_query_function: FunctionId
    node_finalize_function: FunctionId
    node_register_function: FunctionId
    gc_create_label: LabelId
    gc_destroy_label: LabelId
    gc_push_frame_label: LabelId
    gc_set_root_label: LabelId
    gc_pop_frame_label: LabelId
    gc_allocate_label: LabelId
    gc_collect_label: LabelId
    gc_stats_label_entry: LabelId
    gc_mark_push_label: LabelId
    locale_bundle_ptr_label: LabelId
    locale_bundle_len_label: LabelId
    stats_query_label: LabelId
    node_finalize_label: LabelId
    node_register_label: LabelId
    imports: EmitterImportBinder
    text_ptr_fixups: ArrayList<X64TextPtrFixup>
    functions: [MirFunction]
    types: [MirTypeDecl]
    type_keys: [utf8]
    type_first: [i32]
    type_alt: [i32]
    type_alias: [utf8]
    type_capacity: usize
    gc_runtime_emitted: bool
    gc_context_register: bool
}

micro x64_lower_state() -> X64LowerState {
    let mut state: X64LowerState = X64LowerState {
        encoder: x64_encoder(),
        rdata: ArrayList::new(0),
        rdata_labels: ArrayList::new(0),
        data: ArrayList::new(0),
        data_labels: ArrayList::new(0),
        string_count: 0,
        next_label_value: 0,
        next_function_value: 0,
        declared_functions: ArrayList::new(0),
        owner_functions: ArrayList::new(0),
        function_labels: ArrayList::new(0),
        block_labels: ArrayList::new(0),
        block_cursors: ArrayList::new(0),
        current_function: function_id(0),
        gc_heap_label: label_id(0),
        gc_stats_label: label_id(0),
        gc_create_function: function_id(0),
        gc_destroy_function: function_id(0),
        gc_push_frame_function: function_id(0),
        gc_set_root_function: function_id(0),
        gc_pop_frame_function: function_id(0),
        gc_allocate_function: function_id(0),
        gc_collect_function: function_id(0),
        gc_stats_function: function_id(0),
        gc_mark_push_function: function_id(0),
        locale_bundle_ptr_function: function_id(0),
        locale_bundle_len_function: function_id(0),
        stats_query_function: function_id(0),
        node_finalize_function: function_id(0),
        node_register_function: function_id(0),
        gc_create_label: label_id(0),
        gc_destroy_label: label_id(0),
        gc_push_frame_label: label_id(0),
        gc_set_root_label: label_id(0),
        gc_pop_frame_label: label_id(0),
        gc_allocate_label: label_id(0),
        gc_collect_label: label_id(0),
        gc_stats_label_entry: label_id(0),
        gc_mark_push_label: label_id(0),
        locale_bundle_ptr_label: label_id(0),
        locale_bundle_len_label: label_id(0),
        stats_query_label: label_id(0),
        node_finalize_label: label_id(0),
        node_register_label: label_id(0),
        imports: emitter_import_binder(),
        text_ptr_fixups: ArrayList::new(0),
        functions: [],
        types: [],
        type_keys: [],
        type_first: [],
        type_alt: [],
        type_alias: [],
        type_capacity: 0,
        gc_runtime_emitted: false,
        gc_context_register: false
    }
    x64_lower_init_target_identities(state)
    return state
}

micro x64_lower_new_label(mut state: X64LowerState) -> LabelId {
    let id: LabelId = label_id(state.next_label_value)
    state.next_label_value = state.next_label_value + 1
    return id
}

micro x64_lower_new_function(mut state: X64LowerState) -> FunctionId {
    let id: FunctionId = function_id(state.next_function_value)
    state.next_function_value = state.next_function_value + 1
    state.block_cursors.push(X64BlockCursor { function: id, next_block: 0 as u32 })
    return id
}

micro x64_lower_init_target_identities(mut state: X64LowerState) -> unit {
    state.gc_heap_label = x64_lower_new_label(state)
    state.gc_stats_label = x64_lower_new_label(state)
    state.gc_create_function = x64_lower_new_function(state)
    state.gc_destroy_function = x64_lower_new_function(state)
    state.gc_push_frame_function = x64_lower_new_function(state)
    state.gc_set_root_function = x64_lower_new_function(state)
    state.gc_pop_frame_function = x64_lower_new_function(state)
    state.gc_allocate_function = x64_lower_new_function(state)
    state.gc_collect_function = x64_lower_new_function(state)
    state.gc_stats_function = x64_lower_new_function(state)
    state.gc_mark_push_function = x64_lower_new_function(state)
    state.locale_bundle_ptr_function = x64_lower_new_function(state)
    state.locale_bundle_len_function = x64_lower_new_function(state)
    state.stats_query_function = x64_lower_new_function(state)
    state.node_finalize_function = x64_lower_new_function(state)
    state.node_register_function = x64_lower_new_function(state)
    state.gc_create_label = x64_lower_function_label(state, state.gc_create_function)
    state.gc_destroy_label = x64_lower_function_label(state, state.gc_destroy_function)
    state.gc_push_frame_label = x64_lower_function_label(state, state.gc_push_frame_function)
    state.gc_set_root_label = x64_lower_function_label(state, state.gc_set_root_function)
    state.gc_pop_frame_label = x64_lower_function_label(state, state.gc_pop_frame_function)
    state.gc_allocate_label = x64_lower_function_label(state, state.gc_allocate_function)
    state.gc_collect_label = x64_lower_function_label(state, state.gc_collect_function)
    state.gc_stats_label_entry = x64_lower_function_label(state, state.gc_stats_function)
    state.gc_mark_push_label = x64_lower_function_label(state, state.gc_mark_push_function)
    state.locale_bundle_ptr_label = x64_lower_function_label(state, state.locale_bundle_ptr_function)
    state.locale_bundle_len_label = x64_lower_function_label(state, state.locale_bundle_len_function)
    state.stats_query_label = x64_lower_function_label(state, state.stats_query_function)
    state.node_finalize_label = x64_lower_function_label(state, state.node_finalize_function)
    state.node_register_label = x64_lower_function_label(state, state.node_register_function)
}

micro x64_lower_function_label(mut state: X64LowerState, function: FunctionId) -> LabelId {
    let mut index: usize = 0
    while index < state.function_labels.length() {
        let entry: X64FunctionLabel = state.function_labels⁅index⁆
        if entry.function.value == function.value {
            return entry.label
        }
        index = index + 1
    }
    let id: LabelId = x64_lower_new_label(state)
    state.function_labels.push(X64FunctionLabel { function: function, label: id })
    return id
}

micro x64_lower_block_label(mut state: X64LowerState, function: FunctionId, block: BlockId) -> LabelId {
    let mut index: usize = 0
    while index < state.block_labels.length() {
        let entry: X64BlockLabel = state.block_labels⁅index⁆
        if entry.function.value == function.value && entry.block.value == block.value {
            return entry.label
        }
        index = index + 1
    }
    let id: LabelId = x64_lower_new_label(state)
    state.block_labels.push(X64BlockLabel { function: function, block: block, label: id })
    return id
}

micro x64_lower_new_block(mut state: X64LowerState, function: FunctionId) -> BlockId {
    let mut index: usize = 0
    while index < state.block_cursors.length() {
        let cursor: X64BlockCursor = state.block_cursors⁅index⁆
        if cursor.function.value == function.value {
            let id: BlockId = block_id(cursor.next_block)
            state.block_cursors⁅index⁆ = X64BlockCursor {
                function: function,
                next_block: cursor.next_block + 1 as u32
            }
            return id
        }
        index = index + 1
    }
    state.block_cursors.push(X64BlockCursor { function: function, next_block: 1 as u32 })
    return block_id(0 as u32)
}

micro x64_lower_next_block(mut state: X64LowerState) -> LabelId {
    let block: BlockId = x64_lower_new_block(state, state.current_function)
    return x64_lower_block_label(state, state.current_function, block)
}

micro x64_lower_declared_function_id(state: X64LowerState, declaration: i32) -> X64FunctionLookup {
    let mut index: usize = 0
    while index < state.declared_functions.length() {
        let entry: X64FunctionEntry = state.declared_functions⁅index⁆
        if entry.declaration == declaration {
            return X64FunctionLookup { found: true, function: entry.function }
        }
        index = index + 1
    }
    return X64FunctionLookup { found: false, function: function_id(0) }
}

micro x64_lower_register_declared_function(mut state: X64LowerState, declaration: i32, max_block: u32) -> unit {
    let existing: X64FunctionLookup = x64_lower_declared_function_id(state, declaration)
    if existing.found {
        return
    }
    let function: FunctionId = x64_lower_new_function(state)
    state.declared_functions.push(X64FunctionEntry { declaration: declaration, function: function })
    let mut index: usize = 0
    while index < state.block_cursors.length() {
        let cursor: X64BlockCursor = state.block_cursors⁅index⁆
        if cursor.function.value == function.value {
            state.block_cursors⁅index⁆ = X64BlockCursor {
                function: function,
                next_block: max_block + 1 as u32
            }
            return
        }
        index = index + 1
    }
}

micro x64_lower_register_module_functions(mut state: X64LowerState, functions: [MirFunction]) -> unit {
    let mut index: usize = 0
    while index < functions.length() {
        let function: MirFunction = functions⁅index⁆
        let mut max_block: u32 = 0
        let mut block_index: usize = 0
        while block_index < function.blocks.length() {
            let block: u32 = function.blocks⁅block_index⁆.id
            if block >= max_block {
                max_block = block + 1 as u32
            }
            block_index = block_index + 1
        }
        x64_lower_register_declared_function(state, function.declaration, max_block)
        index = index + 1
    }
}

# 登记对象引用偏移表到 `.rdata` 并返回标签；无引用时显式表示为空。
micro x64_lower_reference_table(mut state: X64LowerState, offsets: [u32]) -> X64OptionalLabel {
    if offsets.length() == 0 {
        return x64_lower_no_label()
    }
    let mut values: ArrayList<u64> = ArrayList::new(offsets.length())
    let mut index: usize = 0
    while index < offsets.length() {
        values.push(offsets⁅index⁆ as u64)
        index = index + 1
    }
    let table_label: LabelId = x64_lower_add_rdata_qwords(state, values.to_array())
    return x64_lower_some_label(table_label)
}

# 数组类型 `[T]` 的元素是否为托管引用。
micro x64_lower_array_element_is_reference(ty: utf8) -> bool {
    let text: utf8 = ty.trim()
    if text.starts_with("[") && text.ends_with("]") && text.length() >= 3 {
        return mir_type_is_reference(text.slice(1, text.length() - 2).trim())
    }
    return false
}

# 元组类型 `(T1, T2, ...)` 的引用元素偏移（元素槽从 16 字节头之后开始）。
micro x64_lower_tuple_reference_offsets(ty: utf8) -> [u32] {
    let text: utf8 = ty.trim()
    let mut result: ArrayList<u32> = ArrayList::new(0)
    if !(text.starts_with("(") && text.ends_with(")") && text.length() >= 3) {
        return result.to_array()
    }
    let inner: utf8 = text.slice(1, text.length() - 2)
    let mut depth: i32 = 0
    let mut start: usize = 0
    let mut element_index: usize = 0
    let mut index: usize = 0
    while index <= inner.length() {
        let at_end: bool = index == inner.length()
        let ch: utf8 = if at_end { "" } else { inner.slice(index, 1) }
        if ch == "(" || ch == "[" || ch == "<" {
            depth = depth + 1
        }
        else if ch == ")" || ch == "]" || ch == ">" {
            if depth > 0 {
                depth = depth - 1
            }
        }
        if at_end || (ch == "," && depth == 0) {
            let part: utf8 = inner.slice(start, index - start).trim()
            if mir_type_is_reference(part) {
                result.push((16 + element_index * 8) as u32)
            }
            element_index = element_index + 1
            start = index + 1
        }
        index = index + 1
    }
    return result.to_array()
}

# 在 `.rdata` 追加 qword 序列并登记新标签：用于托管堆引用偏移表等只读描述数据。
micro x64_lower_add_rdata_qwords(mut state: X64LowerState, values: [u64]) -> LabelId {
    let label: LabelId = x64_lower_new_label(state)
    let offset: u32 = state.rdata.length() as u32
    x64_set_label(state.rdata_labels, label, offset)
    let mut index: usize = 0
    while index < values.length() {
        let mut current: u64 = values⁅index⁆
        let mut byte_index: usize = 0
        while byte_index < 8 {
            state.rdata.push((current & (0xFF as u64)) as u8)
            current = current >> 8
            byte_index = byte_index + 1
        }
        index = index + 1
    }
    return label
}

# 在可写 `.data` 节追加零初始化字节区并登记标签；返回节内偏移。
micro x64_lower_add_data_bytes(mut state: X64LowerState, label: LabelId, bytes: u32) -> u32 {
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

# 在可写 `.data` 节追加 8 字节零初始化全局槽并返回其节内偏移。
micro x64_lower_add_data_slot(mut state: X64LowerState, label: LabelId) -> u32 {
    return x64_lower_add_data_bytes(state, label, 8 as u32)
}

# 登记 `[c("dll", "symbol")]` 外部函数：导入槽绑定归 `nyar.emitter` 的链接服务。
micro x64_lower_register_external(mut state: X64LowerState, function: MirFunction) -> unit {
    match mir_function_external_import(function) {
        case Fine(import_item):
            let slot: usize = state.imports.ensure_declaration(function.declaration, import_item.dll, import_item.function)
            if slot > 0 {
                ()
            }
        case Fail(found):
            ()
    }
}

# 追加 NUL 结尾字符串到 `.rdata` 并返回新分配的数据标签。
micro x64_lower_add_cstring(mut state: X64LowerState, text: utf8) -> LabelId {
    let label: LabelId = x64_lower_new_label(state)
    let offset: u32 = state.rdata.length() as u32
    x64_set_label(state.rdata_labels, label, offset)
    let raw: [u8] = text.bytes()
    let mut index: usize = 0
    while index < raw.length() {
        state.rdata.push(raw⁅index⁆)
        index = index + 1
    }
    state.rdata.push(0 as u8)
    return label
}

# 在 `.rdata` 追加指向 `.text` 标签的 8 字节指针槽，返回槽标签。
micro x64_lower_add_text_ptr(mut state: X64LowerState, text_label: LabelId) -> LabelId {
    let slot_label: LabelId = x64_lower_new_label(state)
    let offset: u32 = state.rdata.length() as u32
    x64_set_label(state.rdata_labels, slot_label, offset)
    let mut index: usize = 0
    while index < 8 {
        state.rdata.push(0 as u8)
        index = index + 1
    }
    state.text_ptr_fixups.push(X64TextPtrFixup { offset: offset, label: text_label })
    return slot_label
}

micro x64_lower_push_text(items: [utf8], value: utf8) -> [utf8] {
    let mut list: ArrayList<utf8> = ArrayList::new(items.length() + 1)
    let mut index: usize = 0
    while index < items.length() {
        list.push(items⁅index⁆)
        index = index + 1
    }
    list.push(value)
    return list.to_array()
}

micro x64_lower_local_index(locals: [utf8], name: utf8) -> i32 {
    let mut index: usize = 0
    while index < locals.length() {
        if locals⁅index⁆ == name {
            return index as i32
        }
        index = index + 1
    }
    return -1
}

micro x64_lower_collect_locals(function: MirFunction) -> [utf8] {
    let mut locals: [utf8] = []
    let mut param_index: usize = 0
    while param_index < function.params.length() {
        let name: utf8 = function.params⁅param_index⁆.name
        if x64_lower_local_index(locals, name) < 0 {
            locals = x64_lower_push_text(locals, name)
        }
        param_index = param_index + 1
    }
    let mut block_index: usize = 0
    while block_index < function.blocks.length() {
        let block: MirBlock = function.blocks⁅block_index⁆
        let mut instruction_index: usize = 0
        while instruction_index < block.instructions.length() {
            match block.instructions⁅instruction_index⁆.kind {
                case LoadLocal { name, ty }:
                    if x64_lower_local_index(locals, name) < 0 {
                        locals = x64_lower_push_text(locals, name)
                    }
                case StoreLocal { name, value, ty }:
                    if x64_lower_local_index(locals, name) < 0 {
                        locals = x64_lower_push_text(locals, name)
                    }
                else:
                    ()
            }
            instruction_index = instruction_index + 1
        }
        block_index = block_index + 1
    }
    return locals
}

# 收集与 locals 槽位对齐的局部类型；未知类型留空，由根槽收集按保守规则处理。
micro x64_lower_collect_local_types(function: MirFunction, locals: [utf8]) -> [utf8] {
    let mut types: ArrayList<utf8> = ArrayList::new(locals.length())
    let mut fill: usize = 0
    while fill < locals.length() {
        types.push("")
        fill = fill + 1
    }
    let mut array: [utf8] = types.to_array()
    let mut param_index: usize = 0
    while param_index < function.params.length() {
        let name: utf8 = function.params⁅param_index⁆.name
        let index: i32 = x64_lower_local_index(locals, name)
        if index >= 0 && array⁅index as usize⁆.length() == 0 {
            array⁅index as usize⁆ = function.params⁅param_index⁆.ty
        }
        param_index = param_index + 1
    }
    let mut block_index: usize = 0
    while block_index < function.blocks.length() {
        let block: MirBlock = function.blocks⁅block_index⁆
        let mut instruction_index: usize = 0
        while instruction_index < block.instructions.length() {
            match block.instructions⁅instruction_index⁆.kind {
                case LoadLocal { name, ty }:
                    let index: i32 = x64_lower_local_index(locals, name)
                    if index >= 0 && array⁅index as usize⁆.length() == 0 {
                        array⁅index as usize⁆ = ty
                    }
                case StoreLocal { name, value, ty }:
                    let index: i32 = x64_lower_local_index(locals, name)
                    if index >= 0 && array⁅index as usize⁆.length() == 0 {
                        array⁅index as usize⁆ = ty
                    }
                else:
                    ()
            }
            instruction_index = instruction_index + 1
        }
        block_index = block_index + 1
    }
    return array
}

# 函数根槽的栈偏移表：局部引用槽在前，SSA 引用槽在后，索引即根帧槽号。
micro x64_lower_collect_root_offsets(
    local_types: [utf8],
    value_types: [utf8],
    local_count: usize,
    base: u32
) -> [i32] {
    let mut offsets: ArrayList<i32> = ArrayList::new(0)
    let mut local_index: usize = 0
    while local_index < local_types.length() {
        if x64_lower_type_may_track(local_types⁅local_index⁆) {
            offsets.push(base as i32 + ((local_index * 8) as i32))
        }
        local_index = local_index + 1
    }
    let mut value_index: usize = 0
    while value_index < value_types.length() {
        if x64_lower_type_may_track(value_types⁅value_index⁆) {
            offsets.push(x64_lower_value_offset(value_index as u32, local_count, base))
        }
        value_index = value_index + 1
    }
    return offsets.to_array()
}

# 在根槽偏移表中查找目标栈偏移对应的根槽号；未登记返回 -1。
micro x64_lower_root_slot_index(offsets: [i32], target: i32) -> i32 {
    let mut index: usize = 0
    while index < offsets.length() {
        if offsets⁅index⁆ == target {
            return index as i32
        }
        index = index + 1
    }
    return -1
}

micro x64_lower_collect_value_types(function: MirFunction) -> [utf8] {
    let mut types: ArrayList<utf8> = ArrayList::new(function.value_count as usize)
    let mut fill_index: usize = 0
    while fill_index < function.value_count as usize {
        types.push("i64")
        fill_index = fill_index + 1
    }
    let mut block_index: usize = 0
    while block_index < function.blocks.length() {
        let block: MirBlock = function.blocks⁅block_index⁆
        let mut instruction_index: usize = 0
        while instruction_index < block.instructions.length() {
            let instruction: MirInstruction = block.instructions⁅instruction_index⁆
            if instruction.result < function.value_count {
                types⁅instruction.result as usize⁆ = instruction.ty
            }
            instruction_index = instruction_index + 1
        }
        block_index = block_index + 1
    }
    return types.to_array()
}

# 窄整数规范化决策：由类型直接给出符号/零扩展；`Wide` 表示宽类型无需规范化。
# 用封闭枚举替代 0–6 魔法数字；因 V 枚举无 ==，判定经 match 谓词。
enums IntegerNormalize {
    Sign8
    Sign16
    Sign32
    Zero8
    Zero16
    Zero32
    Wide
}

micro x64_lower_normalize_of(ty: utf8) -> IntegerNormalize {
    if ty == "i8" { return Sign8 }
    if ty == "i16" { return Sign16 }
    if ty == "i32" { return Sign32 }
    if ty == "u8" { return Zero8 }
    if ty == "u16" { return Zero16 }
    if ty == "u32" { return Zero32 }
    if ty == "char" { return Zero32 }
    return Wide
}

micro x64_lower_needs_normalize(op: IntegerNormalize) -> bool {
    match op {
        case Wide:
            return false
        case _:
            return true
    }
}

micro x64_lower_push_normalize(mut out: ArrayList<X64Instruction>, op: IntegerNormalize) -> unit {
    match op {
        case Sign8:
            out.push(SignExtend8)
        case Sign16:
            out.push(SignExtend16)
        case Sign32:
            out.push(SignExtend32)
        case Zero8:
            out.push(ZeroExtend8)
        case Zero16:
            out.push(ZeroExtend16)
        case Zero32:
            out.push(ZeroExtend32)
        case _:
            return
    }
}

micro x64_lower_encoder_push_normalize(state: X64LowerState, op: IntegerNormalize) -> unit {
    match op {
        case Sign8:
            state.encoder.push(SignExtend8)
        case Sign16:
            state.encoder.push(SignExtend16)
        case Sign32:
            state.encoder.push(SignExtend32)
        case Zero8:
            state.encoder.push(ZeroExtend8)
        case Zero16:
            state.encoder.push(ZeroExtend16)
        case Zero32:
            state.encoder.push(ZeroExtend32)
        case _:
            return
    }
}

micro x64_lower_local_offset(name: utf8, locals: [utf8], base: u32) -> i32 {
    let index: i32 = x64_lower_local_index(locals, name)
    if index < 0 {
        return -1
    }
    return native_abi_slot_offset(base, index as usize)
}

micro x64_lower_value_offset(value: u32, local_count: usize, base: u32) -> i32 {
    return native_abi_slot_offset(base, local_count + value as usize)
}

micro x64_lower_parse_i64(text: utf8) -> Result<i64, utf8> {
    if text.length() == 0 {
        return Fail("整数常量为空")
    }
    let mut index: usize = 0
    let mut negative: bool = false
    if text.slice(0, 1) == "-" {
        negative = true
        index = 1
    }
    if index >= text.length() {
        return Fail("整数常量缺少数字")
    }
    let mut base: i64 = 10
    if index + 2 <= text.length() {
        let prefix: utf8 = text.slice(index, 2)
        if prefix == "0x" || prefix == "0X" {
            base = 16
            index = index + 2
        }
        else if prefix == "0b" || prefix == "0B" {
            base = 2
            index = index + 2
        }
        else if prefix == "0o" || prefix == "0O" {
            base = 8
            index = index + 2
        }
    }
    let mut value: i64 = 0
    let mut digit_count: i64 = 0
    while index < text.length() {
        let digit_text: utf8 = text.slice(index, 1)
        if digit_text == "_" {
            index = index + 1
            continue
        }
        let mut digit: i64 = -1
        if digit_text == "0" { digit = 0 }
        if digit_text == "1" { digit = 1 }
        if digit_text == "2" { digit = 2 }
        if digit_text == "3" { digit = 3 }
        if digit_text == "4" { digit = 4 }
        if digit_text == "5" { digit = 5 }
        if digit_text == "6" { digit = 6 }
        if digit_text == "7" { digit = 7 }
        if digit_text == "8" { digit = 8 }
        if digit_text == "9" { digit = 9 }
        if digit_text == "a" || digit_text == "A" { digit = 10 }
        if digit_text == "b" || digit_text == "B" { digit = 11 }
        if digit_text == "c" || digit_text == "C" { digit = 12 }
        if digit_text == "d" || digit_text == "D" { digit = 13 }
        if digit_text == "e" || digit_text == "E" { digit = 14 }
        if digit_text == "f" || digit_text == "F" { digit = 15 }
        if digit < 0 || digit >= base {
            return Fail("整数常量含非数字字符：" ++ text)
        }
        value = value * base + digit
        digit_count = digit_count + 1
        index = index + 1
    }
    if digit_count == 0 {
        return Fail("整数常量缺少数字")
    }
    if negative {
        value = 0 - value
    }
    return Fine(value)
}

# 解码字符常量的首个 UTF-8 码点；运行时槽位以码点整数承载 `char`。
micro x64_lower_parse_char(text: utf8) -> Result<u64, utf8> {
    let raw: [u8] = text.bytes()
    if raw.length() == 0 {
        return Fail("字符常量为空")
    }
    let b0: u32 = raw⁅0⁆ as u32
    if b0 < 0x80 as u32 {
        return Fine(b0 as u64)
    }
    if (b0 & 0xE0 as u32) == 0xC0 as u32 && raw.length() >= 2 {
        let b1: u32 = raw⁅1⁆ as u32
        return Fine((((b0 & 0x1F as u32) << 6) | (b1 & 0x3F as u32)) as u64)
    }
    if (b0 & 0xF0 as u32) == 0xE0 as u32 && raw.length() >= 3 {
        let b1: u32 = raw⁅1⁆ as u32
        let b2: u32 = raw⁅2⁆ as u32
        return Fine((((b0 & 0x0F as u32) << 12) | ((b1 & 0x3F as u32) << 6) | (b2 & 0x3F as u32)) as u64)
    }
    if (b0 & 0xF8 as u32) == 0xF0 as u32 && raw.length() >= 4 {
        let b1: u32 = raw⁅1⁆ as u32
        let b2: u32 = raw⁅2⁆ as u32
        let b3: u32 = raw⁅3⁆ as u32
        return Fine((((b0 & 0x07 as u32) << 18)
            | ((b1 & 0x3F as u32) << 12)
            | ((b2 & 0x3F as u32) << 6)
            | (b3 & 0x3F as u32)) as u64)
    }
    return Fail("字符常量编码非法：" ++ text)
}

