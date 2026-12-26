namespace std.data.binary.pe;

using std.data.binary.pe;

using std.collection::{ArrayList, ArrayStorage};
using std.types::{Result};

# 原生 PE32+ 镜像布局与写出：`.text` → `.rdata` → `.idata` → `.edata`。
# 只拥有容器布局、导入表/导出目录构造与 RVA 回填；指令编码与 MIR 降低由上层拥有。

structure PeSectionPlacement {
    rva: u32
    virtual_size: u32
    raw_size: u32
    raw_ptr: u32
    next_rva: u32
    next_raw_ptr: u32
}

structure PeNativeLayout {
    text: PeSectionPlacement
    has_rdata: bool
    rdata: PeSectionPlacement
    has_data: bool
    data: PeSectionPlacement
    has_idata: bool
    idata: PeSectionPlacement
    has_edata: bool
    edata: PeSectionPlacement
    has_rsrc: bool
    rsrc: PeSectionPlacement
    size_of_headers: u32
    file_size: u32
    size_of_image: u32
    section_count: u16
    size_of_initialized_data: u32
}

structure PeNativeImportRequest {
    dll: utf8
    function: utf8
}

structure PeNativeImport {
    dll: utf8
    functions: [utf8]
}

structure PeNativeImportTable {
    bytes: [u8]
    imports: [PeNativeImport]
    slot_dlls: [utf8]
    slot_functions: [utf8]
    slot_offsets: [u32]
}

structure PeNativeExport {
    name: utf8
    offset: u32
}

structure PeRel32Fixup {
    field: u32
    target: u32
}

structure PeNativeImage {
    text: [u8]
    rdata: [u8]
    # 可写零初始化数据节：承载运行时堆句柄、根帧计数等可变全局状态。
    data: [u8]
    # 已装配的只读资源节（.rsrc）。
    rsrc: [u8]
    idata: [u8]
    imports: [PeNativeImport]
    exports: [PeNativeExport]
    text_rel32_fixups: [PeRel32Fixup]
    is_dll: bool
    entry_point: u32
    module_name: utf8
}

micro pe_native_align_up(value: u32, alignment: u32) -> u32 {
    if alignment == 0 {
        return value
    }
    let remainder: u32 = value % alignment
    if remainder == 0 {
        return value
    }
    return value + (alignment - remainder)
}

micro pe_native_place_section(rva: u32, raw_ptr: u32, content_len: u32) -> PeSectionPlacement {
    let virtual_size: u32 = content_len
    let raw_size: u32 = pe_native_align_up(content_len, 0x200 as u32)
    let step: u32 = if content_len == 0 { 1 as u32 } else { content_len }
    let next_rva: u32 = rva + pe_native_align_up(step, 0x1000 as u32)
    let next_raw_ptr: u32 = raw_ptr + raw_size
    return PeSectionPlacement {
        rva: rva,
        virtual_size: virtual_size,
        raw_size: raw_size,
        raw_ptr: raw_ptr,
        next_rva: next_rva,
        next_raw_ptr: next_raw_ptr
    }
}

micro pe_native_layout_compute(text_len: u32, rdata_len: u32, data_len: u32, idata_len: u32, edata_len: u32, rsrc_len: u32) -> PeNativeLayout {
    let has_rdata: bool = rdata_len > 0
    let has_data: bool = data_len > 0
    let has_idata: bool = idata_len > 0
    let has_edata: bool = edata_len > 0
    let has_rsrc: bool = rsrc_len > 0
    let mut section_count: u32 = 1
    if has_rdata {
        section_count = section_count + 1
    }
    if has_data {
        section_count = section_count + 1
    }
    if has_idata {
        section_count = section_count + 1
    }
    if has_edata {
        section_count = section_count + 1
    }
    if has_rsrc {
        section_count = section_count + 1
    }
    let headers_size: u32 = 64 + 4 + 20 + 240 + section_count * 40
    let size_of_headers: u32 = pe_native_align_up(headers_size, 0x200 as u32)
    let text: PeSectionPlacement = pe_native_place_section(0x1000 as u32, size_of_headers, text_len)
    let mut next_rva: u32 = text.next_rva
    let mut next_raw_ptr: u32 = text.next_raw_ptr
    let mut size_of_initialized_data: u32 = 0
    let mut rdata: PeSectionPlacement = pe_native_place_section(next_rva, next_raw_ptr, 0 as u32)
    if has_rdata {
        rdata = pe_native_place_section(next_rva, next_raw_ptr, rdata_len)
        next_rva = rdata.next_rva
        next_raw_ptr = rdata.next_raw_ptr
        size_of_initialized_data = size_of_initialized_data + rdata.raw_size
    }
    let mut data: PeSectionPlacement = pe_native_place_section(next_rva, next_raw_ptr, 0 as u32)
    if has_data {
        data = pe_native_place_section(next_rva, next_raw_ptr, data_len)
        next_rva = data.next_rva
        next_raw_ptr = data.next_raw_ptr
        size_of_initialized_data = size_of_initialized_data + data.raw_size
    }
    let mut idata: PeSectionPlacement = pe_native_place_section(next_rva, next_raw_ptr, 0 as u32)
    if has_idata {
        idata = pe_native_place_section(next_rva, next_raw_ptr, idata_len)
        next_rva = idata.next_rva
        next_raw_ptr = idata.next_raw_ptr
        size_of_initialized_data = size_of_initialized_data + idata.raw_size
    }
    let mut edata: PeSectionPlacement = pe_native_place_section(next_rva, next_raw_ptr, 0 as u32)
    if has_edata {
        edata = pe_native_place_section(next_rva, next_raw_ptr, edata_len)
        next_rva = edata.next_rva
        next_raw_ptr = edata.next_raw_ptr
        size_of_initialized_data = size_of_initialized_data + edata.raw_size
    }
    let mut rsrc: PeSectionPlacement = pe_native_place_section(next_rva, next_raw_ptr, 0 as u32)
    if has_rsrc {
        rsrc = pe_native_place_section(next_rva, next_raw_ptr, rsrc_len)
        next_rva = rsrc.next_rva
        next_raw_ptr = rsrc.next_raw_ptr
        size_of_initialized_data = size_of_initialized_data + rsrc.raw_size
    }
    return PeNativeLayout {
        text: text,
        has_rdata: has_rdata,
        rdata: rdata,
        has_data: has_data,
        data: data,
        has_idata: has_idata,
        idata: idata,
        has_edata: has_edata,
        edata: edata,
        has_rsrc: has_rsrc,
        rsrc: rsrc,
        size_of_headers: size_of_headers,
        file_size: next_raw_ptr,
        size_of_image: next_rva,
        section_count: section_count as u16,
        size_of_initialized_data: size_of_initialized_data
    }
}

micro pe_native_group_imports(order: [PeNativeImportRequest]) -> [PeNativeImport] {
    let mut grouped: ArrayList<PeNativeImport> = ArrayList::new(0)
    let mut index: usize = 0
    while index < order.length() {
        let request: PeNativeImportRequest = order⁅index⁆
        let mut found: i32 = -1
        let mut scan: usize = 0
        while scan < grouped.length() {
            if grouped⁅scan⁆.dll == request.dll {
                found = scan as i32
                break
            }
            scan = scan + 1
        }
        if found < 0 {
            let mut first_functions: ArrayList<utf8> = ArrayList::new(1)
            first_functions.push(request.function)
            grouped.push(PeNativeImport {
                dll: request.dll,
                functions: first_functions.to_array()
            })
        } else {
            let existing: PeNativeImport = grouped⁅found as usize⁆
            let mut functions: ArrayList<utf8> = ArrayList::new(existing.functions.length() + 1)
            let mut function_index: usize = 0
            while function_index < existing.functions.length() {
                functions.push(existing.functions⁅function_index⁆)
                function_index = function_index + 1
            }
            functions.push(request.function)
            grouped⁅found as usize⁆ = PeNativeImport {
                dll: existing.dll,
                functions: functions.to_array()
            }
        }
        index = index + 1
    }
    return grouped.to_array()
}

# 按 `(dll, function)` 首次出现顺序构造 `.idata` 原始字节与 IAT 槽偏移。
micro pe_native_build_import_table(order: [PeNativeImportRequest]) -> PeNativeImportTable {
    let imports: [PeNativeImport] = pe_native_group_imports(order)
    let module_count: usize = imports.length()
    let mut slot_dlls: [utf8] = []
    let mut slot_functions: [utf8] = []
    let mut slot_offsets: [u32] = []
    if module_count == 0 {
        return PeNativeImportTable {
            bytes: [],
            imports: imports,
            slot_dlls: slot_dlls,
            slot_functions: slot_functions,
            slot_offsets: slot_offsets
        }
    }
    let mut writer: PeByteWriter = pe_byte_writer()
    let mut descriptor_index: usize = 0
    while descriptor_index < module_count + 1 {
        writer.push_u32_le(0 as u32)
        writer.push_u32_le(0 as u32)
        writer.push_u32_le(0 as u32)
        writer.push_u32_le(0 as u32)
        writer.push_u32_le(0 as u32)
        descriptor_index = descriptor_index + 1
    }
    let mut dll_name_offsets: ArrayList<u32> = ArrayList::new(module_count)
    let mut hint_name_offsets: ArrayList<u32> = ArrayList::new(0)
    let mut module_index: usize = 0
    while module_index < module_count {
        let module: PeNativeImport = imports⁅module_index⁆
        dll_name_offsets.push(writer.position() as u32)
        pe_write_nul_string(writer, module.dll)
        if writer.position() % 2 != 0 {
            writer.push_u8(0 as u8)
        }
        let mut function_index: usize = 0
        while function_index < module.functions.length() {
            hint_name_offsets.push(writer.position() as u32)
            writer.push_u16_le(0 as u16)
            pe_write_nul_string(writer, module.functions⁅function_index⁆)
            if writer.position() % 2 != 0 {
                writer.push_u8(0 as u8)
            }
            function_index = function_index + 1
        }
        module_index = module_index + 1
    }
    let mut ilt_offsets: ArrayList<u32> = ArrayList::new(module_count)
    let mut iat_offsets: ArrayList<u32> = ArrayList::new(module_count)
    let mut hint_cursor: usize = 0
    module_index = 0
    while module_index < module_count {
        let module: PeNativeImport = imports⁅module_index⁆
        ilt_offsets.push(writer.position() as u32)
        let mut function_index: usize = 0
        while function_index < module.functions.length() {
            writer.push_u64_le(hint_name_offsets⁅hint_cursor⁆ as u64)
            hint_cursor = hint_cursor + 1
            function_index = function_index + 1
        }
        writer.push_u64_le(0 as u64)
        module_index = module_index + 1
    }
    let mut slot_dll_list: ArrayList<utf8> = ArrayList::new(0)
    let mut slot_function_list: ArrayList<utf8> = ArrayList::new(0)
    let mut slot_offset_list: ArrayList<u32> = ArrayList::new(0)
    hint_cursor = 0
    module_index = 0
    while module_index < module_count {
        let module: PeNativeImport = imports⁅module_index⁆
        iat_offsets.push(writer.position() as u32)
        let mut function_index: usize = 0
        while function_index < module.functions.length() {
            let hint: u32 = hint_name_offsets⁅hint_cursor⁆
            slot_dll_list.push(module.dll)
            slot_function_list.push(module.functions⁅function_index⁆)
            slot_offset_list.push(writer.position() as u32)
            writer.push_u64_le(hint as u64)
            hint_cursor = hint_cursor + 1
            function_index = function_index + 1
        }
        writer.push_u64_le(0 as u64)
        module_index = module_index + 1
    }
    module_index = 0
    while module_index < module_count {
        let base: usize = module_index * 20
        writer.patch_u32_le(base, ilt_offsets⁅module_index⁆)
        writer.patch_u32_le(base + 12, dll_name_offsets⁅module_index⁆)
        writer.patch_u32_le(base + 16, iat_offsets⁅module_index⁆)
        module_index = module_index + 1
    }
    return PeNativeImportTable {
        bytes: writer.finish(),
        imports: imports,
        slot_dlls: slot_dll_list.to_array(),
        slot_functions: slot_function_list.to_array(),
        slot_offsets: slot_offset_list.to_array()
    }
}

micro pe_native_compare_text(left: utf8, right: utf8) -> i32 {
    let a: [u8] = left.bytes()
    let b: [u8] = right.bytes()
    let limit: usize = if a.length() < b.length() { a.length() } else { b.length() }
    let mut index: usize = 0
    while index < limit {
        if a⁅index⁆ < b⁅index⁆ {
            return -1
        }
        if a⁅index⁆ > b⁅index⁆ {
            return 1
        }
        index = index + 1
    }
    if a.length() < b.length() {
        return -1
    }
    if a.length() > b.length() {
        return 1
    }
    return 0
}

micro pe_native_sort_exports(exports: [PeNativeExport]) -> [PeNativeExport] {
    let mut sorted: [PeNativeExport] = exports
    let mut index: usize = 1
    while index < sorted.length() {
        let current: PeNativeExport = sorted⁅index⁆
        let mut cursor: usize = index
        while cursor > 0 && pe_native_compare_text(sorted⁅cursor - 1⁆.name, current.name) > 0 {
            sorted⁅cursor⁆ = sorted⁅cursor - 1⁆
            cursor = cursor - 1
        }
        sorted⁅cursor⁆ = current
        index = index + 1
    }
    return sorted
}

# 构造 `.edata` 导出目录（段内 RVA 仍是相对偏移，由写出器加 `.edata` RVA）。
micro pe_native_build_export_directory(module_name: utf8, exports: [PeNativeExport]) -> [u8] {
    let mut writer: PeByteWriter = pe_byte_writer()
    let count: usize = exports.length()
    if count == 0 {
        return writer.finish()
    }
    let sorted: [PeNativeExport] = pe_native_sort_exports(exports)
    let functions_offset: usize = 40
    let names_offset: usize = functions_offset + count * 4
    let ordinals_offset: usize = names_offset + count * 4
    let strings_offset: usize = ordinals_offset + count * 2
    let mut strings_writer: PeByteWriter = pe_byte_writer()
    pe_write_nul_string(strings_writer, module_name)
    let mut name_offsets: ArrayList<u32> = ArrayList::new(count)
    let mut index: usize = 0
    while index < count {
        name_offsets.push(strings_writer.position() as u32)
        pe_write_nul_string(strings_writer, sorted⁅index⁆.name)
        index = index + 1
    }
    let strings: [u8] = strings_writer.finish()
    writer.push_u32_le(0 as u32)
    writer.push_u32_le(0 as u32)
    writer.push_u16_le(0 as u16)
    writer.push_u16_le(0 as u16)
    writer.push_u32_le(strings_offset as u32)
    writer.push_u32_le(1 as u32)
    writer.push_u32_le(count as u32)
    writer.push_u32_le(count as u32)
    writer.push_u32_le(functions_offset as u32)
    writer.push_u32_le(names_offset as u32)
    writer.push_u32_le(ordinals_offset as u32)
    index = 0
    while index < count {
        writer.push_u32_le(sorted⁅index⁆.offset)
        index = index + 1
    }
    index = 0
    while index < count {
        writer.push_u32_le((strings_offset as u32) + name_offsets⁅index⁆)
        index = index + 1
    }
    index = 0
    while index < count {
        writer.push_u16_le(index as u16)
        index = index + 1
    }
    writer.push_bytes(strings)
    return writer.finish()
}

micro pe_native_patch_edata_rvas(mut writer: PeByteWriter, edata_rva: u32, text_rva: u32, export_count: usize) -> unit {
    let value12: u32 = writer.read_u32_le(12)
    writer.patch_u32_le(12, edata_rva + value12)
    let value28: u32 = writer.read_u32_le(28)
    writer.patch_u32_le(28, edata_rva + value28)
    let value32: u32 = writer.read_u32_le(32)
    writer.patch_u32_le(32, edata_rva + value32)
    let value36: u32 = writer.read_u32_le(36)
    writer.patch_u32_le(36, edata_rva + value36)
    let mut index: usize = 0
    while index < export_count {
        let function_offset: usize = 40 + index * 4
        let function_rva: u32 = writer.read_u32_le(function_offset)
        writer.patch_u32_le(function_offset, text_rva + function_rva)
        let name_offset: usize = 40 + export_count * 4 + index * 4
        let name_rva: u32 = writer.read_u32_le(name_offset)
        writer.patch_u32_le(name_offset, edata_rva + name_rva)
        index = index + 1
    }
}

micro pe_native_patch_idata_rvas(mut writer: PeByteWriter, idata_rva: u32, import_count: usize) -> unit {
    let mut thunk_starts: ArrayList<usize> = ArrayList::new(import_count * 2)
    let mut index: usize = 0
    while index < import_count {
        let base: usize = index * 20
        let ilt: u32 = writer.read_u32_le(base)
        let name: u32 = writer.read_u32_le(base + 12)
        let iat: u32 = writer.read_u32_le(base + 16)
        thunk_starts.push(ilt as usize)
        thunk_starts.push(iat as usize)
        writer.patch_u32_le(base, idata_rva + ilt)
        writer.patch_u32_le(base + 12, idata_rva + name)
        writer.patch_u32_le(base + 16, idata_rva + iat)
        index = index + 1
    }
    let mut thunk_index: usize = 0
    while thunk_index < thunk_starts.length() {
        let mut cursor: usize = thunk_starts⁅thunk_index⁆
        while cursor + 8 <= writer.position() {
            let value: u64 = writer.read_u64_le(cursor)
            if value == 0 {
                break
            }
            writer.patch_u64_le(cursor, (idata_rva as u64) + value)
            cursor = cursor + 8
        }
        thunk_index = thunk_index + 1
    }
}

micro pe_native_write_headers(
    mut writer: PeByteWriter,
    layout: PeNativeLayout,
    image: PeNativeImage,
    entry_rva: u32,
    import_directory_rva: u32,
    import_directory_size: u32,
    export_directory_rva: u32,
    export_directory_size: u32,
    resource_directory_rva: u32,
    resource_directory_size: u32
) -> unit {
    writer.push_u8(77 as u8)
    writer.push_u8(90 as u8)
    let mut dos_index: usize = 2
    while dos_index < 0x3C {
        writer.push_u8(0 as u8)
        dos_index = dos_index + 1
    }
    writer.push_u32_le(0x40 as u32)
    writer.push_u32_le(0x00004550 as u32)
    writer.push_u16_le(0x8664 as u16)
    writer.push_u16_le(layout.section_count)
    writer.push_u32_le(0 as u32)
    writer.push_u32_le(0 as u32)
    writer.push_u32_le(0 as u32)
    writer.push_u16_le(240 as u16)
    if image.is_dll {
        writer.push_u16_le(0x2022 as u16)
    } else {
        writer.push_u16_le(0x0023 as u16)
    }

    writer.push_u16_le(0x20B as u16)
    writer.push_u8(14 as u8)
    writer.push_u8(0 as u8)
    writer.push_u32_le(layout.text.raw_size)
    writer.push_u32_le(layout.size_of_initialized_data)
    writer.push_u32_le(0 as u32)
    writer.push_u32_le(entry_rva)
    writer.push_u32_le(layout.text.rva)
    writer.push_u64_le(0x180000000 as u64)
    writer.push_u32_le(0x1000 as u32)
    writer.push_u32_le(0x200 as u32)
    writer.push_u16_le(6 as u16)
    writer.push_u16_le(0 as u16)
    writer.push_u16_le(0 as u16)
    writer.push_u16_le(0 as u16)
    writer.push_u16_le(6 as u16)
    writer.push_u16_le(0 as u16)
    writer.push_u32_le(0 as u32)
    writer.push_u32_le(layout.size_of_image)
    writer.push_u32_le(layout.size_of_headers)
    writer.push_u32_le(0 as u32)
    writer.push_u16_le(3 as u16)
    writer.push_u16_le(0x0100 as u16)
    writer.push_u64_le(0x100000 as u64)
    writer.push_u64_le(0x1000 as u64)
    writer.push_u64_le(0x100000 as u64)
    writer.push_u64_le(0x1000 as u64)
    writer.push_u32_le(0 as u32)
    writer.push_u32_le(16 as u32)

    writer.push_u32_le(export_directory_rva)
    writer.push_u32_le(export_directory_size)
    writer.push_u32_le(import_directory_rva)
    writer.push_u32_le(import_directory_size)
    writer.push_u32_le(resource_directory_rva)
    writer.push_u32_le(resource_directory_size)
    let mut directory_index: usize = 3
    while directory_index < 16 {
        writer.push_u32_le(0 as u32)
        writer.push_u32_le(0 as u32)
        directory_index = directory_index + 1
    }

    pe_write_section_header(
        writer,
        ".text",
        layout.text.virtual_size,
        layout.text.rva,
        layout.text.raw_size,
        layout.text.raw_ptr,
        0x60000020 as u32
    )
    if layout.has_rdata {
        pe_write_section_header(
            writer,
            ".rdata",
            layout.rdata.virtual_size,
            layout.rdata.rva,
            layout.rdata.raw_size,
            layout.rdata.raw_ptr,
            0x40000040 as u32
        )
    }
    if layout.has_data {
        pe_write_section_header(
            writer,
            ".data",
            layout.data.virtual_size,
            layout.data.rva,
            layout.data.raw_size,
            layout.data.raw_ptr,
            0xC0000040 as u32
        )
    }
    if layout.has_idata {
        pe_write_section_header(
            writer,
            ".idata",
            layout.idata.virtual_size,
            layout.idata.rva,
            layout.idata.raw_size,
            layout.idata.raw_ptr,
            0xC0000040 as u32
        )
    }
    if layout.has_edata {
        pe_write_section_header(
            writer,
            ".edata",
            layout.edata.virtual_size,
            layout.edata.rva,
            layout.edata.raw_size,
            layout.edata.raw_ptr,
            0x40000040 as u32
        )
    }
    if layout.has_rsrc {
        pe_write_section_header(
            writer,
            ".rsrc",
            layout.rsrc.virtual_size,
            layout.rsrc.rva,
            layout.rsrc.raw_size,
            layout.rsrc.raw_ptr,
            0x40000040 as u32
        )
    }
}

# Place each already encoded section at its frozen file position; fill only alignment bytes.
private micro pe_initialize_file_padding(mut output: ArrayStorage<u8>, end: usize) -> unit {
    while output.initialized() < end {
        output.initialize(0 as u8)
    }
}

private micro pe_initialize_file_section(mut output: ArrayStorage<u8>, section: PeSectionPlacement, bytes: [u8]) -> unit {
    pe_initialize_file_padding(output, section.raw_ptr as usize)
    output.initialize_array(bytes)
}

# 写出 PE32+ 可执行文件或 DLL：回填导入/导出 RVA 与 `.text` 的 rel32 修复项。
micro pe_write_native_image(image: PeNativeImage) -> Result<[u8], utf8> {
    if image.text.length() == 0 {
        return Fail(".text 节不能为空")
    }
    let text_len: u32 = image.text.length() as u32
    let rdata_len: u32 = image.rdata.length() as u32
    let data_len: u32 = image.data.length() as u32
    let idata_len: u32 = image.idata.length() as u32
    let edata: [u8] = pe_native_build_export_directory(image.module_name, image.exports)
    let edata_len: u32 = edata.length() as u32
    let rsrc_len: u32 = image.rsrc.length() as u32
    let layout: PeNativeLayout = pe_native_layout_compute(text_len, rdata_len, data_len, idata_len, edata_len, rsrc_len)

    let mut idata_writer: PeByteWriter = pe_byte_writer()
    idata_writer.push_bytes(image.idata)
    if layout.has_idata && image.imports.length() > 0 {
        pe_native_patch_idata_rvas(idata_writer, layout.idata.rva, image.imports.length())
    }
    let idata: [u8] = idata_writer.finish()

    let mut edata_writer: PeByteWriter = pe_byte_writer()
    edata_writer.push_bytes(edata)
    if layout.has_edata && image.exports.length() > 0 {
        pe_native_patch_edata_rvas(edata_writer, layout.edata.rva, layout.text.rva, image.exports.length())
    }
    let patched_edata: [u8] = edata_writer.finish()

    # The linker can supply already relocated text. Borrow it until the final image copy.
    let text: [u8] = if image.text_rel32_fixups.length() == 0 {
        image.text
    }
    else {
        let mut text_writer: PeByteWriter = pe_byte_writer()
        text_writer.push_bytes(image.text)
        let min_disp: i64 = 0 - 2147483647 - 1
        let max_disp: i64 = 2147483647
        let mut fixup_index: usize = 0
        while fixup_index < image.text_rel32_fixups.length() {
            let fixup: PeRel32Fixup = image.text_rel32_fixups⁅fixup_index⁆
            let field: usize = fixup.field as usize
            if field + 4 > text_writer.position() {
                return Fail("导入修复项字段越界")
            }
            if !layout.has_idata {
                return Fail("导入修复项缺少 .idata")
            }
            let displacement: i64 = (layout.idata.rva as i64 + fixup.target as i64)
                - (layout.text.rva as i64 + field as i64 + 4)
            if displacement < min_disp || displacement > max_disp {
                return Fail("导入修复项 rel32 越界")
            }
            text_writer.patch_u32_le(field, (displacement as i32) as u32)
            fixup_index = fixup_index + 1
        }
        text_writer.finish()
    }

    let entry_rva: u32 = if image.is_dll { 0 as u32 } else { layout.text.rva + image.entry_point }
    let import_directory_rva: u32 = if layout.has_idata { layout.idata.rva } else { 0 as u32 }
    let import_directory_size: u32 = if image.imports.length() == 0 {
        0 as u32
    } else {
        ((image.imports.length() + 1) * 20) as u32
    }
    let export_directory_rva: u32 = if layout.has_edata { layout.edata.rva } else { 0 as u32 }
    let export_directory_size: u32 = if image.exports.length() == 0 { 0 as u32 } else { 40 as u32 }
    let resource_directory_rva: u32 = if layout.has_rsrc { layout.rsrc.rva } else { 0 as u32 }
    let resource_directory_size: u32 = if layout.has_rsrc { layout.rsrc.virtual_size } else { 0 as u32 }

    let mut writer: PeByteWriter = pe_byte_writer()
    pe_native_write_headers(
        writer,
        layout,
        image,
        entry_rva,
        import_directory_rva,
        import_directory_size,
        export_directory_rva,
        export_directory_size,
        resource_directory_rva,
        resource_directory_size
    )
    let mut output: ArrayStorage<u8> = ArrayStorage::with_capacity(layout.file_size as usize)
    output.initialize_array(writer.finish())
    pe_initialize_file_section(output, layout.text, text)
    if layout.has_rdata {
        pe_initialize_file_section(output, layout.rdata, image.rdata)
    }
    if layout.has_data {
        pe_initialize_file_section(output, layout.data, image.data)
    }
    if layout.has_idata {
        pe_initialize_file_section(output, layout.idata, idata)
    }
    if layout.has_edata {
        pe_initialize_file_section(output, layout.edata, patched_edata)
    }
    if layout.has_rsrc {
        pe_initialize_file_section(output, layout.rsrc, image.rsrc)
    }
    pe_initialize_file_padding(output, layout.file_size as usize)
    let bytes: [u8] = output.finalize()
    return Fine(bytes)
}
