namespace document.markdown;

using std.data::{DataOutcome, data_outcome_failed, data_outcome_partial};
using std.data.text.{
    SyntaxNode, SyntaxTreeView, TextSource,
    syntax_tree_view_root, syntax_node_length
};
using std.data.text.markdown.{
    MarkdownTokenKind, NodeHeading, NodeParagraph, NodeFence, NodeTable, NodeList, NodeThematicBreak, markdown_parse_source
};
using document::{Block, Document, FootnoteDefinition, block_thematic_break, empty_document_metadata, new_document};

# 构建入口：`NodeDocument` 语法树 -> `document::Document`。

micro markdown_build(view: SyntaxTreeView<MarkdownTokenKind, MarkdownTokenKind>) -> DataOutcome<Document> {
    let root: SyntaxNode<MarkdownTokenKind, MarkdownTokenKind> = syntax_tree_view_root(view)
    let state: MarkdownBuildState = MarkdownBuildState {
        text: view.source.text,
        gen: MarkdownIdGen { next: 1 },
        origin: 0
    }
    let mut blocks: [Block] = []
    let mut footnotes: [FootnoteDefinition] = []
    let mut current: MarkdownBuildState = state
    let mut offset: usize = 0
    match root {
        case Node(_, _, children):
            let mut index: usize = 0
            while index < children.length() {
                let child: SyntaxNode<MarkdownTokenKind, MarkdownTokenKind> = children⁅index⁆
                let child_state: MarkdownBuildState = MarkdownBuildState {
                    text: current.text,
                    gen: current.gen,
                    origin: offset
                }
                let mut out: MarkdownBlocks = MarkdownBlocks {
                    state: child_state,
                    blocks: [],
                    footnotes: []
                }
                match child {
                    case Node(kind, _, _):
                        match kind {
                            case NodeHeading:
                                out = markdown_build_heading(child, child_state)
                            case NodeParagraph:
                                out = markdown_build_paragraph(child, child_state)
                            case NodeFence:
                                out = markdown_build_fence(child, child_state)
                            case NodeTable:
                                out = markdown_build_table(child, child_state)
                            case NodeList:
                                out = markdown_build_list(child, child_state)
                            case NodeThematicBreak:
                                let id: u64 = markdown_take_id(child_state)
                                out = MarkdownBlocks {
                                    state: markdown_bump(child_state),
                                    blocks: [block_thematic_break(id)],
                                    footnotes: []
                                }
                            else:
                                out = out
                        }
                    else:
                        out = out
                }
                current = out.state
                let mut merge: usize = 0
                while merge < out.blocks.length() {
                    blocks = push(blocks, out.blocks⁅merge⁆)
                    merge = merge + 1
                }
                merge = 0
                while merge < out.footnotes.length() {
                    footnotes = push(footnotes, out.footnotes⁅merge⁆)
                    merge = merge + 1
                }
                offset = offset + syntax_node_length(child)
                index = index + 1
            }
        else:
            blocks = blocks
    }
    return data_outcome_partial(new_document(empty_document_metadata(), blocks, footnotes, []), [])
}

# 便捷管线：已绑定身份的源快照 -> `document::Document`（词法 -> 语法树 -> 语义全链）。
micro markdown_parse_document(source: TextSource) -> DataOutcome<Document> {
    match markdown_parse_source(source) {
        case Fine(view):
            return markdown_build(view)
        case Partial(view, diagnostics):
            match markdown_build(view) {
                case Fine(document):
                    return data_outcome_partial(document, diagnostics)
                case Partial(document, inner):
                    return data_outcome_partial(document, markdown_concat(diagnostics, inner))
                case Failed(inner):
                    return data_outcome_failed(markdown_concat(diagnostics, inner))
            }
        case Failed(diagnostics):
            return data_outcome_failed::<Document>(diagnostics)
    }
}

micro markdown_concat(first: [std.diagnostic.Diagnostic], second: [std.diagnostic.Diagnostic]) -> [std.diagnostic.Diagnostic] {
    let mut out: [std.diagnostic.Diagnostic] = first
    let mut index: usize = 0
    while index < second.length() {
        out = push(out, second⁅index⁆)
        index = index + 1
    }
    return out
}
