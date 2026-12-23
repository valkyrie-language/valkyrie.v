namespace nyar.language.native;

using nyar.language.native;
using nyar.language.native.mir;
using nyar.language.valkyrie;

using std.collection.{ArrayList};
using std.types.{Result};
using nyar.language.valkyrie.mir;
using std.data.binary.x64.{EncodedModule, X64TextPtrFixup, x64_label_offset, LabelId};
using nyar.emitter.native.link.{emitter_build_pe_image};
using std.data.binary.x64.{Label, LeaRipRelative, LeaDataRelative, MovRegImm32, Ret, Rax, X64Instruction, x64_set_label};
using std.data.binary.pe.{PeNativeExport, PeNativeImportRequest, PeResourceEntry};
using nyar.emitter.native.abi.{NativeAbi};

# V 侧编译器发射入口：把已验证的 MIR 降低为 x86-64，再封装为 PE32+ 制品字节。
# 当前仅覆盖 lowering 支持的 MIR 子集；未覆盖的形状由 lowering 以结构化失败返回。

structure ValkyrieEmittedImage {
    bytes: [u8]
    exports: [utf8]
}

micro valkyrie_emit_x64_dll(
    module: MirModule,
    abi: NativeAbi,
    module_name: utf8,
    locale_bundle: [u8]
) -> Result<ValkyrieEmittedImage, utf8> {
    let state: X64LowerState = x64_lower_state()
    match mir_lower_module_into(state, module, abi) {
        case Fine(_):
            ()
        case Fail(error):
            return Fail(error)
    }
    # 正式资源装配：locale 资源包同时进入 `.rsrc` 资源节与 `.rdata` 只读区，
    # 并导出访问函数供宿主在无源码目录环境读取。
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
    # 分阶段统计导出：查询托管堆统计并写入 `.data` 统计区，返回该区地址。
    x64_lower_gc_ensure_stats(state)
    state.encoder.push(Label { id: state.gc_stats_label_entry })
    let mut stats_out: ArrayList<X64Instruction> = ArrayList::new(0)
    x64_lower_gc_query_stats_direct(state, stats_out)
    let mut stats_index: usize = 0
    while stats_index < stats_out.length() {
        state.encoder.push(stats_out⁅stats_index⁆)
        stats_index = stats_index + 1
    }
    state.encoder.push(LeaDataRelative { dst: Rax, label: x64_lower_gc_stats_label(state) })
    state.encoder.push(Ret)
    let lowered: ValkyrieX64LoweredModule = match x64_lower_finish(state) {
        case Fine(value):
            value
        case Fail(error):
            return Fail(error)
    }
    let encoded: EncodedModule = lowered.encoded
    let mut exports: ArrayList<PeNativeExport> = ArrayList::new(0)
    let mut export_names: ArrayList<utf8> = ArrayList::new(0)
    let mut function_index: usize = 0
    while function_index < module.functions.length() {
        let function: MirFunction = module.functions⁅function_index⁆
        if function.is_exported {
            let target: X64FunctionLookup = x64_lower_declared_function_id(state, function.declaration)
            if !target.found {
                return Fail("缺少导出函数身份：" ++ function.symbol)
            }
            let offset: i32 = x64_label_offset(encoded.labels, x64_lower_function_label(state, target.function))
            if offset < 0 {
                return Fail("缺少导出函数标签：" ++ function.symbol)
            }
            exports.push(PeNativeExport {
                name: function.symbol,
                offset: offset as u32
            })
            export_names.push(function.symbol)
        }
        function_index = function_index + 1
    }
    if locale_bundle.length() > 0 {
        let ptr_offset: i32 = x64_label_offset(encoded.labels, state.locale_bundle_ptr_label)
        let len_offset: i32 = x64_label_offset(encoded.labels, state.locale_bundle_len_label)
        if ptr_offset < 0 || len_offset < 0 {
            return Fail("缺少 locale 资源访问函数标签")
        }
        exports.push(PeNativeExport { name: "nyar_locale_bundle_ptr", offset: ptr_offset as u32 })
        exports.push(PeNativeExport { name: "nyar_locale_bundle_len", offset: len_offset as u32 })
    }
    let stats_offset: i32 = x64_label_offset(encoded.labels, state.gc_stats_label_entry)
    if stats_offset < 0 {
        return Fail("缺少统计查询函数标签")
    }
    exports.push(PeNativeExport { name: "nyar_gc_stats", offset: stats_offset as u32 })
    let imports: [PeNativeImportRequest] = lowered.imports
    let resource_entries: [PeResourceEntry] = if locale_bundle.length() > 0 {
        [PeResourceEntry { id: 1 as u32, data: locale_bundle }]
    }
    else {
        []
    }
    let image_bytes: [u8] = match emitter_build_pe_image(
        encoded,
        lowered.rdata,
        lowered.data,
        lowered.rdata_labels,
        lowered.data_labels,
        lowered.text_ptr_fixups,
        imports,
        true,
        module_name,
        exports.to_array(),
        0 as u32,
        resource_entries) {
        case Fine(bytes):
            bytes
        case Fail(error):
            return Fail(error)
    }
    return Fine(ValkyrieEmittedImage {
        bytes: image_bytes,
        exports: export_names.to_array()
    })
}

micro valkyrie_emit_x64_executable(
    module: MirModule,
    abi: NativeAbi,
    entry_symbol: utf8,
    locale_bundle: [u8]
) -> Result<ValkyrieEmittedImage, utf8> {
    let state: X64LowerState = x64_lower_state()
    let mut entry_declaration: i32 = -1
    let mut entry_index: usize = 0
    while entry_index < module.functions.length() {
        if module.functions⁅entry_index⁆.symbol == entry_symbol {
            entry_declaration = module.functions⁅entry_index⁆.declaration
            break
        }
        entry_index = entry_index + 1
    }
    if entry_declaration < 0 {
        return Fail("缺少入口标签：" ++ entry_symbol)
    }
    match mir_lower_module_into(state, module, abi) {
        case Fine(_):
            ()
        case Fail(error):
            return Fail(error)
    }
    let lowered: ValkyrieX64LoweredModule = match x64_lower_finish(state) {
        case Fine(value):
            value
        case Fail(error):
            return Fail(error)
    }
    let encoded: EncodedModule = lowered.encoded
    let entry_target: X64FunctionLookup = x64_lower_declared_function_id(state, entry_declaration)
    if !entry_target.found {
        return Fail("缺少入口函数身份：" ++ entry_symbol)
    }
    let entry_offset: i32 = x64_label_offset(encoded.labels, x64_lower_function_label(state, entry_target.function))
    if entry_offset < 0 {
        return Fail("缺少入口标签：" ++ entry_symbol)
    }
    let empty_fixups: [X64TextPtrFixup] = lowered.text_ptr_fixups
    let imports: [PeNativeImportRequest] = lowered.imports
    let empty_exports: [PeNativeExport] = []
    let resource_entries: [PeResourceEntry] = if locale_bundle.length() > 0 {
        [PeResourceEntry { id: 1 as u32, data: locale_bundle }]
    }
    else {
        []
    }
    let image_bytes: [u8] = match emitter_build_pe_image(
        encoded,
        lowered.rdata,
        lowered.data,
        lowered.rdata_labels,
        lowered.data_labels,
        empty_fixups,
        imports,
        false,
        "",
        empty_exports,
        entry_offset as u32,
        resource_entries) {
        case Fine(bytes):
            bytes
        case Fail(error):
            return Fail(error)
    }
    return Fine(ValkyrieEmittedImage {
        bytes: image_bytes,
        exports: []
    })
}
