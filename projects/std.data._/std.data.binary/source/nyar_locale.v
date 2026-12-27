namespace std.data.binary;

using std.data.binary;
using std.collection.{ArrayList};
using std.types.{Result, Fine, Fail};

# Locale 资源包：通用资源装配格式（所有产出包共享），不依赖任何语言私有类型。
# 布局（全部小端）：
#   8 字节 magic "NYARLOC1"
#   u32 version = 2
#   u32 entry_count
#   u32 checksum（前面全部字节的 32 位 FNV-1a 截断）
#   条目：u32 language_len + language
#         u32 package_len + package
#         u32 key_len + key
#         u32 template_len + template

structure NyarLocaleEntry {
    package_name: utf8
    language: utf8
    key: utf8
    template: utf8
}

# 条目按 language、package、key 字节序确定性排序；解码端拒绝截断、越界与校验和错误。

micro nyar_locale_text_less(left: utf8, right: utf8) -> bool {
    let left_length: usize = left.byte_length()
    let right_length: usize = right.byte_length()
    let mut index: usize = 0
    while index < left_length && index < right_length {
        let left_byte: u8 = left.byte_at(index)
        let right_byte: u8 = right.byte_at(index)
        if left_byte < right_byte {
            return true
        }
        if left_byte > right_byte {
            return false
        }
        index = index + 1
    }
    return left_length < right_length
}

micro nyar_locale_resource_before(left: NyarLocaleEntry, right: NyarLocaleEntry) -> bool {
    if left.language != right.language {
        return nyar_locale_text_less(left.language, right.language)
    }
    if left.package_name != right.package_name {
        return nyar_locale_text_less(left.package_name, right.package_name)
    }
    return nyar_locale_text_less(left.key, right.key)
}

micro nyar_locale_bundle_sorted(resources: [NyarLocaleEntry]) -> [NyarLocaleEntry] {
    let mut sorted: [NyarLocaleEntry] = resources
    let mut index: usize = 1
    while index < sorted.length() {
        let current: NyarLocaleEntry = sorted⁅index⁆
        let mut cursor: i32 = index as i32 - 1
        while cursor >= 0 {
            let previous: NyarLocaleEntry = sorted⁅cursor as usize⁆
            if nyar_locale_resource_before(current, previous) {
                sorted⁅(cursor + 1) as usize⁆ = previous
                cursor = cursor - 1
            }
            else {
                break
            }
        }
        sorted⁅(cursor + 1) as usize⁆ = current
        index = index + 1
    }
    return sorted
}

micro nyar_locale_bundle_push_u32(mut out: ArrayList<u8>, value: u32) -> unit {
    out.push((value & (255 as u32)) as u8)
    out.push(((value >> 8) & (255 as u32)) as u8)
    out.push(((value >> 16) & (255 as u32)) as u8)
    out.push(((value >> 24) & (255 as u32)) as u8)
}

micro nyar_locale_bundle_push_text(mut out: ArrayList<u8>, text: utf8) -> unit {
    let raw: [u8] = text.bytes()
    nyar_locale_bundle_push_u32(out, raw.length() as u32)
    let mut index: usize = 0
    while index < raw.length() {
        out.push(raw⁅index⁆)
        index = index + 1
    }
}

micro nyar_locale_bundle_checksum(bytes: [u8], length: usize) -> u32 {
    let mut hash: u64 = 2166136261 as u64
    let mut index: usize = 0
    while index < length {
        # 校验和槽（16..20）不参与自身校验，编码与解码按同一规则计算。
        if index < 16 || index >= 20 {
            hash = hash ^ (bytes⁅index⁆ as u64)
            hash = hash * (16777619 as u64)
        }
        index = index + 1
    }
    return (hash & (0xFFFFFFFF as u64)) as u32
}

micro nyar_locale_bundle_encode(resources: [NyarLocaleEntry]) -> [u8] {
    let sorted: [NyarLocaleEntry] = nyar_locale_bundle_sorted(resources)
    let mut out: ArrayList<u8> = ArrayList::new(20 + sorted.length() * 32)
    # magic "NYARLOC1"
    out.push(78 as u8)
    out.push(89 as u8)
    out.push(65 as u8)
    out.push(82 as u8)
    out.push(76 as u8)
    out.push(79 as u8)
    out.push(67 as u8)
    out.push(49 as u8)
    nyar_locale_bundle_push_u32(out, 2 as u32)
    nyar_locale_bundle_push_u32(out, sorted.length() as u32)
    # 校验和占位，写入条目后回填。
    nyar_locale_bundle_push_u32(out, 0 as u32)
    let mut index: usize = 0
    while index < sorted.length() {
        let resource: NyarLocaleEntry = sorted⁅index⁆
        nyar_locale_bundle_push_text(out, resource.language)
        nyar_locale_bundle_push_text(out, resource.package_name)
        nyar_locale_bundle_push_text(out, resource.key)
        nyar_locale_bundle_push_text(out, resource.template)
        index = index + 1
    }
    let mut bytes: [u8] = out.to_array()
    let checksum: u32 = nyar_locale_bundle_checksum(bytes, bytes.length())
    bytes⁅16⁆ = (checksum & (255 as u32)) as u8
    bytes⁅17⁆ = ((checksum >> 8) & (255 as u32)) as u8
    bytes⁅18⁆ = ((checksum >> 16) & (255 as u32)) as u8
    bytes⁅19⁆ = ((checksum >> 24) & (255 as u32)) as u8
    return bytes
}

micro nyar_locale_bundle_read_u32(bytes: [u8], offset: usize) -> u32 {
    let b0: u32 = if offset < bytes.length() { bytes⁅offset⁆ as u32 } else { 0 as u32 }
    let b1: u32 = if offset + 1 < bytes.length() { bytes⁅offset + 1⁆ as u32 } else { 0 as u32 }
    let b2: u32 = if offset + 2 < bytes.length() { bytes⁅offset + 2⁆ as u32 } else { 0 as u32 }
    let b3: u32 = if offset + 3 < bytes.length() { bytes⁅offset + 3⁆ as u32 } else { 0 as u32 }
    return b0 | (b1 << 8) | (b2 << 16) | (b3 << 24)
}

micro nyar_locale_bundle_read_text(bytes: [u8], offset: usize) -> utf8 {
    let length: usize = nyar_locale_bundle_read_u32(bytes, offset) as usize
    let start: usize = offset + 4
    let mut chunk: ArrayList<u8> = ArrayList::new(length)
    let mut index: usize = 0
    while index < length && start + index < bytes.length() {
        chunk.push(bytes⁅start + index⁆)
        index = index + 1
    }
    return std.text::Utf8Text::from_bytes_unchecked(chunk.to_array())
}

# 解码资源包；任何结构越界、版本或校验和错误均返回明确失败。
micro nyar_locale_bundle_decode(bytes: [u8]) -> Result<[NyarLocaleEntry], utf8> {
    if bytes.length() < 20 {
        return Fail("locale 资源包过短")
    }
    if bytes⁅0⁆ != 78 || bytes⁅1⁆ != 89 || bytes⁅2⁆ != 65 || bytes⁅3⁆ != 82
        || bytes⁅4⁆ != 76 || bytes⁅5⁆ != 79 || bytes⁅6⁆ != 67 || bytes⁅7⁆ != 49 {
        return Fail("locale 资源包标识不匹配")
    }
    let version: u32 = nyar_locale_bundle_read_u32(bytes, 8)
    if version != 2 as u32 {
        return Fail("locale 资源包版本不受支持")
    }
    let expected: u32 = nyar_locale_bundle_read_u32(bytes, 16)
    let actual: u32 = nyar_locale_bundle_checksum(bytes, bytes.length())
    if expected != actual {
        return Fail("locale 资源包校验和不匹配")
    }
    let count: usize = nyar_locale_bundle_read_u32(bytes, 12) as usize
    let mut resources: ArrayList<NyarLocaleEntry> = ArrayList::new(count)
    let mut offset: usize = 20
    let mut index: usize = 0
    while index < count {
        if offset + 4 > bytes.length() {
            return Fail("locale 资源包条目被截断")
        }
        let language_length: usize = nyar_locale_bundle_read_u32(bytes, offset) as usize
        let language_start: usize = offset + 4
        if language_start + language_length > bytes.length() {
            return Fail("locale 资源包语言字段越界")
        }
        let language: utf8 = nyar_locale_bundle_read_text(bytes, offset)
        offset = language_start + language_length
        if offset + 4 > bytes.length() {
            return Fail("locale 资源包条目被截断")
        }
        let package_length: usize = nyar_locale_bundle_read_u32(bytes, offset) as usize
        let package_start: usize = offset + 4
        if package_start + package_length > bytes.length() {
            return Fail("locale 资源包产出包字段越界")
        }
        let package_name: utf8 = nyar_locale_bundle_read_text(bytes, offset)
        offset = package_start + package_length
        if offset + 4 > bytes.length() {
            return Fail("locale 资源包条目被截断")
        }
        let key_length: usize = nyar_locale_bundle_read_u32(bytes, offset) as usize
        let key_start: usize = offset + 4
        if key_start + key_length > bytes.length() {
            return Fail("locale 资源包键字段越界")
        }
        let key: utf8 = nyar_locale_bundle_read_text(bytes, offset)
        offset = key_start + key_length
        if offset + 4 > bytes.length() {
            return Fail("locale 资源包条目被截断")
        }
        let template_length: usize = nyar_locale_bundle_read_u32(bytes, offset) as usize
        let template_start: usize = offset + 4
        if template_start + template_length > bytes.length() {
            return Fail("locale 资源包模板字段越界")
        }
        let template: utf8 = nyar_locale_bundle_read_text(bytes, offset)
        offset = template_start + template_length
        resources.push(NyarLocaleEntry {
            package_name: package_name,
            language: language,
            key: key,
            template: template
        })
        index = index + 1
    }
    if offset != bytes.length() {
        return Fail("locale 资源包存在未解析尾部")
    }
    return Fine(resources.to_array())
}
