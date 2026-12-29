namespace nyar.emitter.native.link;

using nyar.emitter.native.link;
using nyar.emitter.native.x64.assembly.{X64EncodedModule};
using nyar.emitter.native.x64.program.{X64ImportRequest};
using nyar.emitter.native.x64.{X64TextPointerFixup};
using std.collection.{ArrayList};
using std.types.{Result, Fine, Fail, Option, Some, None};
using std.data.binary.{DataLabel, data_label_offset};
using std.data.binary.pe;
using std.data.binary.pe.{
    PeNativeImportRequest, PeNativeExport, PeNativeImportTable, PeNativeLayout,
    PeResourceSection, PeByteWriter, PeNativeImage, PeResourceEntry
};

# 原生 PE 镜像装配：仅负责把已编码的 x86-64 机器码、数据段与导入请求编排为 PE 字节。
# 指令编码与汇编归 x64 目标层，容器读写归 std.data.binary.pe，跨格式组合归本层。
# 本层不持有编码器，不认识任何语言 IR、ISA 指令选择或 ABI 帧布局。

# ── PE32+ 映像事实（具名零参函数，不散落裸数字） ──────────────────────────────

# PE32+ 首选映像基址（Optional Header ImageBase）：本链接层唯一持有该事实。
# std.data.binary.pe 容器头写出当前仍各自持有同一字面量；待该侧暴露结构化
# ImageBase 字段后由其消费本事实，本层不保留第二份副本。
micro emitter_pe_preferred_image_base() -> u64 {
    return 0x180000000 as u64
}

# 由首选基址、节 RVA 与标签偏移计算机器码绝对地址；调用方只消费该结构化结果。
micro emitter_pe_text_absolute_address(text_rva: u32, text_offset: u32) -> u64 {
    return emitter_pe_preferred_image_base() + (text_rva + text_offset) as u64
}

micro emitter_find_import_slot(table: PeNativeImportTable, dll: utf8, function: utf8) -> Option<u32> {
    let mut index: usize = 0
    while index < table.slot_offsets.length() {
        if table.slot_dlls⁅index⁆ == dll && table.slot_functions⁅index⁆ == function {
            return Some(table.slot_offsets⁅index⁆ as u32)
        }
        index = index + 1
    }
    return None
}

micro emitter_build_pe_image(
    encoded: X64EncodedModule,
    imports: [X64ImportRequest],
    rdata_bytes: [u8],
    data_bytes: [u8],
    rdata_labels: [DataLabel],
    data_labels: [DataLabel],
    text_ptr_fixups: [X64TextPointerFixup],
    import_order: [PeNativeImportRequest],
    is_dll: bool,
    module_name: utf8,
    exports: [PeNativeExport],
    entry_point: u32,
    resource_entries: [PeResourceEntry]
) -> Result<[u8], utf8> {
    if is_dll && text_ptr_fixups.length() > 0 {
        return Fail("PE DLL 的绝对代码地址需要基址重定位")
    }
    let table: PeNativeImportTable = pe_native_build_import_table(import_order)
    let edata_preview: [u8] = pe_native_build_export_directory(module_name, exports)
    let resource_section: PeResourceSection = match pe_native_build_resource_section(resource_entries) {
        case Fine(section): section
        case Fail(error): return Fail(error)
    }
    let text_len: u32 = match pe_native_length_u32(encoded.text.length()) {
        case Some(value): value
        case None: return Fail(".text 长度超过 u32")
    }
    let rdata_len: u32 = match pe_native_length_u32(rdata_bytes.length()) {
        case Some(value): value
        case None: return Fail(".rdata 长度超过 u32")
    }
    let data_len: u32 = match pe_native_length_u32(data_bytes.length()) {
        case Some(value): value
        case None: return Fail(".data 长度超过 u32")
    }
    let idata_len: u32 = match pe_native_length_u32(table.bytes.length()) {
        case Some(value): value
        case None: return Fail(".idata 长度超过 u32")
    }
    let edata_len: u32 = match pe_native_length_u32(edata_preview.length()) {
        case Some(value): value
        case None: return Fail(".edata 长度超过 u32")
    }
    let rsrc_len: u32 = match pe_native_length_u32(resource_section.bytes.length()) {
        case Some(value): value
        case None: return Fail(".rsrc 长度超过 u32")
    }
    let layout: PeNativeLayout = match pe_native_layout_compute(text_len, rdata_len, data_len, idata_len, edata_len, rsrc_len) {
        case Some(value): value
        case None: return Fail("PE 节布局尺寸溢出")
    }
    let rdata_rva: u32 = if layout.has_rdata { layout.rdata.rva } else { 0 as u32 }
    let data_rva: u32 = if layout.has_data { layout.data.rva } else { 0 as u32 }
    let idata_rva: u32 = if layout.has_idata { layout.idata.rva } else { 0 as u32 }
    let mut iat_rvas: ArrayList<u32> = ArrayList::new(import_order.length())
    let mut order_index: usize = 0
    while order_index < import_order.length() {
        let request: PeNativeImportRequest = import_order⁅order_index⁆
        match emitter_find_import_slot(table, request.dll, request.function) {
            case Some(slot_offset):
                iat_rvas.push(idata_rva + slot_offset)
            case None:
                return Fail("缺少导入槽：" ++ request.dll ++ "!" ++ request.function)
        }
        order_index = order_index + 1
    }
    let text: [u8] = match native_link_apply_x64_relocations(
        encoded,
        imports,
        layout.text.rva,
        rdata_labels,
        rdata_rva,
        data_labels,
        data_rva,
        iat_rvas.to_array()) {
        case Fine(bytes):
            bytes
        case Fail(error):
            return Fail(error)
    }
    let mut rdata_writer: PeByteWriter = pe_byte_writer()
    rdata_writer.push_bytes(rdata_bytes)
    let mut ptr_index: usize = 0
    while ptr_index < text_ptr_fixups.length() {
        let fixup: X64TextPointerFixup = text_ptr_fixups⁅ptr_index⁆
        match data_label_offset(encoded.labels, fixup.label) {
            case Some(text_offset):
                let value: u64 = emitter_pe_text_absolute_address(layout.text.rva, text_offset)
                rdata_writer.patch_u64_le(fixup.offset as usize, value)
            case None:
                return Fail("缺少 .text 标签：{fixup.label.value}")
        }
        ptr_index = ptr_index + 1
    }
    let rsrc_bytes: [u8] = if layout.has_rsrc {
        match pe_native_patch_resource_rvas(resource_section, layout.rsrc.rva) {
            case Fine(patched): patched
            case Fail(error): return Fail(error)
        }
    }
    else {
        resource_section.bytes
    }
    let image: PeNativeImage = PeNativeImage {
        text: text,
        rdata: rdata_writer.finish(),
        data: data_bytes,
        rsrc: rsrc_bytes,
        idata: table.bytes,
        imports: table.imports,
        exports: exports,
        text_rel32_fixups: [],
        is_dll: is_dll,
        entry_point: entry_point,
        module_name: module_name
    }
    return pe_write_native_image(image)
}
