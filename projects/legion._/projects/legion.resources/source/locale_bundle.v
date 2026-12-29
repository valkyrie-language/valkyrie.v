namespace legion.resources;

using legion.resources;

using std.data.binary;
using std.data.{DataOutcome, data_outcome_value_or};
using std.collection.{ArrayList};
using std.types.{Result, Fine, Fail, Option, Some, None};

# bundle 标识与版本：本包自身的线格式常量，不属于通用二进制底座。
private micro locale_bundle_magic() -> [u8] {
    return [
        78 as u8, 89 as u8, 65 as u8, 82 as u8,
        76 as u8, 79 as u8, 67 as u8, 49 as u8
    ]
}

private micro locale_bundle_version() -> u32 {
    return 2 as u32
}

private micro locale_bundle_text_less(left: utf8, right: utf8) -> bool {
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

private micro locale_bundle_entry_before(left: LocaleBundleEntry, right: LocaleBundleEntry) -> bool {
    if left.language != right.language {
        return locale_bundle_text_less(left.language, right.language)
    }
    if left.package_name != right.package_name {
        return locale_bundle_text_less(left.package_name, right.package_name)
    }
    return locale_bundle_text_less(left.key, right.key)
}

private micro locale_bundle_sorted(resources: [LocaleBundleEntry]) -> [LocaleBundleEntry] {
    let mut sorted: [LocaleBundleEntry] = resources
    let mut index: usize = 1
    while index < sorted.length() {
        let current: LocaleBundleEntry = sorted⁅index⁆
        let mut cursor: i32 = index as i32 - 1
        while cursor >= 0 {
            let previous: LocaleBundleEntry = sorted⁅cursor as usize⁆
            if locale_bundle_entry_before(current, previous) {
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

# FNV-1a 截断校验和；校验和槽（16..20）不参与自身校验，编码与解码按同一规则计算。
private micro locale_bundle_checksum(bytes: [u8], length: usize) -> u32 {
    let mut hash: u64 = 2166136261 as u64
    let mut index: usize = 0
    while index < length {
        if index < 16 || index >= 20 {
            hash = hash ^ (bytes⁅index⁆ as u64)
            hash = hash * (16777619 as u64)
        }
        index = index + 1
    }
    return (hash & (0xFFFFFFFF as u64)) as u32
}

private micro locale_bundle_write_text(mut writer: DataByteWriter, text: utf8) -> unit {
    let raw: [u8] = text.bytes()
    let _: DataOutcome<usize> = writer.write_u32(raw.length() as u32, Little)
    let _: DataOutcome<usize> = writer.write_bytes(raw)
}

# 编码：先排序，再经通用写出层写入；校验和槽预留为定宽回填槽，全部条目写完后回填。
micro locale_bundle_encode(entries: [LocaleBundleEntry]) -> [u8] {
    let sorted: [LocaleBundleEntry] = locale_bundle_sorted(entries)
    let mut writer: DataByteWriter = data_byte_writer(0)
    let _: DataOutcome<usize> = writer.write_bytes(locale_bundle_magic())
    let _: DataOutcome<usize> = writer.write_u32(locale_bundle_version(), Little)
    let _: DataOutcome<usize> = writer.write_u32(sorted.length() as u32, Little)
    let checksum_voucher: Option<DataPatchVoucher> = match writer.reserve_patch_in(0, 0, 4, Little) {
        case Fine(voucher): Some(voucher)
        case Partial(voucher, _): Some(voucher)
        case Failed(_): None
    }
    let mut index: usize = 0
    while index < sorted.length() {
        let entry: LocaleBundleEntry = sorted⁅index⁆
        locale_bundle_write_text(writer, entry.language)
        locale_bundle_write_text(writer, entry.package_name)
        locale_bundle_write_text(writer, entry.key)
        locale_bundle_write_text(writer, entry.template)
        index = index + 1
    }
    let provisional: [u8] = writer.snapshot()
    let checksum: u32 = locale_bundle_checksum(provisional, provisional.length())
    match checksum_voucher {
        case Some(voucher):
            let _: DataOutcome<usize> = writer.patch_voucher_u32(voucher, checksum, Little)
        case None:
            ()
    }
    return data_outcome_value_or(writer.finish(), provisional)
}

private micro locale_bundle_read_text(mut cursor: DataByteCursor) -> Result<utf8, utf8> {
    match read_length_prefixed_view(cursor, Little) {
        case Fine(view):
            let mut chunk: ArrayList<u8> = ArrayList::new(view.length)
            let mut index: usize = 0
            while index < view.length {
                chunk.push(view.bytes⁅view.base + index⁆)
                index = index + 1
            }
            return Fine(std::text::Utf8Text::from_bytes_unchecked(chunk.to_array()))
        case Partial(view, _):
            let mut chunk: ArrayList<u8> = ArrayList::new(view.length)
            let mut index: usize = 0
            while index < view.length {
                chunk.push(view.bytes⁅view.base + index⁆)
                index = index + 1
            }
            return Fine(std::text::Utf8Text::from_bytes_unchecked(chunk.to_array()))
        case Failed(_):
            return Fail("locale bundle text field truncated")
    }
}

# 解码资源包；结构越界、版本不符、校验和不符或尾部未解析均结构化失败。
micro locale_bundle_decode(bytes: [u8]) -> Result<[LocaleBundleEntry], utf8> {
    if bytes.length() < 20 {
        return Fail("locale bundle truncated")
    }
    let magic: [u8] = locale_bundle_magic()
    let mut magic_index: usize = 0
    while magic_index < 8 {
        if bytes⁅magic_index⁆ != magic⁅magic_index⁆ {
            return Fail("locale bundle magic mismatch")
        }
        magic_index = magic_index + 1
    }
    let mut cursor: DataByteCursor = data_byte_cursor(data_byte_view_of(bytes))
    let _: DataOutcome<usize> = cursor.skip(8)
    let version: u32 = data_outcome_value_or(cursor.read_u32(Little), 0)
    if version != locale_bundle_version() {
        return Fail("unsupported locale bundle version")
    }
    let count: u32 = data_outcome_value_or(cursor.read_u32(Little), 0)
    let expected: u32 = data_outcome_value_or(cursor.read_u32(Little), 0)
    let actual: u32 = locale_bundle_checksum(bytes, bytes.length())
    if expected != actual {
        return Fail("locale bundle checksum mismatch")
    }
    let mut resources: ArrayList<LocaleBundleEntry> = ArrayList::new(count as usize)
    let mut index: usize = 0
    while index < count as usize {
        let language: utf8;
        let package_name: utf8;
        let key: utf8;
        let template: utf8;
        match locale_bundle_read_text(cursor) {
            case Fine(value): language = value
            case Fail(detail): return Fail(detail)
        }
        match locale_bundle_read_text(cursor) {
            case Fine(value): package_name = value
            case Fail(detail): return Fail(detail)
        }
        match locale_bundle_read_text(cursor) {
            case Fine(value): key = value
            case Fail(detail): return Fail(detail)
        }
        match locale_bundle_read_text(cursor) {
            case Fine(value): template = value
            case Fail(detail): return Fail(detail)
        }
        resources.push(LocaleBundleEntry {
            package_name: package_name,
            language: language,
            key: key,
            template: template
        })
        index = index + 1
    }
    if cursor.position() != bytes.length() {
        return Fail("locale bundle trailing bytes")
    }
    return Fine(resources.to_array())
}
