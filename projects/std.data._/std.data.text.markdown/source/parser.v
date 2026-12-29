namespace std.data.text.markdown;

using std.collection.{ArrayList};
using std.data.{DataOutcome, data_outcome_of, data_outcome_partial, data_outcome_failed};
using std.data.text.{
    DataToken, SyntaxNode, SyntaxTree, TokenStream, new_syntax_node, new_syntax_token,
    new_syntax_tree, new_syntax_tree_view, syntax_tree_with_source, SyntaxTreeView, token_stream_significant_tokens,
    syntax_node_length
};
using std.diagnostic.{Diagnostic, Span, new_span};
using std.types.{Option, Some, None};

# 语法段：`TokenStream<MarkdownTokenKind>` -> 块级无损语法树
# （`SyntaxNode<MarkdownTokenKind, MarkdownTokenKind>`）。
# 行在 `Newline` 处切分；行分类看首个非空白 token：
# - `Hash` run 1..=6 + `Whitespace` → `NodeHeading`
# - `Backtick` run ≥3 → `NodeFence`（开闭成对；未闭合收编到源末，trivia 不丢）
# - 首 token `Pipe` → 表格行（连续行聚成 `NodeTable`；分隔行判定在建模段）
# - `Minus`(单个) + `Whitespace` → `NodeListItem`（连续聚成 `NodeList`）
# - 全行 `Minus`(≥3) + 空白 → `NodeThematicBreak`
# - 全空（无 token）→ 丢弃（段落分隔事实由块序列表达）
# - 其余 → `NodeParagraph`（连续非空行聚成一个段落节点）
#
# 节点只保存相对文本长度；绝对位置由绑定的 `TextSource` 视图累计得到。

structure MarkdownLine {
    tokens: [DataToken<MarkdownTokenKind>]
}

micro markdown_token_width(token: DataToken<MarkdownTokenKind>) -> usize {
    return token.span.end - token.span.start
}

micro markdown_line_width(line: MarkdownLine) -> usize {
    let mut total: usize = 0
    let mut index: usize = 0
    while index < line.tokens.length() {
        total = total + markdown_token_width(line.tokens⁅index⁆)
        index = index + 1
    }
    return total
}

micro markdown_fold_lines(stream: TokenStream<MarkdownTokenKind>) -> [MarkdownLine] {
    let all: [DataToken<MarkdownTokenKind>] = token_stream_significant_tokens(stream)
    let mut lines: ArrayList<MarkdownLine> = ArrayList::new(0)
    let mut current: ArrayList<DataToken<MarkdownTokenKind>> = ArrayList::new(0)
    let mut index: usize = 0
    while index <= all.length() {
        let mut at_break: bool = index == all.length()
        if !at_break {
            match all⁅index⁆.kind {
                case Newline:
                    at_break = true
                else:
                    at_break = false
            }
        }
        if at_break {
            if current.length() > 0 {
                lines.push(MarkdownLine { tokens: current.to_array() })
                current = ArrayList::new(0)
            }
        } else {
            current.push(all⁅index⁆)
        }
        index = index + 1
    }
    return lines.to_array()
}

micro markdown_first_significant(line: MarkdownLine) -> Option<DataToken<MarkdownTokenKind>> {
    let mut index: usize = 0
    while index < line.tokens.length() {
        match line.tokens⁅index⁆.kind {
            case Whitespace:
                index = index + 1
            else:
                return Some(line.tokens⁅index⁆)
        }
    }
    return None
}

micro markdown_is_thematic(line: MarkdownLine) -> bool {
    let mut minus_count: usize = 0
    let mut index: usize = 0
    while index < line.tokens.length() {
        match line.tokens⁅index⁆.kind {
            case Minus:
                minus_count = minus_count + 1
            case Whitespace:
                ()
            else:
                return false
        }
        index = index + 1
    }
    return minus_count >= 3
}

# `Minus`(单个) + `Whitespace` + 非空白内容。
micro markdown_is_list_item(line: MarkdownLine) -> bool {
    let first: Option<DataToken<MarkdownTokenKind>> = markdown_first_significant(line)
    if first.is_none() {
        return false
    }
    let token: DataToken<MarkdownTokenKind> = first.unwrap()
    if markdown_token_width(token) != 1 {
        return false
    }
    match token.kind {
        case Minus:
            return true
        else:
            return false
    }
}

micro markdown_parse_stream(stream: TokenStream<MarkdownTokenKind>) -> DataOutcome<SyntaxTree<MarkdownTokenKind, MarkdownTokenKind>> {
    let lines: [MarkdownLine] = markdown_fold_lines(stream)
    let mut children: ArrayList<SyntaxNode<MarkdownTokenKind, MarkdownTokenKind>> = ArrayList::new(0)
    let mut index: usize = 0
    while index < lines.length() {
        let line: MarkdownLine = lines⁅index⁆
        let first: Option<DataToken<MarkdownTokenKind>> = markdown_first_significant(line)
        if first.is_none() {
            index = index + 1
        } else {
            let token: DataToken<MarkdownTokenKind> = first.unwrap()
            match token.kind {
                case Hash:
                    let level: usize = markdown_token_width(token)
                    if level >= 1 && level <= 6 && line.tokens.length() > 1 {
                        children.push(new_syntax_node(NodeHeading, markdown_line_width(line), markdown_line_children(line)))
                        index = index + 1
                    } else {
                        let paragraph: MarkdownParagraphOut = markdown_collect_paragraph(lines, index)
                        children.push(paragraph.node)
                        index = paragraph.next
                    }
                case Backtick:
                    if markdown_token_width(token) >= 3 {
                        let fence: MarkdownFenceOut = markdown_collect_fence(lines, index)
                        children.push(fence.node)
                        index = fence.next
                    } else {
                        let paragraph: MarkdownParagraphOut = markdown_collect_paragraph(lines, index)
                        children.push(paragraph.node)
                        index = paragraph.next
                    }
                case Pipe:
                    let table: MarkdownTableOut = markdown_collect_table(lines, index)
                    children.push(table.node)
                    index = table.next
                case Minus:
                    if markdown_is_thematic(line) {
                        children.push(new_syntax_node(NodeThematicBreak, markdown_line_width(line), markdown_line_children(line)))
                        index = index + 1
                    } else if markdown_is_list_item(line) {
                        let list: MarkdownListOut = markdown_collect_list(lines, index)
                        children.push(list.node)
                        index = list.next
                    } else {
                        let paragraph: MarkdownParagraphOut = markdown_collect_paragraph(lines, index)
                        children.push(paragraph.node)
                        index = paragraph.next
                    }
                else:
                    let paragraph: MarkdownParagraphOut = markdown_collect_paragraph(lines, index)
                    children.push(paragraph.node)
                    index = paragraph.next
            }
        }
    }

    let mut total: usize = 0
    let mut child_index: usize = 0
    while child_index < children.length() {
        total = total + syntax_node_length(children⁅child_index⁆)
        child_index = child_index + 1
    }
    let root: SyntaxNode<MarkdownTokenKind, MarkdownTokenKind> = new_syntax_node(NodeDocument, total, children.to_array())
    return data_outcome_of(new_syntax_tree(root))
}

private micro markdown_bind_view(tree: SyntaxTree<MarkdownTokenKind, MarkdownTokenKind>, source: TextSource) -> Option<SyntaxTreeView<MarkdownTokenKind, MarkdownTokenKind>> {
    return new_syntax_tree_view(syntax_tree_with_source(tree, source), source)
}

# 词法 + 解析 + 绑定快照视图的统一入口；树结构自洽且根宽度对齐快照时才绑定。
micro markdown_parse_source(source: TextSource) -> DataOutcome<SyntaxTreeView<MarkdownTokenKind, MarkdownTokenKind>> {
    match markdown_lex(source) {
        case Fine(stream):
            match markdown_parse_stream(stream) {
                case Fine(tree):
                    match markdown_bind_view(tree, source) {
                        case Some(view):
                            return data_outcome_of(view)
                        case None:
                            return data_outcome_failed::<SyntaxTreeView<MarkdownTokenKind, MarkdownTokenKind>>([
                                markdown_diagnostic(LexIllegalCodePoint, new_span(0, 0))
                            ])
                    }
                case Partial(tree, diagnostics):
                    match markdown_bind_view(tree, source) {
                        case Some(view):
                            return data_outcome_partial(view, diagnostics)
                        case None:
                            return data_outcome_failed::<SyntaxTreeView<MarkdownTokenKind, MarkdownTokenKind>>(diagnostics)
                    }
                case Failed(diagnostics):
                    return data_outcome_failed::<SyntaxTreeView<MarkdownTokenKind, MarkdownTokenKind>>(diagnostics)
            }
        case Partial(stream, diagnostics):
            match markdown_parse_stream(stream) {
                case Fine(tree):
                    match markdown_bind_view(tree, source) {
                        case Some(view):
                            return data_outcome_partial(view, diagnostics)
                        case None:
                            return data_outcome_failed::<SyntaxTreeView<MarkdownTokenKind, MarkdownTokenKind>>(diagnostics)
                    }
                case Partial(tree, inner):
                    match markdown_bind_view(tree, source) {
                        case Some(view):
                            return data_outcome_partial(view, diagnostics)
                        case None:
                            return data_outcome_failed::<SyntaxTreeView<MarkdownTokenKind, MarkdownTokenKind>>(inner)
                    }
                case Failed(inner):
                    return data_outcome_failed::<SyntaxTreeView<MarkdownTokenKind, MarkdownTokenKind>>(inner)
            }
        case Failed(diagnostics):
            return data_outcome_failed::<SyntaxTreeView<MarkdownTokenKind, MarkdownTokenKind>>(diagnostics)
    }
}
