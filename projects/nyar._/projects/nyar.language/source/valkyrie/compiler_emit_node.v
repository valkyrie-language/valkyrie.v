namespace nyar.language.valkyrie;

using std.collection::{ArrayList};
using std.types::{Result};
using std.data.text.valkyrie;
using nyar.language.valkyrie.mir;
using std.data.binary.x64::{EncodedModule, x64_label_offset, x64_native_build_image};
using std.data.binary.x64::{Label, SubRsp, AddRsp, MovRegImm32, MovRspOffsetImm32, MovRegRspOffset, MovRspOffsetReg32};
using std.data.binary.x64::{LeaRipRelative, LeaRspOffset, MovRegMemReg, CallLabel, CallImport, Ret};
using std.data.binary.x64::{Rax, Rcx, Rdx, R8, R9};
using std.data.binary.pe::{PeNativeExport, PeNativeImportRequest};

# Windows x64 Node-API 扩展发射：保留 MIR 函数体，追加 N-API 回调包装与
# `napi_register_module_v1` 注册入口，全部 N-API 符号从宿主 `node.exe` 导入。
# 当前导出面仅闭合无参数、返回 i64 域整数或布尔的函数，其余签名在写出前结构化拒绝。

structure ValkyrieNodeExport {
    function: MirFunction
    wrapper_label: utf8
    name_label: utf8
    pointer_label: utf8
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

micro valkyrie_node_export_supported(function: MirFunction) -> bool {
    if function.params.length() > 0 {
        return false
    }
    if function.return_type == "bool" {
        return true
    }
    return valkyrie_node_export_is_integer(function.return_type)
}

micro valkyrie_node_text_bytes(text: utf8) -> u32 {
    return text.bytes().length() as u32
}

micro valkyrie_node_frame_slot(base: u32, index: u32) -> i32 {
    return base as i32 + (index * 8 as u32) as i32
}

# 附加导入请求：包装器与注册入口共用的 N-API 符号。
micro valkyrie_node_import_slot(state: X64LowerState, function: utf8) -> usize {
    return x64_lower_ensure_import(state, "@node:" ++ function, "node.exe", function)
}

micro valkyrie_node_emit_export_wrapper(
    state: X64LowerState,
    export_item: ValkyrieNodeExport,
    bigint_slot: usize,
    boolean_slot: usize
) -> unit {
    let function: MirFunction = export_item.function
    let base: u32 = 32 as u32
    let frame_size: u32 = x64_lower_frame_size(base, 3)
    let env_offset: i32 = valkyrie_node_frame_slot(base, 0 as u32)
    let value_offset: i32 = valkyrie_node_frame_slot(base, 1 as u32)
    let out_offset: i32 = valkyrie_node_frame_slot(base, 2 as u32)
    state.encoder.push(Label { name: export_item.wrapper_label })
    state.encoder.push(SubRsp { imm: frame_size })
    state.encoder.push(MovRspOffsetReg32 { offset: env_offset, src: Rcx })
    state.encoder.push(CallLabel { label: x64_lower_function_label(function.symbol) })
    state.encoder.push(MovRspOffsetReg32 { offset: value_offset, src: Rax })
    state.encoder.push(MovRegRspOffset { dst: Rcx, offset: env_offset })
    state.encoder.push(MovRegRspOffset { dst: Rdx, offset: value_offset })
    state.encoder.push(LeaRspOffset { dst: R8, offset: out_offset })
    if function.return_type == "bool" {
        state.encoder.push(CallImport { slot: boolean_slot })
    }
    else {
        state.encoder.push(CallImport { slot: bigint_slot })
    }
    state.encoder.push(MovRegRspOffset { dst: Rax, offset: out_offset })
    state.encoder.push(AddRsp { imm: frame_size })
    state.encoder.push(Ret)
}

micro valkyrie_node_emit_registration(
    state: X64LowerState,
    exports: [ValkyrieNodeExport],
    create_function_slot: usize,
    set_property_slot: usize
) -> unit {
    # Win64：影子空间 32 字节 + 两个栈参数 16 字节，帧槽从 48 起，互不重叠。
    let base: u32 = 48 as u32
    let frame_size: u32 = x64_lower_frame_size(base, 3)
    let env_offset: i32 = valkyrie_node_frame_slot(base, 0 as u32)
    let exports_offset: i32 = valkyrie_node_frame_slot(base, 1 as u32)
    let function_offset: i32 = valkyrie_node_frame_slot(base, 2 as u32)
    state.encoder.push(Label { name: "napi_register_module_v1" })
    state.encoder.push(SubRsp { imm: frame_size })
    state.encoder.push(MovRspOffsetReg32 { offset: env_offset, src: Rcx })
    state.encoder.push(MovRspOffsetReg32 { offset: exports_offset, src: Rdx })
    let mut index: usize = 0
    while index < exports.length() {
        let export_item: ValkyrieNodeExport = exports⁅index⁆
        let name_bytes: u32 = valkyrie_node_text_bytes(export_item.function.name)
        x64_lower_add_text_ptr(state, export_item.pointer_label, export_item.wrapper_label)
        # napi_create_function(env, name, length, wrapper, NULL, &result)
        state.encoder.push(MovRegRspOffset { dst: Rcx, offset: env_offset })
        state.encoder.push(LeaRipRelative { dst: Rdx, label: export_item.name_label })
        state.encoder.push(MovRegImm32 { reg: R8, imm: name_bytes })
        state.encoder.push(LeaRipRelative { dst: Rax, label: export_item.pointer_label })
        state.encoder.push(MovRegMemReg { dst: R9, base: Rax, offset: 0 })
        state.encoder.push(MovRspOffsetImm32 { offset: 32, value: 0 as u32 })
        state.encoder.push(LeaRspOffset { dst: Rax, offset: function_offset })
        state.encoder.push(MovRspOffsetReg32 { offset: 40, src: Rax })
        state.encoder.push(CallImport { slot: create_function_slot })
        # napi_set_named_property(env, exports, name, function)
        state.encoder.push(MovRegRspOffset { dst: Rcx, offset: env_offset })
        state.encoder.push(MovRegRspOffset { dst: Rdx, offset: exports_offset })
        state.encoder.push(LeaRipRelative { dst: R8, label: export_item.name_label })
        state.encoder.push(MovRegRspOffset { dst: R9, offset: function_offset })
        state.encoder.push(CallImport { slot: set_property_slot })
        index = index + 1
    }
    state.encoder.push(MovRegRspOffset { dst: Rax, offset: exports_offset })
    state.encoder.push(AddRsp { imm: frame_size })
    state.encoder.push(Ret)
}

micro valkyrie_emit_x64_node_addon(
    module: MirModule,
    abi: ValkyrieX64Abi,
    module_name: utf8
) -> Result<ValkyrieEmittedImage, utf8> {
    let state: X64LowerState = x64_lower_state()
    match mir_lower_module_into(state, module, abi) {
        case Fine(_):
            ()
        case Fail(error):
            return Fail(error)
    }
    let mut exports: [ValkyrieNodeExport] = []
    let mut uses_bigint: bool = false
    let mut uses_boolean: bool = false
    let mut function_index: usize = 0
    while function_index < module.functions.length() {
        let function: MirFunction = module.functions⁅function_index⁆
        if function.is_exported {
            if !valkyrie_node_export_supported(function) {
                return Fail("Node-API 导出暂不支持该函数签名：" ++ function.symbol)
            }
            let wrapper_label: utf8 = "node:wrap:" ++ function.symbol
            let name_label: utf8 = "node:name:" ++ function.symbol
            let pointer_label: utf8 = "node:ptr:" ++ function.symbol
            x64_lower_add_cstring(state, name_label, function.name)
            exports = valkyrie_node_push_export(exports, ValkyrieNodeExport {
                function: function,
                wrapper_label: wrapper_label,
                name_label: name_label,
                pointer_label: pointer_label
            })
            if function.return_type == "bool" {
                uses_boolean = true
            }
            else {
                uses_bigint = true
            }
        }
        function_index = function_index + 1
    }
    if exports.length() == 0 {
        return Fail("Node-API 模块至少需要一个导出函数")
    }
    let create_function_slot: usize = valkyrie_node_import_slot(state, "napi_create_function")
    let set_property_slot: usize = valkyrie_node_import_slot(state, "napi_set_named_property")
    let mut bigint_slot: usize = 0
    let mut boolean_slot: usize = 0
    if uses_bigint {
        bigint_slot = valkyrie_node_import_slot(state, "napi_create_bigint_int64")
    }
    if uses_boolean {
        boolean_slot = valkyrie_node_import_slot(state, "napi_get_boolean")
    }
    let mut export_index: usize = 0
    while export_index < exports.length() {
        valkyrie_node_emit_export_wrapper(state, exports⁅export_index⁆, bigint_slot, boolean_slot)
        export_index = export_index + 1
    }
    valkyrie_node_emit_registration(state, exports, create_function_slot, set_property_slot)
    let lowered: ValkyrieX64LoweredModule = x64_lower_finish(state)
    let entry_offset: i32 = x64_label_offset(lowered.encoded.labels, "napi_register_module_v1")
    if entry_offset < 0 {
        return Fail("缺少 Node-API 注册入口标签")
    }
    let native_exports: [PeNativeExport] = [
        PeNativeExport { name: "napi_register_module_v1", offset: entry_offset as u32 }
    ]
    let imports: [PeNativeImportRequest] = valkyrie_emit_import_requests(lowered.imports)
    let image_bytes: [u8] = match x64_native_build_image(
        lowered.encoded,
        lowered.rdata,
        lowered.rdata_labels,
        lowered.text_ptr_fixups,
        imports,
        true,
        module_name,
        native_exports,
        0 as u32) {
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
