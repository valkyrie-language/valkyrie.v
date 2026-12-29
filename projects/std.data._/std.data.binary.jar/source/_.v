namespace std.data.binary.jar;

using std.collection.{ArrayList};
using std.text.{Utf8Builder};
using std.data.binary.`class`;

# JAR/ZIP 归档：空归档与 stored 条目真实编码（本地头 + 数据 + 中央目录 + EOCD）。
# 不压缩条目仍按 ZIP 结构写入 CRC32/长度，读取与结构化失败见 jar_read_archive。

using std.diagnostic::{Diagnostic, new_span};

# 诊断类型收敛到 `std.diagnostic::Diagnostic`（统一合同，不再各自定义）。
# 旧轨包：诊断码表随错误容许改造补齐，暂以单码占位。

[tag(JarBinaryResultKind)]
unite JarBinaryResult<T> {
    [tag(0)]
    Fine { value: T }
    [tag(1)]
    Fail { error: Diagnostic }
}

micro jar_binary_diagnostic(message: utf8) -> Diagnostic {
    return jar_diagnostic(JarDefect { detail: message }, new_span(0, 0))
}

structure JarEntry {
    path: utf8
    data: [i32]
}

structure JarReadEntry {
    path: utf8
    data: [i32]
    crc32: u32
}

structure JarReadArchive {
    entries: [JarReadEntry]
    diagnostics: [Diagnostic]
}

micro jar_append_u16(out: ArrayList<i32>, value: u32) -> unit {
    out.push((value & 0xFF) as i32)
    out.push(((value >> 8) & 0xFF) as i32)
}

micro jar_append_u32(out: ArrayList<i32>, value: u32) -> unit {
    out.push((value & 0xFF) as i32)
    out.push(((value >> 8) & 0xFF) as i32)
    out.push(((value >> 16) & 0xFF) as i32)
    out.push(((value >> 24) & 0xFF) as i32)
}

micro jar_append_utf8(out: ArrayList<i32>, text: utf8) -> unit {
    let mut index: usize = 0
    while index < text.byte_length() {
        out.push(text.byte_at(index) as i32)
        index = index + 1
    }
}

micro jar_crc32(data: [i32]) -> u32 {
    let mut crc: u32 = 0xFFFFFFFF
    let mut index: usize = 0
    while index < data.length() {
        let byte: u32 = (data⁅index⁆ & 0xFF) as u32
        crc = crc ^ byte
        let mut bit: i32 = 0
        while bit < 8 {
            if (crc & 1) != 0 {
                crc = (crc >> 1) ^ 0xEDB88320
            } else {
                crc = crc >> 1
            }
            bit = bit + 1
        }
        index = index + 1
    }
    return crc ^ 0xFFFFFFFF
}

micro jar_byte_at(data: [i32], index: usize) -> i32 {
    if index >= data.length() {
        return 0
    }
    return data⁅index⁆ & 0xFF
}

micro jar_read_u16(data: [i32], index: usize) -> u32 {
    return (jar_byte_at(data, index) | (jar_byte_at(data, index + 1) << 8)) as u32
}

micro jar_read_u32(data: [i32], index: usize) -> u32 {
    return (jar_byte_at(data, index) | (jar_byte_at(data, index + 1) << 8)
        | (jar_byte_at(data, index + 2) << 16) | (jar_byte_at(data, index + 3) << 24)) as u32
}

micro jar_decode_utf8(data: [i32], start: usize, length: usize) -> utf8 {
    let mut builder: Utf8Builder = Utf8Builder::new(length)
    let mut index: usize = 0
    while index < length {
        builder.append((jar_byte_at(data, start + index) & 0xFF) as u8 as char)
        index = index + 1
    }
    return builder.build()
}

micro jar_encode_entries(entries: [JarEntry]) -> [i32] {
    let mut out: ArrayList<i32> = ArrayList::new(64)
    let mut central: ArrayList<i32> = ArrayList::new(64)
    let mut offsets: ArrayList<u32> = ArrayList::new(entries.length())
    let mut crcs: ArrayList<u32> = ArrayList::new(entries.length())
    let mut index: usize = 0
    while index < entries.length() {
        let entry: JarEntry = entries⁅index⁆
        let name_length: u32 = entry.path.byte_length() as u32
        let crc: u32 = jar_crc32(entry.data)
        let offset: u32 = out.length() as u32
        offsets.push(offset)
        crcs.push(crc)
        jar_append_u32(out, 0x04034b50)
        jar_append_u16(out, 20)
        jar_append_u16(out, 0x0800)
        jar_append_u16(out, 0)
        jar_append_u16(out, 0)
        jar_append_u16(out, 0)
        jar_append_u32(out, crc)
        jar_append_u32(out, entry.data.length() as u32)
        jar_append_u32(out, entry.data.length() as u32)
        jar_append_u16(out, name_length)
        jar_append_u16(out, 0)
        jar_append_utf8(out, entry.path)
        let mut data_index: usize = 0
        while data_index < entry.data.length() {
            out.push(entry.data⁅data_index⁆ & 0xFF)
            data_index = data_index + 1
        }
        index = index + 1
    }
    let cd_offset: u32 = out.length() as u32
    index = 0
    while index < entries.length() {
        let entry: JarEntry = entries⁅index⁆
        jar_append_u32(central, 0x02014b50)
        jar_append_u16(central, 20)
        jar_append_u16(central, 20)
        jar_append_u16(central, 0x0800)
        jar_append_u16(central, 0)
        jar_append_u16(central, 0)
        jar_append_u16(central, 0)
        jar_append_u32(central, crcs⁅index⁆)
        jar_append_u32(central, entry.data.length() as u32)
        jar_append_u32(central, entry.data.length() as u32)
        jar_append_u16(central, entry.path.byte_length() as u32)
        jar_append_u16(central, 0)
        jar_append_u16(central, 0)
        jar_append_u16(central, 0)
        jar_append_u16(central, 0)
        jar_append_u32(central, 0)
        jar_append_u32(central, offsets⁅index⁆)
        jar_append_utf8(central, entry.path)
        index = index + 1
    }
    let cd_size: u32 = central.length() as u32
    let mut cd_index: usize = 0
    while cd_index < central.length() {
        out.push(central⁅cd_index⁆)
        cd_index = cd_index + 1
    }
    jar_append_u32(out, 0x06054b50)
    jar_append_u16(out, 0)
    jar_append_u16(out, 0)
    jar_append_u16(out, entries.length() as u32)
    jar_append_u16(out, entries.length() as u32)
    jar_append_u32(out, cd_size)
    jar_append_u32(out, cd_offset)
    jar_append_u16(out, 0)
    return out.to_array()
}

micro jar_read_archive(bytes: [i32]) -> JarReadArchive {
    let mut entries: ArrayList<JarReadEntry> = ArrayList::new(0)
    let mut diagnostics: ArrayList<Diagnostic> = ArrayList::new(0)
    let mut eocd: i32 = -1
    let mut probe: usize = bytes.length()
    while probe >= 4 {
        probe = probe - 1
        if jar_read_u32(bytes, probe) == 0x06054b50 {
            eocd = probe as i32
            break
        }
    }
    if eocd < 0 {
        diagnostics.push(jar_binary_diagnostic("ZIP end of central directory not found"))
        return JarReadArchive { entries: entries.to_array(), diagnostics: diagnostics.to_array() }
    }
    let eocd_at: usize = eocd as usize
    let total: u32 = jar_read_u16(bytes, eocd_at + 10)
    let cd_offset: u32 = jar_read_u32(bytes, eocd_at + 16)
    let mut cursor: usize = cd_offset as usize
    let mut index: u32 = 0
    while index < total {
        if cursor + 46 > bytes.length() || jar_read_u32(bytes, cursor) != 0x02014b50 {
            diagnostics.push(jar_binary_diagnostic("ZIP central directory entry is malformed"))
            return JarReadArchive { entries: entries.to_array(), diagnostics: diagnostics.to_array() }
        }
        let method: u32 = jar_read_u16(bytes, cursor + 10)
        let expected_crc: u32 = jar_read_u32(bytes, cursor + 16)
        let compressed_size: u32 = jar_read_u32(bytes, cursor + 20)
        let name_length: u32 = jar_read_u16(bytes, cursor + 28)
        let extra_length: u32 = jar_read_u16(bytes, cursor + 30)
        let comment_length: u32 = jar_read_u16(bytes, cursor + 32)
        let local_offset: u32 = jar_read_u32(bytes, cursor + 42)
        let path: utf8 = jar_decode_utf8(bytes, cursor + 46, name_length as usize)
        if method != 0 {
            diagnostics.push(jar_binary_diagnostic("only stored ZIP entries are supported"))
            return JarReadArchive { entries: entries.to_array(), diagnostics: diagnostics.to_array() }
        }
        let local: usize = local_offset as usize
        if local + 30 > bytes.length() || jar_read_u32(bytes, local) != 0x04034b50 {
            diagnostics.push(jar_binary_diagnostic("ZIP local file header is malformed"))
            return JarReadArchive { entries: entries.to_array(), diagnostics: diagnostics.to_array() }
        }
        let local_name_length: u32 = jar_read_u16(bytes, local + 26)
        let local_extra_length: u32 = jar_read_u16(bytes, local + 28)
        let data_start: usize = local + 30 + local_name_length as usize + local_extra_length as usize
        let data_stop: usize = data_start + compressed_size as usize
        if data_stop > bytes.length() {
            diagnostics.push(jar_binary_diagnostic("ZIP entry data extends past end of archive"))
            return JarReadArchive { entries: entries.to_array(), diagnostics: diagnostics.to_array() }
        }
        let mut payload: ArrayList<i32> = ArrayList::new(compressed_size as usize)
        let mut data_index: usize = data_start
        while data_index < data_stop {
            payload.push(bytes⁅data_index⁆ & 0xFF)
            data_index = data_index + 1
        }
        let data: [i32] = payload.to_array()
        let actual_crc: u32 = jar_crc32(data)
        if actual_crc != expected_crc {
            diagnostics.push(jar_binary_diagnostic("ZIP entry CRC32 mismatch"))
            return JarReadArchive { entries: entries.to_array(), diagnostics: diagnostics.to_array() }
        }
        entries.push(JarReadEntry { path: path, data: data, crc32: actual_crc })
        cursor = cursor + 46 + name_length as usize + extra_length as usize + comment_length as usize
        index = index + 1
    }
    return JarReadArchive { entries: entries.to_array(), diagnostics: diagnostics.to_array() }
}

micro jar_encode_empty() -> [i32] {
    let empty: [JarEntry] = []
    return jar_encode_entries(empty)
}
