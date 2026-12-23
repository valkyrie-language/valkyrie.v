namespace nyar.language.native;

using nyar.language.native;
using nyar.language.native.mir;
using nyar.language.valkyrie;

using std.collection.{ArrayList};
using std.types.{Result};
using std.data.text.valkyrie;
using nyar.language.valkyrie.mir;
using std.data.binary.x64.{EncodedModule, x64_label_offset};
using nyar.emitter.native.link.{emitter_build_pe_image};
using std.data.binary.x64.{X64Instruction};
using std.data.binary.x64.{LeaTextRelative};
using std.data.binary.x64.{Label, SubRsp, AddRsp, MovRegImm32, MovRegReg, MovRspOffsetImm32, MovRegRspOffset, MovRspOffsetReg32};
using std.data.binary.x64.{X64Label, x64_set_label, TestRegReg, LabelId};
using std.data.binary.x64.{LeaRipRelative, LeaDataRelative, LeaRspOffset, MovRegMemReg, MovMemRegReg, MovzxRegMem8, MovMem8Reg, CallLabel, CallImport, Ret, XorReg};
using std.data.binary.x64.{CmpRegImm32, CmpRegReg, Je, Jne, ShiftLeftCl, ShiftRightLogicalCl, AddRegReg, LeaRegMem};
using std.data.binary.x64.{Reg64, Rax, Rcx, Rdx, R8, R9, R15};
using std.data.binary.pe.{PeNativeExport, PeNativeImportRequest, PeResourceEntry};
using nyar.emitter.native.abi.{NativeAbi, native_abi_frame_size, native_abi_slot_offset};

# Windows x64 Node-API 扩展发射：保留 MIR 函数体，追加 N-API 回调包装与
# `napi_register_module_v1` 注册入口，全部 N-API 符号从宿主 `node.exe` 导入。
# 当前导出面闭合最多 4 个整数参数、返回 i64 域整数或布尔的函数；
# 整数跨边界以 JS BigInt 承载，其余签名在写出前结构化拒绝。

structure ValkyrieNodeExport {
    function: MirFunction
    wrapper_label: LabelId
    name_label: LabelId
    public_name_bytes: u32
}

structure ValkyrieNodeImportSlots {
    create_function: usize
    set_property: usize
    create_bigint: usize
    get_boolean: usize
    get_cb_info: usize
    get_bigint: usize
    get_boolean_value: usize
    get_array_length: usize
    get_element: usize
    create_array: usize
    set_element: usize
    get_string_utf8: usize
    create_string_utf8: usize
    throw_type_error: usize
    throw_error: usize
    get_instance_data: usize
    set_instance_data: usize
}

micro valkyrie_node_export_is_integer(ty: utf8) -> bool {
    if ty == "i8" || ty == "i16" || ty == "i32" || ty == "i64" {
        return true
    }
    if ty == "u8" || ty == "u16" || ty == "u32" || ty == "u64" {
        return true
    }
    if ty == "isize" || ty == "usize" {
        return true
    }
    return false
}

micro valkyrie_node_export_param_supported(param_ty: utf8) -> bool {
    if param_ty == "bool" || param_ty == "[i64]" || param_ty == "utf8" {
        return true
    }
    return valkyrie_node_export_is_integer(param_ty)
}

micro valkyrie_node_export_supported(function: MirFunction) -> bool {
    let mut param_index: usize = 0
    while param_index < function.params.length() {
        if !valkyrie_node_export_param_supported(function.params⁅param_index⁆.ty) {
            return false
        }
        param_index = param_index + 1
    }
    if function.return_type == "bool" || function.return_type == "[i64]" || function.return_type == "utf8" || function.return_type == "unit" {
        return true
    }
    return valkyrie_node_export_is_integer(function.return_type)
}

micro valkyrie_node_text_bytes(text: utf8) -> u32 {
    return text.bytes().length() as u32
}

# ASCII 首字母大写：与 compiler.types 的 camelCase 投影保持同一分段规则。
micro valkyrie_node_ascii_upper(text: utf8) -> utf8 {
    if text == "a" { return "A" }
    if text == "b" { return "B" }
    if text == "c" { return "C" }
    if text == "d" { return "D" }
    if text == "e" { return "E" }
    if text == "f" { return "F" }
    if text == "g" { return "G" }
    if text == "h" { return "H" }
    if text == "i" { return "I" }
    if text == "j" { return "J" }
    if text == "k" { return "K" }
    if text == "l" { return "L" }
    if text == "m" { return "M" }
    if text == "n" { return "N" }
    if text == "o" { return "O" }
    if text == "p" { return "P" }
    if text == "q" { return "Q" }
    if text == "r" { return "R" }
    if text == "s" { return "S" }
    if text == "t" { return "T" }
    if text == "u" { return "U" }
    if text == "v" { return "V" }
    if text == "w" { return "W" }
    if text == "x" { return "X" }
    if text == "y" { return "Y" }
    if text == "z" { return "Z" }
    return text
}

# `two_sum` → `twoSum`；连续单字母段合并为一个词首，与目标侧命名投影一致。
micro valkyrie_node_export_camel_case(name: utf8) -> utf8 {
    let parts: [utf8] = name.split("_")
    let mut out: utf8 = ""
    let mut first_seen: bool = false
    let mut previous_single: bool = false
    let mut index: usize = 0
    while index < parts.length() {
        let segment: utf8 = parts⁅index⁆
        if segment.length() == 0 {
            previous_single = false
            index = index + 1
            continue
        }
        if !first_seen {
            out = out ++ segment
            first_seen = true
            previous_single = false
            index = index + 1
            continue
        }
        let first: utf8 = segment.slice(0, 1)
        let rest: utf8 = segment.slice(1, segment.length() - 1)
        if previous_single && segment.length() == 1 {
            out = out ++ first
        }
        else {
            out = out ++ valkyrie_node_ascii_upper(first) ++ rest
        }
        previous_single = segment.length() == 1
        index = index + 1
    }
    return out
}

micro valkyrie_node_export_case(function: MirFunction) -> utf8 {
    let mut attribute_index: usize = 0
    while attribute_index < function.attributes.length() {
        let attribute = function.attributes⁅attribute_index⁆
        if attribute.name == "export" && attribute.arguments.length() > 0 {
            return attribute.arguments⁅attribute.arguments.length() - 1⁆
        }
        attribute_index = attribute_index + 1
    }
    return ""
}

# Node-API 公开名：无注解除以 camelCase 投影；`case: "snake_case"` 保留源码名。
micro valkyrie_node_export_public_name(function: MirFunction) -> utf8 {
    let case_text: utf8 = valkyrie_node_export_case(function)
    if case_text == "snake_case" {
        return function.name
    }
    return valkyrie_node_export_camel_case(function.name)
}

micro valkyrie_node_frame_slot(base: u32, index: u32) -> i32 {
    return native_abi_slot_offset(base, index as usize)
}

# 附加导入请求：包装器与注册入口共用的 N-API 符号。
micro valkyrie_node_import_slot(state: X64LowerState, function: utf8) -> usize {
    return state.imports.ensure("@node:" ++ function, "node.exe", function)
}

micro valkyrie_node_import_slots(state: X64LowerState) -> ValkyrieNodeImportSlots {
    return ValkyrieNodeImportSlots {
        create_function: valkyrie_node_import_slot(state, "napi_create_function"),
        set_property: valkyrie_node_import_slot(state, "napi_set_named_property"),
        create_bigint: valkyrie_node_import_slot(state, "napi_create_bigint_int64"),
        get_boolean: valkyrie_node_import_slot(state, "napi_get_boolean"),
        get_cb_info: valkyrie_node_import_slot(state, "napi_get_cb_info"),
        get_bigint: valkyrie_node_import_slot(state, "napi_get_value_bigint_int64"),
        get_boolean_value: valkyrie_node_import_slot(state, "napi_get_value_bool"),
        get_array_length: valkyrie_node_import_slot(state, "napi_get_array_length"),
        get_element: valkyrie_node_import_slot(state, "napi_get_element"),
        create_array: valkyrie_node_import_slot(state, "napi_create_array_with_length"),
        set_element: valkyrie_node_import_slot(state, "napi_set_element"),
        get_string_utf8: valkyrie_node_import_slot(state, "napi_get_value_string_utf8"),
        create_string_utf8: valkyrie_node_import_slot(state, "napi_create_string_utf8"),
        throw_type_error: valkyrie_node_import_slot(state, "napi_throw_type_error"),
        throw_error: valkyrie_node_import_slot(state, "napi_throw_error"),
        get_instance_data: valkyrie_node_import_slot(state, "napi_get_instance_data"),
        set_instance_data: valkyrie_node_import_slot(state, "napi_set_instance_data")
    }
}

# 宿主桥分配统一进入共享托管堆；`heap_offset` 槽保存新对象指针，
# 其后的 3 个槽（+8/+16/+24）作为 RegionV0 描述符临时区，+32 为动态大小槽。
micro valkyrie_node_heap_allocate(
    state: X64LowerState,
    slots: ValkyrieNodeImportSlots,
    size_offset: i32,
    heap_offset: i32
) -> unit {
    let mut out: ArrayList<X64Instruction> = ArrayList::new(0)
    x64_lower_gc_allocate_dynamic(
        state,
        8 as u32,
        size_offset,
        x64_lower_no_label(),
        0 as u32,
        heap_offset + 8,
        heap_offset,
        out)
    let mut index: usize = 0
    while index < out.length() {
        state.encoder.push(out⁅index⁆)
        index = index + 1
    }
}

# 立即数大小的宿主桥分配：用于 8 字节文本对象（offset 0 为引用字段）。
micro valkyrie_node_heap_allocate_immediate(
    state: X64LowerState,
    slots: ValkyrieNodeImportSlots,
    bytes: u32,
    heap_offset: i32
) -> unit {
    let object_refs_label: X64OptionalLabel = x64_lower_reference_table(state, [0 as u32])
    let mut out: ArrayList<X64Instruction> = ArrayList::new(0)
    x64_lower_gc_allocate_fixed(
        state,
        8 as u32,
        bytes,
        object_refs_label,
        1 as u32,
        heap_offset + 8,
        heap_offset,
        out)
    let mut index: usize = 0
    while index < out.length() {
        state.encoder.push(out⁅index⁆)
        index = index + 1
    }
}

# 计数 + 固定尾字节（`len + 1`）的宿主桥分配：大小写入 heap_offset + 32 槽。
micro valkyrie_node_heap_allocate_count_plus(
    state: X64LowerState,
    slots: ValkyrieNodeImportSlots,
    count_offset: i32,
    extra: u32,
    heap_offset: i32
) -> unit {
    state.encoder.push(MovRegRspOffset { dst: Rax, offset: count_offset })
    state.encoder.push(MovRegImm32 { reg: Rcx, imm: extra })
    state.encoder.push(AddRegReg { dst: Rax, src: Rcx })
    state.encoder.push(MovRspOffsetReg32 { offset: heap_offset + 32, src: Rax })
    let mut out: ArrayList<X64Instruction> = ArrayList::new(0)
    x64_lower_gc_allocate_dynamic(
        state,
        8 as u32,
        heap_offset + 32,
        x64_lower_no_label(),
        0 as u32,
        heap_offset + 8,
        heap_offset,
        out)
    let mut index: usize = 0
    while index < out.length() {
        state.encoder.push(out⁅index⁆)
        index = index + 1
    }
}

micro valkyrie_node_arg_register(index: u32) -> Reg64 {
    if index == 0 { return Rcx }
    if index == 1 { return Rdx }
    if index == 2 { return R8 }
    return R9
}

# 把一个 JS BigInt 序列实参复制成宿主可见的 guest `[i64]` 堆数组。
micro valkyrie_node_emit_array_param(
    state: X64LowerState,
    slots: ValkyrieNodeImportSlots,
    param_index: u32,
    env_offset: i32,
    argv_offset: i32,
    value_offset: i32,
    lossless_offset: i32,
    scratch_array: i32,
    scratch_count: i32,
    scratch_index: i32,
    scratch_element: i32,
    scratch_value: i32,
    scratch_heap: i32,
    error_label: LabelId
) -> unit {
    let loop_label: LabelId = x64_lower_new_label(state)
    # napi_get_array_length(env, argv[i], &count)
    state.encoder.push(XorReg { dst: Rax, src: Rax })
    state.encoder.push(MovRspOffsetReg32 { offset: scratch_count, src: Rax })
    state.encoder.push(MovRegRspOffset { dst: Rcx, offset: env_offset })
    state.encoder.push(MovRegRspOffset { dst: Rdx, offset: argv_offset })
    state.encoder.push(LeaRspOffset { dst: R8, offset: scratch_count })
    state.encoder.push(CallImport { slot: slots.get_array_length })
    state.encoder.push(CmpRegImm32 { reg: Rax, imm: 0 as u32 })
    state.encoder.push(Jne { label: error_label })
    # 分配字节数 = 16 + 8 * count
    state.encoder.push(MovRegRspOffset { dst: Rax, offset: scratch_count })
    state.encoder.push(MovRegImm32 { reg: Rcx, imm: 3 as u32 })
    state.encoder.push(ShiftLeftCl { dst: Rax })
    state.encoder.push(MovRegImm32 { reg: Rcx, imm: 16 as u32 })
    state.encoder.push(AddRegReg { dst: Rax, src: Rcx })
    state.encoder.push(MovRspOffsetReg32 { offset: scratch_value, src: Rax })
    # 托管堆分配 guest [i64] 数组（16 字节头 + 标量元素，无引用）。
    valkyrie_node_heap_allocate(state, slots, scratch_value, scratch_heap)
    state.encoder.push(MovRspOffsetReg32 { offset: scratch_array, src: Rax })
    state.encoder.push(CmpRegImm32 { reg: Rax, imm: 0 as u32 })
    state.encoder.push(Je { label: error_label })
    # 写入 `{count, bytes}` 头
    state.encoder.push(MovRegRspOffset { dst: Rax, offset: scratch_array })
    state.encoder.push(MovRegRspOffset { dst: Rcx, offset: scratch_count })
    state.encoder.push(MovMemRegReg { base: Rax, offset: 0, src: Rcx })
    state.encoder.push(MovRegRspOffset { dst: Rcx, offset: scratch_value })
    state.encoder.push(MovMemRegReg { base: Rax, offset: 8, src: Rcx })
    state.encoder.push(MovRegRspOffset { dst: Rax, offset: scratch_array })
    state.encoder.push(MovRspOffsetReg32 { offset: value_offset, src: Rax })
    # 参数对象作为 wrapper 根帧槽 param_index 发布，函数执行期间保持存活。
    let mut publish_out: ArrayList<X64Instruction> = ArrayList::new(0)
    x64_lower_gc_publish_root(state, param_index as usize, value_offset, publish_out)
    let mut publish_index: usize = 0
    while publish_index < publish_out.length() {
        state.encoder.push(publish_out⁅publish_index⁆)
        publish_index = publish_index + 1
    }
    # 逐元素读取 BigInt 并写入 guest 数组 16 + 8 * index 槽位。
    state.encoder.push(XorReg { dst: Rax, src: Rax })
    state.encoder.push(MovRspOffsetReg32 { offset: scratch_index, src: Rax })
    state.encoder.push(Label { id: loop_label })
    state.encoder.push(MovRegRspOffset { dst: Rcx, offset: env_offset })
    state.encoder.push(MovRegRspOffset { dst: Rdx, offset: argv_offset })
    state.encoder.push(MovRegRspOffset { dst: R8, offset: scratch_index })
    state.encoder.push(LeaRspOffset { dst: R9, offset: scratch_element })
    state.encoder.push(CallImport { slot: slots.get_element })
    state.encoder.push(CmpRegImm32 { reg: Rax, imm: 0 as u32 })
    state.encoder.push(Jne { label: error_label })
    state.encoder.push(XorReg { dst: Rax, src: Rax })
    state.encoder.push(MovRspOffsetReg32 { offset: lossless_offset, src: Rax })
    state.encoder.push(MovRegRspOffset { dst: Rcx, offset: env_offset })
    state.encoder.push(MovRegRspOffset { dst: Rdx, offset: scratch_element })
    state.encoder.push(LeaRspOffset { dst: R8, offset: scratch_value })
    state.encoder.push(LeaRspOffset { dst: R9, offset: lossless_offset })
    state.encoder.push(CallImport { slot: slots.get_bigint })
    state.encoder.push(CmpRegImm32 { reg: Rax, imm: 0 as u32 })
    state.encoder.push(Jne { label: error_label })
    state.encoder.push(MovRegRspOffset { dst: Rdx, offset: scratch_index })
    state.encoder.push(MovRegImm32 { reg: Rcx, imm: 3 as u32 })
    state.encoder.push(ShiftLeftCl { dst: Rdx })
    state.encoder.push(MovRegRspOffset { dst: Rax, offset: scratch_array })
    state.encoder.push(AddRegReg { dst: Rax, src: Rdx })
    state.encoder.push(MovRegRspOffset { dst: Rcx, offset: scratch_value })
    state.encoder.push(MovMemRegReg { base: Rax, offset: 16, src: Rcx })
    state.encoder.push(MovRegRspOffset { dst: Rcx, offset: scratch_index })
    state.encoder.push(MovRegImm32 { reg: Rdx, imm: 1 as u32 })
    state.encoder.push(AddRegReg { dst: Rcx, src: Rdx })
    state.encoder.push(MovRspOffsetReg32 { offset: scratch_index, src: Rcx })
    state.encoder.push(MovRegRspOffset { dst: Rcx, offset: scratch_index })
    state.encoder.push(MovRegRspOffset { dst: Rdx, offset: scratch_count })
    state.encoder.push(CmpRegReg { dst: Rcx, src: Rdx })
    state.encoder.push(Jne { label: loop_label })
}

# 把 guest `[i64]` 堆数组复制为 JS BigInt 数组作为回调返回值。
micro valkyrie_node_emit_array_return(
    state: X64LowerState,
    slots: ValkyrieNodeImportSlots,
    env_offset: i32,
    result_offset: i32,
    out_offset: i32,
    scratch_count: i32,
    scratch_index: i32,
    scratch_element: i32,
    scratch_value: i32
) -> unit {
    let loop_label: LabelId = x64_lower_new_label(state)
    let done_label: LabelId = x64_lower_new_label(state)
    state.encoder.push(MovRegRspOffset { dst: Rax, offset: result_offset })
    state.encoder.push(MovRegMemReg { dst: Rax, base: Rax, offset: 0 })
    state.encoder.push(MovRspOffsetReg32 { offset: scratch_count, src: Rax })
    state.encoder.push(MovRegRspOffset { dst: Rcx, offset: env_offset })
    state.encoder.push(MovRegRspOffset { dst: Rdx, offset: scratch_count })
    state.encoder.push(LeaRspOffset { dst: R8, offset: out_offset })
    state.encoder.push(CallImport { slot: slots.create_array })
    state.encoder.push(XorReg { dst: Rax, src: Rax })
    state.encoder.push(MovRspOffsetReg32 { offset: scratch_index, src: Rax })
    state.encoder.push(MovRegRspOffset { dst: Rcx, offset: scratch_index })
    state.encoder.push(MovRegRspOffset { dst: Rdx, offset: scratch_count })
    state.encoder.push(CmpRegReg { dst: Rcx, src: Rdx })
    state.encoder.push(Je { label: done_label })
    state.encoder.push(Label { id: loop_label })
    state.encoder.push(MovRegRspOffset { dst: Rdx, offset: scratch_index })
    state.encoder.push(MovRegImm32 { reg: Rcx, imm: 3 as u32 })
    state.encoder.push(ShiftLeftCl { dst: Rdx })
    state.encoder.push(MovRegRspOffset { dst: Rax, offset: result_offset })
    state.encoder.push(AddRegReg { dst: Rax, src: Rdx })
    state.encoder.push(MovRegMemReg { dst: Rax, base: Rax, offset: 16 })
    state.encoder.push(MovRspOffsetReg32 { offset: scratch_value, src: Rax })
    state.encoder.push(MovRegRspOffset { dst: Rcx, offset: env_offset })
    state.encoder.push(MovRegRspOffset { dst: Rdx, offset: scratch_value })
    state.encoder.push(LeaRspOffset { dst: R8, offset: scratch_element })
    state.encoder.push(CallImport { slot: slots.create_bigint })
    state.encoder.push(MovRegRspOffset { dst: Rcx, offset: env_offset })
    state.encoder.push(MovRegRspOffset { dst: Rdx, offset: out_offset })
    state.encoder.push(MovRegRspOffset { dst: R8, offset: scratch_index })
    state.encoder.push(MovRegRspOffset { dst: R9, offset: scratch_element })
    state.encoder.push(CallImport { slot: slots.set_element })
    state.encoder.push(MovRegRspOffset { dst: Rcx, offset: scratch_index })
    state.encoder.push(MovRegImm32 { reg: Rdx, imm: 1 as u32 })
    state.encoder.push(AddRegReg { dst: Rcx, src: Rdx })
    state.encoder.push(MovRspOffsetReg32 { offset: scratch_index, src: Rcx })
    state.encoder.push(MovRegRspOffset { dst: Rcx, offset: scratch_index })
    state.encoder.push(MovRegRspOffset { dst: Rdx, offset: scratch_count })
    state.encoder.push(CmpRegReg { dst: Rcx, src: Rdx })
    state.encoder.push(Jne { label: loop_label })
    state.encoder.push(Label { id: done_label })
    state.encoder.push(MovRegRspOffset { dst: Rax, offset: out_offset })
}

# 把 JS 字符串实参复制为 guest utf8（`Utf8Text` 对象 + `[u8]` 槽数组）。
micro valkyrie_node_emit_string_param(
    state: X64LowerState,
    slots: ValkyrieNodeImportSlots,
    param_index: u32,
    scratch_root: usize,
    env_offset: i32,
    argv_offset: i32,
    value_offset: i32,
    scratch_array: i32,
    scratch_count: i32,
    scratch_index: i32,
    scratch_element: i32,
    scratch_value: i32,
    scratch_heap: i32,
    error_label: LabelId
) -> unit {
    let loop_label: LabelId = x64_lower_new_label(state)
    let done_label: LabelId = x64_lower_new_label(state)
    # 先读取字符串字节数：buf = NULL, bufsize = 0。
    state.encoder.push(XorReg { dst: Rax, src: Rax })
    state.encoder.push(MovRspOffsetReg32 { offset: scratch_count, src: Rax })
    state.encoder.push(MovRegRspOffset { dst: Rcx, offset: env_offset })
    state.encoder.push(MovRegRspOffset { dst: Rdx, offset: argv_offset })
    state.encoder.push(XorReg { dst: R8, src: R8 })
    state.encoder.push(XorReg { dst: R9, src: R9 })
    state.encoder.push(LeaRspOffset { dst: Rax, offset: scratch_count })
    state.encoder.push(MovRspOffsetReg32 { offset: 32, src: Rax })
    state.encoder.push(CallImport { slot: slots.get_string_utf8 })
    state.encoder.push(CmpRegImm32 { reg: Rax, imm: 0 as u32 })
    state.encoder.push(Jne { label: error_label })
    # 分配临时连续字节缓冲（len + 1）。
    valkyrie_node_heap_allocate_count_plus(state, slots, scratch_count, 1 as u32, scratch_heap)
    state.encoder.push(MovRspOffsetReg32 { offset: scratch_element, src: Rax })
    state.encoder.push(CmpRegImm32 { reg: Rax, imm: 0 as u32 })
    state.encoder.push(Je { label: error_label })
    # 临时字节缓冲先发布到 wrapper 临时根槽，后续槽数组分配回收时仍存活。
    let mut buffer_publish: ArrayList<X64Instruction> = ArrayList::new(0)
    x64_lower_gc_publish_root(state, scratch_root, scratch_element, buffer_publish)
    let mut buffer_publish_index: usize = 0
    while buffer_publish_index < buffer_publish.length() {
        state.encoder.push(buffer_publish⁅buffer_publish_index⁆)
        buffer_publish_index = buffer_publish_index + 1
    }
    # 复制 JS 字符串到连续缓冲：written 放入 scratch_index。
    state.encoder.push(XorReg { dst: Rax, src: Rax })
    state.encoder.push(MovRspOffsetReg32 { offset: scratch_index, src: Rax })
    state.encoder.push(MovRegRspOffset { dst: Rcx, offset: env_offset })
    state.encoder.push(MovRegRspOffset { dst: Rdx, offset: argv_offset })
    state.encoder.push(MovRegRspOffset { dst: R8, offset: scratch_element })
    state.encoder.push(MovRegRspOffset { dst: R9, offset: scratch_count })
    state.encoder.push(MovRegImm32 { reg: Rax, imm: 1 as u32 })
    state.encoder.push(AddRegReg { dst: R9, src: Rax })
    state.encoder.push(LeaRspOffset { dst: Rax, offset: scratch_index })
    state.encoder.push(MovRspOffsetReg32 { offset: 32, src: Rax })
    state.encoder.push(CallImport { slot: slots.get_string_utf8 })
    state.encoder.push(CmpRegImm32 { reg: Rax, imm: 0 as u32 })
    state.encoder.push(Jne { label: error_label })
    # 分配槽数组：16 + 8 * len。
    state.encoder.push(MovRegRspOffset { dst: Rax, offset: scratch_count })
    state.encoder.push(MovRegImm32 { reg: Rcx, imm: 3 as u32 })
    state.encoder.push(ShiftLeftCl { dst: Rax })
    state.encoder.push(MovRegImm32 { reg: Rcx, imm: 16 as u32 })
    state.encoder.push(AddRegReg { dst: Rax, src: Rcx })
    state.encoder.push(MovRspOffsetReg32 { offset: scratch_value, src: Rax })
    valkyrie_node_heap_allocate(state, slots, scratch_value, scratch_heap)
    state.encoder.push(MovRspOffsetReg32 { offset: scratch_array, src: Rax })
    state.encoder.push(CmpRegImm32 { reg: Rax, imm: 0 as u32 })
    state.encoder.push(Je { label: error_label })
    state.encoder.push(MovRegRspOffset { dst: Rcx, offset: scratch_count })
    state.encoder.push(MovMemRegReg { base: Rax, offset: 0, src: Rcx })
    state.encoder.push(MovRegRspOffset { dst: Rcx, offset: scratch_value })
    state.encoder.push(MovMemRegReg { base: Rax, offset: 8, src: Rcx })
    # 把连续字节逐个写入槽数组（每槽 8 字节，低字节存值）。
    state.encoder.push(XorReg { dst: Rax, src: Rax })
    state.encoder.push(MovRspOffsetReg32 { offset: scratch_index, src: Rax })
    state.encoder.push(Label { id: loop_label })
    state.encoder.push(MovRegRspOffset { dst: Rcx, offset: scratch_index })
    state.encoder.push(MovRegRspOffset { dst: Rdx, offset: scratch_count })
    state.encoder.push(CmpRegReg { dst: Rcx, src: Rdx })
    state.encoder.push(Je { label: done_label })
    state.encoder.push(MovRegRspOffset { dst: Rdx, offset: scratch_element })
    state.encoder.push(AddRegReg { dst: Rdx, src: Rcx })
    state.encoder.push(MovzxRegMem8 { dst: Rax, base: Rdx, offset: 0 })
    state.encoder.push(MovRegRspOffset { dst: Rdx, offset: scratch_index })
    state.encoder.push(MovRegImm32 { reg: Rcx, imm: 3 as u32 })
    state.encoder.push(ShiftLeftCl { dst: Rdx })
    state.encoder.push(MovRegRspOffset { dst: R8, offset: scratch_array })
    state.encoder.push(AddRegReg { dst: R8, src: Rdx })
    state.encoder.push(MovMemRegReg { base: R8, offset: 16, src: Rax })
    state.encoder.push(MovRegRspOffset { dst: Rcx, offset: scratch_index })
    state.encoder.push(MovRegImm32 { reg: Rdx, imm: 1 as u32 })
    state.encoder.push(AddRegReg { dst: Rcx, src: Rdx })
    state.encoder.push(MovRspOffsetReg32 { offset: scratch_index, src: Rcx })
    state.encoder.push(Jmp { label: loop_label })
    state.encoder.push(Label { id: done_label })
    # 连续字节已复制进槽数组；临时根槽切换到槽数组，再分配 Utf8Text 对象。
    let mut array_publish: ArrayList<X64Instruction> = ArrayList::new(0)
    x64_lower_gc_publish_root(state, scratch_root, scratch_array, array_publish)
    let mut array_publish_index: usize = 0
    while array_publish_index < array_publish.length() {
        state.encoder.push(array_publish⁅array_publish_index⁆)
        array_publish_index = array_publish_index + 1
    }
    # 分配 8 字节 Utf8Text 对象并挂接数组指针。
    valkyrie_node_heap_allocate_immediate(state, slots, 8 as u32, scratch_heap)
    state.encoder.push(CmpRegImm32 { reg: Rax, imm: 0 as u32 })
    state.encoder.push(Je { label: error_label })
    state.encoder.push(MovRegRspOffset { dst: Rcx, offset: scratch_array })
    state.encoder.push(MovMemRegReg { base: Rax, offset: 0, src: Rcx })
    state.encoder.push(MovRspOffsetReg32 { offset: value_offset, src: Rax })
    # 参数对象作为 wrapper 根帧槽 param_index 发布，函数执行期间保持存活。
    let mut publish_out: ArrayList<X64Instruction> = ArrayList::new(0)
    x64_lower_gc_publish_root(state, param_index as usize, value_offset, publish_out)
    let mut publish_index: usize = 0
    while publish_index < publish_out.length() {
        state.encoder.push(publish_out⁅publish_index⁆)
        publish_index = publish_index + 1
    }
}

# 把 guest utf8（`Utf8Text` 对象 + `[u8]` 槽数组）复制为 JS 字符串回调结果。
micro valkyrie_node_emit_string_return(
    state: X64LowerState,
    slots: ValkyrieNodeImportSlots,
    env_offset: i32,
    result_offset: i32,
    out_offset: i32,
    scratch_count: i32,
    scratch_index: i32,
    scratch_element: i32,
    scratch_value: i32,
    scratch_heap: i32,
    error_label: LabelId
) -> unit {
    let loop_label: LabelId = x64_lower_new_label(state)
    let done_label: LabelId = x64_lower_new_label(state)
    # 对象指针 -> _repr 数组指针与元素个数。
    state.encoder.push(MovRegRspOffset { dst: Rax, offset: result_offset })
    state.encoder.push(MovRegMemReg { dst: Rax, base: Rax, offset: 0 })
    state.encoder.push(MovRspOffsetReg32 { offset: scratch_element, src: Rax })
    state.encoder.push(MovRegMemReg { dst: Rcx, base: Rax, offset: 0 })
    state.encoder.push(MovRspOffsetReg32 { offset: scratch_count, src: Rcx })
    # 分配连续字节缓冲（len + 1）。
    valkyrie_node_heap_allocate_count_plus(state, slots, scratch_count, 1 as u32, scratch_heap)
    state.encoder.push(MovRspOffsetReg32 { offset: scratch_value, src: Rax })
    state.encoder.push(CmpRegImm32 { reg: Rax, imm: 0 as u32 })
    state.encoder.push(Je { label: error_label })
    # 槽数组 -> 连续字节。
    state.encoder.push(XorReg { dst: Rax, src: Rax })
    state.encoder.push(MovRspOffsetReg32 { offset: scratch_index, src: Rax })
    state.encoder.push(Label { id: loop_label })
    state.encoder.push(MovRegRspOffset { dst: Rcx, offset: scratch_index })
    state.encoder.push(MovRegRspOffset { dst: Rdx, offset: scratch_count })
    state.encoder.push(CmpRegReg { dst: Rcx, src: Rdx })
    state.encoder.push(Je { label: done_label })
    state.encoder.push(MovRegRspOffset { dst: Rdx, offset: scratch_index })
    state.encoder.push(MovRegImm32 { reg: Rcx, imm: 3 as u32 })
    state.encoder.push(ShiftLeftCl { dst: Rdx })
    state.encoder.push(MovRegRspOffset { dst: Rax, offset: scratch_element })
    state.encoder.push(AddRegReg { dst: Rax, src: Rdx })
    state.encoder.push(MovRegMemReg { dst: Rax, base: Rax, offset: 16 })
    state.encoder.push(MovRegRspOffset { dst: Rcx, offset: scratch_value })
    state.encoder.push(MovRegRspOffset { dst: Rdx, offset: scratch_index })
    state.encoder.push(AddRegReg { dst: Rcx, src: Rdx })
    state.encoder.push(MovMem8Reg { base: Rcx, offset: 0, src: Rax })
    state.encoder.push(MovRegRspOffset { dst: Rcx, offset: scratch_index })
    state.encoder.push(MovRegImm32 { reg: Rdx, imm: 1 as u32 })
    state.encoder.push(AddRegReg { dst: Rcx, src: Rdx })
    state.encoder.push(MovRspOffsetReg32 { offset: scratch_index, src: Rcx })
    state.encoder.push(Jmp { label: loop_label })
    state.encoder.push(Label { id: done_label })
    state.encoder.push(MovRegRspOffset { dst: Rcx, offset: env_offset })
    state.encoder.push(MovRegRspOffset { dst: Rdx, offset: scratch_value })
    state.encoder.push(MovRegRspOffset { dst: R8, offset: scratch_count })
    state.encoder.push(LeaRspOffset { dst: R9, offset: out_offset })
    state.encoder.push(CallImport { slot: slots.create_string_utf8 })
    state.encoder.push(CmpRegImm32 { reg: Rax, imm: 0 as u32 })
    state.encoder.push(Jne { label: error_label })
    # JS 字符串已复制完成；临时连续字节缓冲由托管堆在安全点统一回收。
    state.encoder.push(MovRegRspOffset { dst: Rax, offset: out_offset })
}

micro valkyrie_node_emit_export_wrapper(
    state: X64LowerState,
    export_item: ValkyrieNodeExport,
    slots: ValkyrieNodeImportSlots,
    error_message_label: LabelId
) -> Result<bool, utf8> {
    let function: MirFunction = export_item.function
    let param_count: u32 = function.params.length() as u32
    # Win64：影子空间 32 字节；`napi_get_cb_info` 还需两个栈参数（16 字节），
    # 超过 4 个形参时再为内部调用预留栈参数区，帧槽紧随其后互不重叠。
    let extra_call_slots: u32 = if param_count > 4 as u32 { param_count - 4 as u32 } else { 0 as u32 }
    let call_arg_bytes: u32 = 32 as u32 + extra_call_slots * 8 as u32
    let base: u32 = if call_arg_bytes > 48 as u32 { call_arg_bytes } else { 48 as u32 }
    # 固定槽 12 个 + 每个参数 2 个 + 4 个托管堆分配描述符/大小临时槽。
    let total_slots: usize = 16 + (param_count as usize) * 2
    let frame_size: u32 = native_abi_frame_size(base, total_slots)
    let env_offset: i32 = valkyrie_node_frame_slot(base, 0 as u32)
    let info_offset: i32 = valkyrie_node_frame_slot(base, 1 as u32)
    let argc_offset: i32 = valkyrie_node_frame_slot(base, 2 as u32)
    let lossless_offset: i32 = valkyrie_node_frame_slot(base, 3 as u32)
    let out_offset: i32 = valkyrie_node_frame_slot(base, 4 as u32)
    let result_offset: i32 = valkyrie_node_frame_slot(base, 5 as u32)
    let argv_first: u32 = 6 as u32
    let values_first: u32 = argv_first + param_count
    let scratch_first: u32 = values_first + param_count
    let scratch_array: i32 = valkyrie_node_frame_slot(base, scratch_first)
    let scratch_count: i32 = valkyrie_node_frame_slot(base, scratch_first + 1 as u32)
    let scratch_index: i32 = valkyrie_node_frame_slot(base, scratch_first + 2 as u32)
    let scratch_element: i32 = valkyrie_node_frame_slot(base, scratch_first + 3 as u32)
    let scratch_value: i32 = valkyrie_node_frame_slot(base, scratch_first + 4 as u32)
    let scratch_heap: i32 = valkyrie_node_frame_slot(base, scratch_first + 5 as u32)
    let saved_r15_slot: u32 = 12 as u32 + param_count * 2 as u32
    let gc_context_slot: u32 = saved_r15_slot + 1 as u32
    let saved_r15_offset: i32 = valkyrie_node_frame_slot(base, saved_r15_slot)
    let gc_context_offset: i32 = valkyrie_node_frame_slot(base, gc_context_slot)
    let error_label: LabelId = x64_lower_new_label(state)
    let pre_error_label: LabelId = x64_lower_new_label(state)
    let context_ready_label: LabelId = x64_lower_new_label(state)
    state.encoder.push(Label { id: export_item.wrapper_label })
    state.encoder.push(SubRsp { imm: frame_size })
    state.encoder.push(MovRspOffsetReg32 { offset: env_offset, src: Rcx })
    state.encoder.push(MovRspOffsetReg32 { offset: info_offset, src: Rdx })
    state.encoder.push(MovRspOffsetImm32 { offset: argc_offset, value: param_count })
    state.encoder.push(MovRspOffsetImm32 { offset: lossless_offset, value: 0 as u32 })
    # 保存调用者上下文寄存器，并从本 Node 环境取显式 GC 上下文；失败时不进入根帧。
    state.encoder.push(MovRspOffsetReg32 { offset: saved_r15_offset, src: R15 })
    state.encoder.push(MovRegRspOffset { dst: Rcx, offset: env_offset })
    state.encoder.push(LeaRspOffset { dst: Rdx, offset: gc_context_offset })
    state.encoder.push(CallImport { slot: slots.get_instance_data })
    state.encoder.push(CmpRegImm32 { reg: Rax, imm: 0 as u32 })
    state.encoder.push(Jne { label: pre_error_label })
    state.encoder.push(MovRegRspOffset { dst: R15, offset: gc_context_offset })
    state.encoder.push(TestRegReg { dst: R15, src: R15 })
    state.encoder.push(Jne { label: context_ready_label })
    state.encoder.push(Jmp { label: pre_error_label })
    state.encoder.push(Label { id: context_ready_label })
    # 进入 wrapper 根帧：参数槽 0..param_count-1、返回值槽 param_count 与临时槽 param_count+1。
    let scratch_root: usize = param_count as usize + 1
    let mut enter_out: ArrayList<X64Instruction> = ArrayList::new(0)
    x64_lower_gc_enter_frame(state, param_count as usize + 2, enter_out)
    let mut enter_index: usize = 0
    while enter_index < enter_out.length() {
        state.encoder.push(enter_out⁅enter_index⁆)
        enter_index = enter_index + 1
    }
    # napi_get_cb_info(env, info, &argc, argv, NULL, NULL)
    state.encoder.push(MovRegRspOffset { dst: Rcx, offset: env_offset })
    state.encoder.push(MovRegRspOffset { dst: Rdx, offset: info_offset })
    state.encoder.push(LeaRspOffset { dst: R8, offset: argc_offset })
    state.encoder.push(LeaRspOffset {
        dst: R9,
        offset: valkyrie_node_frame_slot(base, argv_first)
    })
    state.encoder.push(MovRspOffsetImm32 { offset: 32, value: 0 as u32 })
    state.encoder.push(MovRspOffsetImm32 { offset: 40, value: 0 as u32 })
    state.encoder.push(CallImport { slot: slots.get_cb_info })
    state.encoder.push(MovRegRspOffset { dst: Rax, offset: argc_offset })
    state.encoder.push(CmpRegImm32 { reg: Rax, imm: param_count })
    state.encoder.push(Jne { label: error_label })
    let mut param_index: u32 = 0
    while param_index < param_count {
        let argv_offset: i32 = valkyrie_node_frame_slot(base, argv_first + param_index)
        let value_offset: i32 = valkyrie_node_frame_slot(base, values_first + param_index)
        let param_ty: utf8 = function.params⁅param_index as usize⁆.ty
        if param_ty == "[i64]" {
            valkyrie_node_emit_array_param(
                state,
                slots,
                param_index,
                env_offset,
                argv_offset,
                value_offset,
                lossless_offset,
                scratch_array,
                scratch_count,
                scratch_index,
                scratch_element,
                scratch_value,
                scratch_heap,
                error_label)
        }
        else if param_ty == "utf8" {
            valkyrie_node_emit_string_param(
                state,
                slots,
                param_index,
                scratch_root,
                env_offset,
                argv_offset,
                value_offset,
                scratch_array,
                scratch_count,
                scratch_index,
                scratch_element,
                scratch_value,
                scratch_heap,
                error_label)
        }
        else {
            state.encoder.push(XorReg { dst: Rax, src: Rax })
            state.encoder.push(MovRspOffsetReg32 { offset: value_offset, src: Rax })
            state.encoder.push(MovRspOffsetImm32 { offset: lossless_offset, value: 0 as u32 })
            state.encoder.push(MovRegRspOffset { dst: Rcx, offset: env_offset })
            state.encoder.push(MovRegRspOffset { dst: Rdx, offset: argv_offset })
            if param_ty == "bool" {
                state.encoder.push(LeaRspOffset { dst: R8, offset: value_offset })
                state.encoder.push(CallImport { slot: slots.get_boolean_value })
            }
            else {
                state.encoder.push(LeaRspOffset { dst: R8, offset: value_offset })
                state.encoder.push(LeaRspOffset { dst: R9, offset: lossless_offset })
                state.encoder.push(CallImport { slot: slots.get_bigint })
            }
            state.encoder.push(CmpRegImm32 { reg: Rax, imm: 0 as u32 })
            state.encoder.push(Jne { label: error_label })
        }
        # 已转换的参数值立即发布到 wrapper 根槽：后续参数转换分配或调用重入时保持存活。
        let mut param_publish_out: ArrayList<X64Instruction> = ArrayList::new(0)
        x64_lower_gc_publish_root(state, param_index as usize, value_offset, param_publish_out)
        let mut param_publish_index: usize = 0
        while param_publish_index < param_publish_out.length() {
            state.encoder.push(param_publish_out⁅param_publish_index⁆)
            param_publish_index = param_publish_index + 1
        }
        param_index = param_index + 1
    }
    param_index = 0
    while param_index < param_count {
        if param_index >= 4 as u32 {
            let value_offset: i32 = valkyrie_node_frame_slot(base, values_first + param_index)
            state.encoder.push(MovRegRspOffset { dst: Rax, offset: value_offset })
            state.encoder.push(MovRspOffsetReg32 {
                offset: 32 + ((param_index - 4 as u32) * 8) as i32,
                src: Rax
            })
        }
        param_index = param_index + 1
    }
    param_index = 0
    while param_index < param_count && param_index < 4 as u32 {
        let value_offset: i32 = valkyrie_node_frame_slot(base, values_first + param_index)
        state.encoder.push(MovRegRspOffset {
            dst: valkyrie_node_arg_register(param_index),
            offset: value_offset
        })
        param_index = param_index + 1
    }
    let call_target: X64FunctionLookup = x64_lower_declared_function_id(state, function.declaration)
    if !call_target.found {
        return Fail("Node-API 导出目标缺少函数身份：" ++ function.symbol)
    }
    state.encoder.push(CallLabel { label: x64_lower_function_label(state, call_target.function) })
    state.encoder.push(MovRspOffsetReg32 { offset: result_offset, src: Rax })
    # 引用类型返回值发布到 wrapper 根槽 param_count，转换期间保持存活。
    if function.return_type == "[i64]" || function.return_type == "utf8" {
        let mut publish_out: ArrayList<X64Instruction> = ArrayList::new(0)
        x64_lower_gc_publish_root(state, param_count as usize, result_offset, publish_out)
        let mut publish_index: usize = 0
        while publish_index < publish_out.length() {
            state.encoder.push(publish_out⁅publish_index⁆)
            publish_index = publish_index + 1
        }
    }
    if function.return_type == "[i64]" {
        valkyrie_node_emit_array_return(
            state,
            slots,
            env_offset,
            result_offset,
            out_offset,
            scratch_count,
            scratch_index,
            scratch_element,
            scratch_value)
    }
    else if function.return_type == "utf8" {
        valkyrie_node_emit_string_return(
            state,
            slots,
            env_offset,
            result_offset,
            out_offset,
            scratch_count,
            scratch_index,
            scratch_element,
            scratch_value,
            scratch_heap,
            error_label)
    }
    else if function.return_type == "unit" {
        state.encoder.push(MovRegImm32 { reg: Rax, imm: 0 as u32 })
    }
    else {
        state.encoder.push(MovRegRspOffset { dst: Rcx, offset: env_offset })
        state.encoder.push(MovRegRspOffset { dst: Rdx, offset: result_offset })
        state.encoder.push(LeaRspOffset { dst: R8, offset: out_offset })
        if function.return_type == "bool" {
            state.encoder.push(CallImport { slot: slots.get_boolean })
        }
        else {
            state.encoder.push(CallImport { slot: slots.create_bigint })
        }
        state.encoder.push(MovRegRspOffset { dst: Rax, offset: out_offset })
    }
    # 保存 JS 返回值后退出根帧并回收本次调用产生的全部托管对象。
    state.encoder.push(MovRspOffsetReg32 { offset: out_offset, src: Rax })
    let mut leave_out: ArrayList<X64Instruction> = ArrayList::new(0)
    x64_lower_gc_leave_frame(state, leave_out)
    let mut leave_index: usize = 0
    while leave_index < leave_out.length() {
        state.encoder.push(leave_out⁅leave_index⁆)
        leave_index = leave_index + 1
    }
    let mut collect_out: ArrayList<X64Instruction> = ArrayList::new(0)
    x64_lower_gc_collect(state, scratch_value, collect_out)
    let mut collect_index: usize = 0
    while collect_index < collect_out.length() {
        state.encoder.push(collect_out⁅collect_index⁆)
        collect_index = collect_index + 1
    }
    let mut stats_out: ArrayList<X64Instruction> = ArrayList::new(0)
    x64_lower_gc_mirror_stats(state, stats_out)
    let mut stats_index: usize = 0
    while stats_index < stats_out.length() {
        state.encoder.push(stats_out⁅stats_index⁆)
        stats_index = stats_index + 1
    }
    state.encoder.push(MovRegRspOffset { dst: R15, offset: saved_r15_offset })
    state.encoder.push(MovRegRspOffset { dst: Rax, offset: out_offset })
    state.encoder.push(AddRsp { imm: frame_size })
    state.encoder.push(Ret)
    # 参数个数或载体类型不符：退出根帧后抛 TypeError 并返回空回调结果。
    state.encoder.push(Label { id: error_label })
    let mut error_leave: ArrayList<X64Instruction> = ArrayList::new(0)
    x64_lower_gc_leave_frame(state, error_leave)
    let mut error_leave_index: usize = 0
    while error_leave_index < error_leave.length() {
        state.encoder.push(error_leave⁅error_leave_index⁆)
        error_leave_index = error_leave_index + 1
    }
    state.encoder.push(MovRegRspOffset { dst: Rcx, offset: env_offset })
    state.encoder.push(MovRegImm32 { reg: Rdx, imm: 0 as u32 })
    state.encoder.push(LeaRipRelative { dst: R8, label: error_message_label })
    state.encoder.push(CallImport { slot: slots.throw_type_error })
    state.encoder.push(MovRegRspOffset { dst: R15, offset: saved_r15_offset })
    state.encoder.push(MovRegImm32 { reg: Rax, imm: 0 as u32 })
    state.encoder.push(AddRsp { imm: frame_size })
    state.encoder.push(Ret)
    # 上下文不可用：尚未进入根帧，恢复上下文寄存器后抛错并返回空回调结果。
    state.encoder.push(Label { id: pre_error_label })
    state.encoder.push(MovRegRspOffset { dst: Rcx, offset: env_offset })
    state.encoder.push(MovRegImm32 { reg: Rdx, imm: 0 as u32 })
    state.encoder.push(LeaRipRelative { dst: R8, label: error_message_label })
    state.encoder.push(CallImport { slot: slots.throw_type_error })
    state.encoder.push(MovRegRspOffset { dst: R15, offset: saved_r15_offset })
    state.encoder.push(MovRegImm32 { reg: Rax, imm: 0 as u32 })
    state.encoder.push(AddRsp { imm: frame_size })
    state.encoder.push(Ret)
    return Fine(true)
}

# 环境销毁终结器：`napi_finalize(env, data, hint)` 中 data 即本环境堆句柄。
micro valkyrie_node_emit_finalizer(state: X64LowerState) -> unit {
    let done_label: LabelId = x64_lower_new_label(state)
    state.encoder.push(Label { id: state.node_finalize_label })
    state.encoder.push(SubRsp { imm: 40 as u32 })
    state.encoder.push(MovRegReg { dst: Rcx, src: Rdx })
    state.encoder.push(TestRegReg { dst: Rcx, src: Rcx })
    state.encoder.push(Je { label: done_label })
    state.encoder.push(CallLabel { label: state.gc_destroy_label })
    state.encoder.push(Label { id: done_label })
    state.encoder.push(AddRsp { imm: 40 as u32 })
    state.encoder.push(Ret)
}

micro valkyrie_node_emit_registration(
    state: X64LowerState,
    exports: [ValkyrieNodeExport],
    slots: ValkyrieNodeImportSlots,
    runtime_error_label: LabelId
) -> unit {
    # Win64：影子空间 32 字节 + 两个栈参数 16 字节，帧槽从 48 起，互不重叠。
    let base: u32 = 48 as u32
    let frame_size: u32 = native_abi_frame_size(base, 4)
    let env_offset: i32 = valkyrie_node_frame_slot(base, 0 as u32)
    let exports_offset: i32 = valkyrie_node_frame_slot(base, 1 as u32)
    let function_offset: i32 = valkyrie_node_frame_slot(base, 2 as u32)
    let heap_offset: i32 = valkyrie_node_frame_slot(base, 3 as u32)
    let heap_ready_label: LabelId = x64_lower_new_label(state)
    let register_error_label: LabelId = x64_lower_new_label(state)
    let destroyed_label: LabelId = x64_lower_new_label(state)
    state.encoder.push(Label { id: state.node_register_label })
    state.encoder.push(SubRsp { imm: frame_size })
    state.encoder.push(MovRegRspOffset { dst: env_offset, src: Rcx })
    state.encoder.push(MovRegRspOffset { dst: exports_offset, src: Rdx })
    # 为本 Node 环境创建独立托管堆，并通过 instance data 绑定终结器。
    state.encoder.push(CallLabel { label: state.gc_create_label })
    state.encoder.push(MovRspOffsetReg32 { offset: heap_offset, src: Rax })
    state.encoder.push(TestRegReg { dst: Rax, src: Rax })
    state.encoder.push(Jne { label: heap_ready_label })
    state.encoder.push(Jmp { label: register_error_label })
    state.encoder.push(Label { id: heap_ready_label })
    state.encoder.push(MovRegRspOffset { dst: Rcx, offset: env_offset })
    state.encoder.push(MovRegRspOffset { dst: Rdx, offset: heap_offset })
    state.encoder.push(LeaTextRelative { dst: R8, label: state.node_finalize_label })
    state.encoder.push(XorReg { dst: R9, src: R9 })
    state.encoder.push(CallImport { slot: slots.set_instance_data })
    state.encoder.push(CmpRegImm32 { reg: Rax, imm: 0 as u32 })
    state.encoder.push(Jne { label: register_error_label })
    let mut index: usize = 0
    while index < exports.length() {
        let export_item: ValkyrieNodeExport = exports⁅index⁆
        # napi_create_function(env, name, length, wrapper, NULL, &result)
        state.encoder.push(MovRegRspOffset { dst: Rcx, offset: env_offset })
        state.encoder.push(LeaRipRelative { dst: Rdx, label: export_item.name_label })
        state.encoder.push(MovRegImm32 { reg: R8, imm: export_item.public_name_bytes })
        state.encoder.push(LeaTextRelative { dst: R9, label: export_item.wrapper_label })
        state.encoder.push(MovRspOffsetImm32 { offset: 32, value: 0 as u32 })
        state.encoder.push(LeaRspOffset { dst: Rax, offset: function_offset })
        state.encoder.push(MovRspOffsetReg32 { offset: 40, src: Rax })
        state.encoder.push(CallImport { slot: slots.create_function })
        state.encoder.push(CmpRegImm32 { reg: Rax, imm: 0 as u32 })
        state.encoder.push(Jne { label: register_error_label })
        # napi_set_named_property(env, exports, name, function)
        state.encoder.push(MovRegRspOffset { dst: Rcx, offset: env_offset })
        state.encoder.push(MovRegRspOffset { dst: Rdx, offset: exports_offset })
        state.encoder.push(LeaRipRelative { dst: R8, label: export_item.name_label })
        state.encoder.push(MovRegRspOffset { dst: R9, offset: function_offset })
        state.encoder.push(CallImport { slot: slots.set_property })
        state.encoder.push(CmpRegImm32 { reg: Rax, imm: 0 as u32 })
        state.encoder.push(Jne { label: register_error_label })
        index = index + 1
    }
    state.encoder.push(MovRegRspOffset { dst: Rax, offset: exports_offset })
    state.encoder.push(AddRsp { imm: frame_size })
    state.encoder.push(Ret)
    # 注册失败回滚：释放本环境堆并清除 instance data，抛错后返回 NULL。
    state.encoder.push(Label { id: register_error_label })
    state.encoder.push(MovRegRspOffset { dst: Rcx, offset: heap_offset })
    state.encoder.push(TestRegReg { dst: Rcx, src: Rcx })
    state.encoder.push(Je { label: destroyed_label })
    state.encoder.push(CallLabel { label: state.gc_destroy_label })
    state.encoder.push(Label { id: destroyed_label })
    state.encoder.push(MovRegRspOffset { dst: Rcx, offset: env_offset })
    state.encoder.push(XorReg { dst: Rdx, src: Rdx })
    state.encoder.push(XorReg { dst: R8, src: R8 })
    state.encoder.push(XorReg { dst: R9, src: R9 })
    state.encoder.push(CallImport { slot: slots.set_instance_data })
    state.encoder.push(MovRegRspOffset { dst: Rcx, offset: env_offset })
    state.encoder.push(XorReg { dst: Rdx, src: Rdx })
    state.encoder.push(LeaRipRelative { dst: R8, label: runtime_error_label })
    state.encoder.push(CallImport { slot: slots.throw_error })
    state.encoder.push(MovRegImm32 { reg: Rax, imm: 0 as u32 })
    state.encoder.push(AddRsp { imm: frame_size })
    state.encoder.push(Ret)
}

micro valkyrie_emit_x64_node_addon(
    module: MirModule,
    abi: NativeAbi,
    module_name: utf8,
    locale_bundle: [u8]
) -> Result<ValkyrieEmittedImage, utf8> {
    let state: X64LowerState = x64_lower_state()
    state.gc_context_register = true
    match mir_lower_module_into(state, module, abi) {
        case Fine(_):
            ()
        case Fail(error):
            return Fail(error)
    }
    # 正式资源装配：locale 资源包进入 `.rsrc` 与 `.rdata`，并导出访问函数。
    if locale_bundle.length() > 0 {
        let bundle_label: LabelId = x64_lower_new_label(state)
        x64_set_label(state.rdata_labels, bundle_label, state.rdata.length() as u32)
        let mut bundle_index: usize = 0
        while bundle_index < locale_bundle.length() {
            state.rdata.push(locale_bundle⁅bundle_index⁆)
            bundle_index = bundle_index + 1
        }
        state.encoder.push(Label { id: state.locale_bundle_ptr_label })
        state.encoder.push(LeaRipRelative { dst: Rax, label: bundle_label })
        state.encoder.push(Ret)
        state.encoder.push(Label { id: state.locale_bundle_len_label })
        state.encoder.push(MovRegImm32 { reg: Rax, imm: locale_bundle.length() as u32 })
        state.encoder.push(Ret)
    }
    # 分阶段统计导出：返回由每次调用结束时镜像的 `.data` 统计区地址。
    x64_lower_gc_ensure_stats(state)
    state.encoder.push(Label { id: state.gc_stats_label_entry })
    state.encoder.push(LeaDataRelative { dst: Rax, label: x64_lower_gc_stats_label(state) })
    state.encoder.push(Ret)
    let mut exports: [ValkyrieNodeExport] = []
    let mut public_names: [utf8] = []
    let mut source_names: [utf8] = []
    let mut function_index: usize = 0
    while function_index < module.functions.length() {
        let function: MirFunction = module.functions⁅function_index⁆
        if function.is_exported {
            if !valkyrie_node_export_supported(function) {
                return Fail("Node-API 导出暂不支持该函数签名：" ++ function.symbol)
            }
            let public_name: utf8 = valkyrie_node_export_public_name(function)
            let mut prior_index: usize = 0
            while prior_index < public_names.length() {
                if public_names⁅prior_index⁆ == public_name {
                    return Fail("Node-API 导出公开名冲突：" ++ public_name
                        ++ "（" ++ source_names⁅prior_index⁆ ++ " 与 " ++ function.name ++ "）")
                }
                prior_index = prior_index + 1
            }
            public_names = x64_lower_push_text(public_names, public_name)
            source_names = x64_lower_push_text(source_names, function.name)
            let wrapper_label: LabelId = x64_lower_new_label(state)
            let name_label: LabelId = x64_lower_add_cstring(state, public_name)
            exports = valkyrie_node_push_export(exports, ValkyrieNodeExport {
                function: function,
                wrapper_label: wrapper_label,
                name_label: name_label,
                public_name_bytes: valkyrie_node_text_bytes(public_name)
            })
        }
        function_index = function_index + 1
    }
    if exports.length() == 0 {
        return Fail("Node-API 模块至少需要一个导出函数")
    }
    let bigint_error_label: LabelId = x64_lower_add_cstring(state, "expected bigint arguments")
    let runtime_error_label: LabelId = x64_lower_add_cstring(state, "module runtime initialization failed")
    let slots: ValkyrieNodeImportSlots = valkyrie_node_import_slots(state)
    let mut export_index: usize = 0
    while export_index < exports.length() {
        match valkyrie_node_emit_export_wrapper(state, exports⁅export_index⁆, slots, bigint_error_label) {
            case Fine(_):
                ()
            case Fail(error):
                return Fail(error)
        }
        export_index = export_index + 1
    }
    valkyrie_node_emit_finalizer(state)
    valkyrie_node_emit_registration(state, exports, slots, runtime_error_label)
    let lowered: ValkyrieX64LoweredModule = match x64_lower_finish(state) {
        case Fine(value):
            value
        case Fail(error):
            return Fail(error)
    }
    let entry_offset: i32 = x64_label_offset(lowered.encoded.labels, state.node_register_label)
    if entry_offset < 0 {
        return Fail("缺少 Node-API 注册入口标签")
    }
    let mut native_export_list: ArrayList<PeNativeExport> = ArrayList::new(3)
    native_export_list.push(PeNativeExport { name: "napi_register_module_v1", offset: entry_offset as u32 })
    if locale_bundle.length() > 0 {
        let ptr_offset: i32 = x64_label_offset(lowered.encoded.labels, state.locale_bundle_ptr_label)
        let len_offset: i32 = x64_label_offset(lowered.encoded.labels, state.locale_bundle_len_label)
        if ptr_offset < 0 || len_offset < 0 {
            return Fail("缺少 locale 资源访问函数标签")
        }
        native_export_list.push(PeNativeExport { name: "nyar_locale_bundle_ptr", offset: ptr_offset as u32 })
        native_export_list.push(PeNativeExport { name: "nyar_locale_bundle_len", offset: len_offset as u32 })
    }
    let stats_offset: i32 = x64_label_offset(lowered.encoded.labels, state.gc_stats_label_entry)
    if stats_offset < 0 {
        return Fail("缺少统计查询函数标签")
    }
    native_export_list.push(PeNativeExport { name: "nyar_gc_stats", offset: stats_offset as u32 })
    let native_exports: [PeNativeExport] = native_export_list.to_array()
    let imports: [PeNativeImportRequest] = lowered.imports
    let resource_entries: [PeResourceEntry] = if locale_bundle.length() > 0 {
        [PeResourceEntry { id: 1 as u32, data: locale_bundle }]
    }
    else {
        []
    }
    let image_bytes: [u8] = match emitter_build_pe_image(
        lowered.encoded,
        lowered.rdata,
        lowered.data,
        lowered.rdata_labels,
        lowered.data_labels,
        lowered.text_ptr_fixups,
        imports,
        true,
        module_name,
        native_exports,
        0 as u32,
        resource_entries) {
        case Fine(bytes):
            bytes
        case Fail(error):
            return Fail(error)
    }
    return Fine(ValkyrieEmittedImage {
        bytes: image_bytes,
        exports: ["napi_register_module_v1"]
    })
}

micro valkyrie_node_push_export(items: [ValkyrieNodeExport], value: ValkyrieNodeExport) -> [ValkyrieNodeExport] {
    let mut list: ArrayList<ValkyrieNodeExport> = ArrayList::new(items.length() + 1)
    let mut index: usize = 0
    while index < items.length() {
        list.push(items⁅index⁆)
        index = index + 1
    }
    list.push(value)
    return list.to_array()
}
