namespace document.markdown;

using std.data.text.{SyntaxNode, syntax_node_length};
using std.data.text.markdown.{MarkdownTokenKind};
using document::{Block, Document, FootnoteDefinition, Inline, ListItem, TableCell, TableRow, Strong, Emphasis, Code, block_code, block_heading, block_list, block_paragraph, block_table, block_thematic_break, document_attribute, empty_document_metadata, footnote_definition, inline_break, inline_footnote_ref, inline_link, inline_styled, inline_text, list_item, new_document, table_cell, table_row};

# 语义段：块级语法树 -> `document::Document`。行内扫描（样式/链接/脚注引用/
# 数学片段）在本段完成（块级 token 流不覆盖行内配对语义；该面待词法段
# 扩展后收编）。词素按节点相对宽度从绑定快照切回，节点不带绝对 Span。
#
# 数学片段的模型承载（核心合同的开放扩展面）：
# - 行内 `$...$`：`Styled{Code}` + `classes: ["math"]` + `attributes: [tex=源]`
# - 段落级 `$$...$$`：同上并追加 `math-display` class。
# 节点 id 自 1 起按创建序递增（同输入同 id 分配）。

structure MarkdownIdGen {
    next: u64
}

micro markdown_bump_id(gen: MarkdownIdGen) -> MarkdownIdGen {
    return MarkdownIdGen {
        next: gen.next + 1
    }
}

structure MarkdownBuildState {
    text: utf8
    gen: MarkdownIdGen
    origin: usize
}

micro markdown_take_id(state: MarkdownBuildState) -> u64 {
    return state.gen.next
}

micro markdown_bump(state: MarkdownBuildState) -> MarkdownBuildState {
    return MarkdownBuildState {
        text: state.text,
        gen: markdown_bump_id(state.gen),
        origin: state.origin
    }
}

# 节点相对其兄弟起点的绝对切片；长度由树节点 `text_length` 给出。
micro markdown_node_text(node: SyntaxNode<MarkdownTokenKind, MarkdownTokenKind>, state: MarkdownBuildState) -> utf8 {
    let length: usize = syntax_node_length(node)
    return state.text.byte_slice(state.origin, length)
}

micro markdown_child_state(state: MarkdownBuildState, children: [SyntaxNode<MarkdownTokenKind, MarkdownTokenKind>], index: usize) -> MarkdownBuildState {
    let mut prior: usize = 0
    let mut step: usize = 0
    while step < index {
        prior = prior + syntax_node_length(children⁅step⁆)
        step = step + 1
    }
    return MarkdownBuildState {
        text: state.text,
        gen: state.gen,
        origin: state.origin + prior
    }
}

micro markdown_is_blank_char(c: char) -> bool {
    return c == ' ' || c == '\t' || c == '\n' || c == '\r'
}

micro markdown_trim(text: utf8) -> utf8 {
    let mut start: usize = 1
    let mut stop: usize = text.length()
    while start <= stop && markdown_is_blank_char(text[start]) {
        start = start + 1
    }
    while stop >= start && markdown_is_blank_char(text[stop]) {
        stop = stop - 1
    }
    if stop < start {
        return ""
    }
    return text.slice(start - 1, stop - start + 1)
}

micro markdown_find(text: utf8, needle: utf8, start: usize) -> Option<usize> {
    let length: usize = text.length()
    let needle_length: usize = needle.length()
    if needle_length == 0 {
        return None
    }
    let mut position: usize = start
    while position + needle_length - 1 <= length {
        let mut matched: bool = true
        let mut offset: usize = 0
        while offset < needle_length {
            if text[position + offset] != needle[offset + 1] {
                matched = false
            }
            offset = offset + 1
        }
        if matched {
            return Some(position)
        }
        position = position + 1
    }
    return None
}
