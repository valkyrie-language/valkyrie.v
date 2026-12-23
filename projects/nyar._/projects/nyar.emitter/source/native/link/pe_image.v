namespace nyar.emitter.native.link;

using nyar.emitter.native.link;

using std.collection.{ArrayList};
using std.types.{Result};
using std.data.binary.x64;
using std.data.binary.pe;

# 原生 PE 镜像装配：把 x86-64 编码结果、数据段与导入请求编排为可执行文件或 DLL 字节。
# 指令编码归 std.data.binary.x64，容器读写归 std.data.binary.pe，跨格式组合归本层。
# 入口语义、导出集合与语言侧降低由上层适配器拥有，本层不认识任何语言 IR。

class EmitterPeImageBuilder {
    encoder: X64Encoder
    rdata: ArrayList<u8>
    rdata_labels: ArrayList<X64Label>
    data: ArrayList<u8>
    data_labels: ArrayList<X64Label>
    text_ptr_fixups: ArrayList<X64TextPtrFixup>
    import_order: ArrayList<PeNativeImportRequest>
}

imply EmitterPeImageBuilder {
    micro new() -> Self {
        return EmitterPeImageBuilder {
            encoder: x64_encoder(),
            rdata: ArrayList::new(0),
            rdata_labels: ArrayList::new(0),
            data: ArrayList::new(0),
            data_labels: ArrayList::new(0),
            text_ptr_fixups: ArrayList::new(0),
            import_order: ArrayList::new(0)
        }
    }

    micro push(mut self, instruction: X64Instruction) -> unit {
        self.encoder.push(instruction)
    }

    micro add_data(mut self, label: LabelId, data: [u8]) -> u32 {
        let offset: u32 = self.data.length() as u32
        x64_set_label(self.data_labels, label, offset)
        let mut index: usize = 0
        while index < data.length() {
            self.data.push(data⁅index⁆)
            index = index + 1
        }
        return offset
    }

    # 注册导入并返回 IAT 槽索引；同一 `(dll, function)` 复用首个槽。
    micro import_symbol(mut self, dll: utf8, function: utf8) -> usize {
        let mut index: usize = 0
        while index < self.import_order.length() {
            let existing: PeNativeImportRequest = self.import_order⁅index⁆
            if existing.dll == dll && existing.function == function {
                return index
            }
            index = index + 1
        }
        self.import_order.push(PeNativeImportRequest { dll: dll, function: function })
        return self.import_order.length() - 1
    }

    micro finish_encoded(self) -> Result<EncodedModule, utf8> {
        return self.encoder.finish()
    }

    # 向 `.rdata` 追加数据并返回标签偏移；数据尾部补 NUL 分隔。
    micro add_rdata(mut self, label: LabelId, data: [u8]) -> u32 {
        let offset: u32 = self.rdata.length() as u32
        x64_set_label(self.rdata_labels, label, offset)
        let mut index: usize = 0
        while index < data.length() {
            self.rdata.push(data⁅index⁆)
            index = index + 1
        }
        self.rdata.push(0 as u8)
        return offset
    }

    # 在 `.rdata` 追加指向 `.text` 标签的 8 字节指针槽。
    micro add_rdata_text_ptr(mut self, slot_label: LabelId, text_label: LabelId) -> u32 {
        let offset: u32 = self.rdata.length() as u32
        x64_set_label(self.rdata_labels, slot_label, offset)
        let mut index: usize = 0
        while index < 8 {
            self.rdata.push(0 as u8)
            index = index + 1
        }
        self.text_ptr_fixups.push(X64TextPtrFixup { offset: offset, label: text_label })
        return offset
    }

    # 在 `.rdata` 追加连续 qword 槽位，各指向 `.text` 标签；`base_label` 标记首槽。
    micro add_rdata_text_ptr_sequence(mut self, base_label: LabelId, text_labels: [LabelId]) -> u32 {
        let offset: u32 = self.rdata.length() as u32
        x64_set_label(self.rdata_labels, base_label, offset)
        let mut index: usize = 0
        while index < text_labels.length() {
            let slot_offset: u32 = self.rdata.length() as u32
            let mut byte_index: usize = 0
            while byte_index < 8 {
                self.rdata.push(0 as u8)
                byte_index = byte_index + 1
            }
            self.text_ptr_fixups.push(X64TextPtrFixup {
                offset: slot_offset,
                label: text_labels⁅index⁆
            })
            index = index + 1
        }
        return offset
    }

    # 写出 PE32+ 可执行文件；入口标签必须存在于 `.text`。
    micro build_executable(self, entry_label: LabelId) -> Result<[u8], utf8> {
        let encoded: EncodedModule = match self.encoder.finish() {
            case Fine(module):
                module
            case Fail(error):
                return Fail(error)
        }
        let entry_offset: i32 = x64_label_offset(encoded.labels, entry_label)
        if entry_offset < 0 {
            return Fail("缺少入口标签：{entry_label.value}")
        }
        let empty_exports: [PeNativeExport] = []
        return emitter_build_pe_image(
            encoded,
            self.rdata.to_array(),
            self.data.to_array(),
            self.rdata_labels.to_array(),
            self.data_labels.to_array(),
            self.text_ptr_fixups.to_array(),
            self.import_order.to_array(),
            false,
            "",
            empty_exports,
            entry_offset as u32,
            [])
    }

    # 写出 PE32+ DLL；导出符号的偏移由调用方给出。
    micro build_dll(self, module_name: utf8, exports: [PeNativeExport]) -> Result<[u8], utf8> {
        let encoded: EncodedModule = match self.encoder.finish() {
            case Fine(module):
                module
            case Fail(error):
                return Fail(error)
        }
        return emitter_build_pe_image(
            encoded,
            self.rdata.to_array(),
            self.data.to_array(),
            self.rdata_labels.to_array(),
            self.data_labels.to_array(),
            self.text_ptr_fixups.to_array(),
            self.import_order.to_array(),
            true,
            module_name,
            exports,
            0 as u32,
            [])
    }

    # 由已编码模块直接写出 DLL（供上层适配器接入自己的编码结果）。
    micro build_encoded_dll(self, encoded: EncodedModule, module_name: utf8, exports: [PeNativeExport]) -> Result<[u8], utf8> {
        return emitter_build_pe_image(
            encoded,
            self.rdata.to_array(),
            self.data.to_array(),
            self.rdata_labels.to_array(),
            self.data_labels.to_array(),
            self.text_ptr_fixups.to_array(),
            self.import_order.to_array(),
            true,
            module_name,
            exports,
            0 as u32,
            [])
    }

    # 由已编码模块直接写出可执行文件。
    micro build_encoded_executable(self, encoded: EncodedModule, entry_label: LabelId) -> Result<[u8], utf8> {
        let entry_offset: i32 = x64_label_offset(encoded.labels, entry_label)
        if entry_offset < 0 {
            return Fail("缺少入口标签：{entry_label.value}")
        }
        let empty_exports: [PeNativeExport] = []
        return emitter_build_pe_image(
            encoded,
            self.rdata.to_array(),
            self.data.to_array(),
            self.rdata_labels.to_array(),
            self.data_labels.to_array(),
            self.text_ptr_fixups.to_array(),
            self.import_order.to_array(),
            false,
            "",
            empty_exports,
            entry_offset as u32,
            [])
    }
}

micro emitter_find_import_slot(table: PeNativeImportTable, dll: utf8, function: utf8) -> i32 {
    let mut index: usize = 0
    while index < table.slot_offsets.length() {
        if table.slot_dlls⁅index⁆ == dll && table.slot_functions⁅index⁆ == function {
            return table.slot_offsets⁅index⁆ as i32
        }
        index = index + 1
    }
    return -1
}

micro emitter_build_pe_image(
    encoded: EncodedModule,
    rdata_bytes: [u8],
    data_bytes: [u8],
    rdata_labels: [X64Label],
    data_labels: [X64Label],
    text_ptr_fixups: [X64TextPtrFixup],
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
    let resource_section: PeResourceSection = pe_native_build_resource_section(resource_entries)
    let layout: PeNativeLayout = pe_native_layout_compute(
        encoded.text.length() as u32,
        rdata_bytes.length() as u32,
        data_bytes.length() as u32,
        table.bytes.length() as u32,
        edata_preview.length() as u32,
        resource_section.bytes.length() as u32)
    let rdata_rva: u32 = if layout.has_rdata { layout.rdata.rva } else { 0 as u32 }
    let data_rva: u32 = if layout.has_data { layout.data.rva } else { 0 as u32 }
    let idata_rva: u32 = if layout.has_idata { layout.idata.rva } else { 0 as u32 }
    let mut iat_rvas: ArrayList<u32> = ArrayList::new(import_order.length())
    let mut order_index: usize = 0
    while order_index < import_order.length() {
        let request: PeNativeImportRequest = import_order⁅order_index⁆
        let slot_offset: i32 = emitter_find_import_slot(table, request.dll, request.function)
        if slot_offset < 0 {
            return Fail("缺少导入槽：" ++ request.dll ++ "!" ++ request.function)
        }
        iat_rvas.push(idata_rva + slot_offset as u32)
        order_index = order_index + 1
    }
    let text: [u8] = match native_link_apply_x64_relocations(
        encoded,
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
        let fixup: X64TextPtrFixup = text_ptr_fixups⁅ptr_index⁆
        let text_offset: i32 = x64_label_offset(encoded.labels, fixup.label)
        if text_offset < 0 {
            return Fail("缺少 .text 标签：{fixup.label.value}")
        }
        let value: u64 = 0x180000000 as u64
            + (layout.text.rva + text_offset as u32) as u64
        rdata_writer.patch_u64_le(fixup.offset as usize, value)
        ptr_index = ptr_index + 1
    }
    let rsrc_bytes: [u8] = if layout.has_rsrc {
        pe_native_patch_resource_rvas(resource_section.bytes, layout.rsrc.rva, resource_entries)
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
