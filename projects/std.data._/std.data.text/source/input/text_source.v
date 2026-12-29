namespace std.data.text;

using std.data.{DataRevision, DataSourceIdentity, new_data_revision, new_data_source_identity};
using std.data.{new_data_source_identity_in_scope};
using std.text.{utf8, Utf8Builder};

# 不可变文本快照：内容一经创建不再改写；修订与来源分离于内容。
# `text` 是已物化的连续快照，视图和解析器持有它即可保证存储生命周期。
# `chunk_count` 只记录来源分块数量；连续输入的块数为 1。跨块读取在物化时
# 显式复制，不把块边界暴露成语义边界。
structure TextSource {
    revision: DataRevision
    text: utf8
    byte_length: usize
    chunk_count: usize
    fingerprint: usize
}

# 内容指纹仅用于缓存候选筛选，不参与身份、修订或合法性判断。
micro data_text_fingerprint(text: utf8) -> usize {
    return data_bytes_fingerprint(text.bytes())
}

micro data_bytes_fingerprint(bytes: [u8]) -> usize {
    let mut fingerprint: usize = 5381
    let length: usize = bytes.length()
    let mut index: usize = 0
    while index < length {
        let byte: usize = bytes⁅index⁆ as usize
        fingerprint = fingerprint * 33 + byte
        index = index + 1
    }
    return fingerprint
}

micro text_source_with_revision(revision: DataRevision, text: utf8) -> TextSource {
    return TextSource {
        revision: revision,
        text: text,
        byte_length: text.byte_length(),
        chunk_count: 1,
        fingerprint: data_text_fingerprint(text)
    }
}

micro text_source_new(
    identity: DataSourceIdentity,
    generation: usize,
    text: utf8
) -> TextSource {
    return text_source_with_revision(new_data_revision(identity, generation), text)
}

# 由来源 owner 的稳定标签派生身份，避免生产调用方伪造 serial=0。
# 标签只用于派生身份键；内容指纹仍只作缓存筛选，不参与身份。
micro data_text_source_label_serial(label: utf8) -> usize {
    let bytes: [u8] = label.bytes()
    let mut serial: usize = 5381
    let mut index: usize = 0
    while index < bytes.length() {
        serial = serial * 33 + (bytes⁅index⁆ as usize)
        index = index + 1
    }
    if serial == 0 {
        return 1
    }
    return serial
}

micro text_source_for_label(label: utf8, revision: usize, text: utf8) -> TextSource {
    let serial: usize = data_text_source_label_serial(label)
    return text_source_new(new_data_source_identity(serial, label), revision, text)
}

# 所有者显式来源构造：serial 由所有者（包/会话/编辑器文档）分配，不做标签哈希；
# scope 标识所有者命名空间，不同所有者即使 label 相同也不会因 serial 碰撞而身份相等。
micro text_source_for_owner(
    scope: utf8,
    serial: usize,
    label: utf8,
    revision: usize,
    text: utf8
) -> TextSource {
    return text_source_new(new_data_source_identity_in_scope(scope, serial, label), revision, text)
}

# 分块输入必须一次性物化为同一不可变快照。物化是一次显式复制；索引与解析
# 不直接持有调用方可变块。块边界既不代表换行，也不代表范围可切点。
micro text_source_chunked(
    identity: DataSourceIdentity,
    generation: usize,
    chunks: [utf8]
) -> TextSource {
    let mut total: usize = 0
    let mut index: usize = 0
    while index < chunks.length() {
        total = total + chunks⁅index⁆.byte_length()
        index = index + 1
    }
    let mut builder: Utf8Builder = Utf8Builder::new(total)
    index = 0
    while index < chunks.length() {
        builder.append(chunks⁅index⁆)
        index = index + 1
    }
    let text: utf8 = builder.build()
    return TextSource {
        revision: new_data_revision(identity, generation),
        text: text,
        byte_length: total,
        chunk_count: chunks.length(),
        fingerprint: data_text_fingerprint(text)
    }
}

micro text_source_revision(source: TextSource) -> DataRevision {
    return source.revision
}

micro text_source_identity(source: TextSource) -> DataSourceIdentity {
    return source.revision.source
}

micro text_source_text(source: TextSource) -> utf8 {
    return source.text
}

micro text_source_byte_length(source: TextSource) -> usize {
    return source.byte_length
}

micro text_source_chunk_count(source: TextSource) -> usize {
    return source.chunk_count
}

# 仅供缓存候选筛选；不得把它当成来源身份或过期证明。
micro text_source_fingerprint(source: TextSource) -> usize {
    return source.fingerprint
}