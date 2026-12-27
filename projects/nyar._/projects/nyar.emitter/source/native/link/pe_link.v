namespace nyar.emitter.native.link;

using nyar.emitter.native.link;
using nyar.emitter.native.x64.program.{X64ImportRequest};
using nyar.emitter.native.x64.{NativeX64Artifact, NativeX64Export};
using std.collection.{ArrayList};
using std.types.{Result, Fine, Fail, Option, Some, None};
using std.data.binary.{DataLabel, data_label_offset};
using std.data.binary.pe.{PeNativeExport, PeNativeImportRequest, PeResourceEntry};

# PE32+ 容器装配：消费容器中立的 x86-64 发射产物，转换为 PE 导入请求与导出表并写出可执行文件或 DLL。
# 本层只认识 PE 容器与中性发射产物，不认识任何语言语义，也不反向要求 x64 机器发射认识 PE。

micro native_pe_import_requests(requests: [X64ImportRequest]) -> [PeNativeImportRequest] {
    let mut out: ArrayList<PeNativeImportRequest> = ArrayList::new(requests.length())
    let mut index: usize = 0
    while index < requests.length() {
        let request: X64ImportRequest = requests⁅index⁆
        out.push(PeNativeImportRequest { dll: request.library, function: request.symbol })
        index = index + 1
    }
    return out.to_array()
}

micro native_pe_link_executable(artifact: NativeX64Artifact) -> Result<[u8], utf8> {
    let entry_offset: u32 = match data_label_offset(artifact.encoded.labels, artifact.entry_label) {
        case Some(offset): offset
        case None: return Fail("缺少入口标签：{artifact.entry_label.value}")
    }
    let empty_exports: [PeNativeExport] = []
    return emitter_build_pe_image(
        artifact.encoded,
        artifact.imports,
        artifact.rdata,
        artifact.data,
        artifact.rdata_labels,
        artifact.data_labels,
        artifact.text_ptr_fixups,
        native_pe_import_requests(artifact.imports),
        false,
        "",
        empty_exports,
        entry_offset,
        [])
}

micro native_pe_link_dll(artifact: NativeX64Artifact, module_name: utf8) -> Result<[u8], utf8> {
    return native_pe_link_dll_resources(artifact, module_name, [])
}

micro native_pe_link_dll_resources(artifact: NativeX64Artifact, module_name: utf8, resources: [PeResourceEntry]) -> Result<[u8], utf8> {
    let mut exports: ArrayList<PeNativeExport> = ArrayList::new(artifact.exports.length())
    let mut export_index: usize = 0
    while export_index < artifact.exports.length() {
        let export_item: NativeX64Export = artifact.exports⁅export_index⁆
        match data_label_offset(artifact.encoded.labels, export_item.label) {
            case Some(offset):
                exports.push(PeNativeExport { name: export_item.name, offset: offset })
            case None:
                return Fail("Native 导出函数缺少标签")
        }
        export_index = export_index + 1
    }
    return emitter_build_pe_image(
        artifact.encoded,
        artifact.imports,
        artifact.rdata,
        artifact.data,
        artifact.rdata_labels,
        artifact.data_labels,
        artifact.text_ptr_fixups,
        native_pe_import_requests(artifact.imports),
        true,
        module_name,
        exports.to_array(),
        0 as u32,
        resources)
}
