namespace document;

# 文档本体、元数据与失败模型。
#
# 元数据与正文严格分离；`front_matter` 原样保留，核心不解释任何键名。
# 渲染/布局侧硬失败走结构化 `DocumentError`（稳定 code + `node_id`，文档级取 0），
# 不 panic、不产半成品。`DocumentError` 归本包：模型预检与渲染管线共用，
# `document.render` 仅引用。
#
# 错误码由 `DocumentIssue` 变体决定：业务侧只构造变体并填该变体的业务数据，
# 不传自由 code 字符串；`document_error` 只做变体 → `DocumentError` 的投影。

structure DocumentMetadata {
    title: Option<utf8>
    authors: [utf8]
    date: Option<utf8>
    labels: [utf8]
    front_matter: [DocumentAttribute]
}

structure FootnoteDefinition {
    key: utf8
    content: [Block]
}

structure BibliographyEntry {
    key: utf8
    fields: [DocumentAttribute]
}

structure Document {
    metadata: DocumentMetadata
    blocks: [Block]
    footnotes: [FootnoteDefinition]
    bibliography: [BibliographyEntry]
}

# 领域违例变体：每个变体自带该事实需要的业务数据，错误码由变体决定。
# 文档级违例（键唯一性）不挂节点，`node_id` 投影为 0。
unite DocumentIssue {
    [constructor]
    HeadingLevel {
        node_id: u64
        level: usize
    }
    [constructor]
    ListStart {
        node_id: u64
        start: usize
    }
    [constructor]
    CellSpan {
        node_id: u64
        colspan: usize
        rowspan: usize
    }
    [constructor]
    DuplicateId {
        node_id: u64
    }
    [constructor]
    DuplicateAttribute {
        node_id: u64
        name: utf8
    }
    [constructor]
    UndefinedFootnote {
        node_id: u64
        key: utf8
    }
    [constructor]
    MissingCitationKey {
        node_id: u64
    }
    [constructor]
    UndefinedCitation {
        node_id: u64
        key: utf8
    }
    [constructor]
    DuplicateFootnoteKey {
        key: utf8
    }
    [constructor]
    DuplicateBibliographyKey {
        key: utf8
    }
}

# 结构化失败模型：`code`/`message`/`node_id`/`reason` 均由 `issue` 投影，
# 不接受调用方自填；`issue` 保留领域变体与结构化字段，供消费方直接渲染。
structure DocumentError {
    code: utf8
    message: utf8
    node_id: u64
    reason: utf8
    issue: DocumentIssue
}

# citation 两事实（无 key / key 未定义）共用历史公开码：此处为唯一声明，
# 事实差异由 `document_issue_reason` 的 `missing_key` / `unknown_key` 承担。
micro document_citation_error_code() -> utf8 {
    return "document.error.undefined_citation"
}

# 变体 → 公开码：唯一映射点。
micro document_issue_code(issue: DocumentIssue) -> utf8 {
    match issue {
        case HeadingLevel(_):
            return "document.error.heading_level"
        case ListStart(_):
            return "document.error.list_start"
        case CellSpan(_):
            return "document.error.cell_span"
        case DuplicateId(_):
            return "document.error.duplicate_id"
        case DuplicateAttribute(_):
            return "document.error.duplicate_attribute"
        case UndefinedFootnote(_):
            return "document.error.undefined_footnote"
        case MissingCitationKey(_):
            return document_citation_error_code()
        case UndefinedCitation(_):
            return document_citation_error_code()
        case DuplicateFootnoteKey(_):
            return "document.error.duplicate_footnote_key"
        case DuplicateBibliographyKey(_):
            return "document.error.duplicate_bib_key"
    }
}

# 变体 → 稳定 reason：仅拆分的 citation 两事实带非空值，其余为空串。
micro document_issue_reason(issue: DocumentIssue) -> utf8 {
    match issue {
        case HeadingLevel(_):
            return ""
        case ListStart(_):
            return ""
        case CellSpan(_):
            return ""
        case DuplicateId(_):
            return ""
        case DuplicateAttribute(_):
            return ""
        case UndefinedFootnote(_):
            return ""
        case MissingCitationKey(_):
            return "missing_key"
        case UndefinedCitation(_):
            return "unknown_key"
        case DuplicateFootnoteKey(_):
            return ""
        case DuplicateBibliographyKey(_):
            return ""
    }
}

# 变体 → 节点身份（文档级违例取 0）。
micro document_issue_node_id(issue: DocumentIssue) -> u64 {
    match issue {
        case HeadingLevel(payload):
            return payload.node_id
        case ListStart(payload):
            return payload.node_id
        case CellSpan(payload):
            return payload.node_id
        case DuplicateId(payload):
            return payload.node_id
        case DuplicateAttribute(payload):
            return payload.node_id
        case UndefinedFootnote(payload):
            return payload.node_id
        case MissingCitationKey(payload):
            return payload.node_id
        case UndefinedCitation(payload):
            return payload.node_id
        case DuplicateFootnoteKey(_):
            return 0
        case DuplicateBibliographyKey(_):
            return 0
    }
}

# 变体 → 人读说明（纯展示文本，不参与事实判定）。
micro document_issue_message(issue: DocumentIssue) -> utf8 {
    match issue {
        case HeadingLevel(_):
            return "heading level must stay within one to six"
        case ListStart(_):
            return "ordered list start must be at least one"
        case CellSpan(_):
            return "table cell span must be at least one"
        case DuplicateId(_):
            return "node id must be unique within the document"
        case DuplicateAttribute(_):
            return "attribute names must not repeat on one node"
        case UndefinedFootnote(_):
            return "footnote reference must resolve to a definition"
        case MissingCitationKey(_):
            return "citation reference must name at least one key"
        case UndefinedCitation(_):
            return "citation key must resolve to a bibliography entry"
        case DuplicateFootnoteKey(_):
            return "footnote keys must be unique"
        case DuplicateBibliographyKey(_):
            return "bibliography keys must be unique"
    }
}

# 投影函数：从变体导出 code、message、node_id、reason 与结构化字段。
micro document_error(issue: DocumentIssue) -> DocumentError {
    return DocumentError {
        code: document_issue_code(issue),
        message: document_issue_message(issue),
        node_id: document_issue_node_id(issue),
        reason: document_issue_reason(issue),
        issue: issue
    }
}

micro document_metadata(title: Option<utf8>, authors: [utf8], date: Option<utf8>, labels: [utf8], front_matter: [DocumentAttribute]) -> DocumentMetadata {
    return DocumentMetadata {
        title: title,
        authors: authors,
        date: date,
        labels: labels,
        front_matter: front_matter
    }
}

micro empty_document_metadata() -> DocumentMetadata {
    return DocumentMetadata {
        title: None,
        authors: [],
        date: None,
        labels: [],
        front_matter: []
    }
}

micro footnote_definition(key: utf8, content: [Block]) -> FootnoteDefinition {
    return FootnoteDefinition {
        key: key,
        content: content
    }
}

micro bibliography_entry(key: utf8, fields: [DocumentAttribute]) -> BibliographyEntry {
    return BibliographyEntry {
        key: key,
        fields: fields
    }
}

micro new_document(metadata: DocumentMetadata, blocks: [Block], footnotes: [FootnoteDefinition], bibliography: [BibliographyEntry]) -> Document {
    return Document {
        metadata: metadata,
        blocks: blocks,
        footnotes: footnotes,
        bibliography: bibliography
    }
}

# 脚注键查定义（声明序即编号序，查表不经编号）。
micro document_find_footnote(document: Document, key: utf8) -> Option<FootnoteDefinition> {
    let mut index: usize = 0
    while index < document.footnotes.length() {
        if document.footnotes⁅index⁆.key.equals(key) {
            return Some(document.footnotes⁅index⁆)
        }
        index = index + 1
    }
    return None
}

micro document_has_footnote(document: Document, key: utf8) -> bool {
    return document_find_footnote(document, key).is_some()
}

micro document_find_bibliography(document: Document, key: utf8) -> Option<BibliographyEntry> {
    let mut index: usize = 0
    while index < document.bibliography.length() {
        if document.bibliography⁅index⁆.key.equals(key) {
            return Some(document.bibliography⁅index⁆)
        }
        index = index + 1
    }
    return None
}

micro document_has_bibliography(document: Document, key: utf8) -> bool {
    return document_find_bibliography(document, key).is_some()
}
