namespace std.data.text.markdown;

using std.collection.{ArrayList};
using std.data.text.{
    SyntaxNode, new_syntax_node, new_syntax_token, syntax_node_length
};
using std.types.{Option, Some, None};

# 块收集器：段落 / fence / 表格 / 列表的连续行归并。
# 节点只保存相对文本长度；叶子宽度取自 token span，子项宽度之和即节点宽度。

structure MarkdownParagraphOut {
    node: SyntaxNode<MarkdownTokenKind, MarkdownTokenKind>
    next: usize
}

structure MarkdownFenceOut {
    node: SyntaxNode<MarkdownTokenKind, MarkdownTokenKind>
    next: usize
}

structure MarkdownTableOut {
    node: SyntaxNode<MarkdownTokenKind, MarkdownTokenKind>
    next: usize
}

structure MarkdownListOut {
    node: SyntaxNode<MarkdownTokenKind, MarkdownTokenKind>
    next: usize
}

private micro markdown_node_length(children: [SyntaxNode<MarkdownTokenKind, MarkdownTokenKind>]) -> usize {
    let mut total: usize = 0
    let mut index: usize = 0
    while index < children.length() {
        total = total + syntax_node_length(children⁅index⁆)
        index = index + 1
    }
    return total
}

private micro markdown_line_children(line: MarkdownLine) -> [SyntaxNode<MarkdownTokenKind, MarkdownTokenKind>] {
    let mut children: ArrayList<SyntaxNode<MarkdownTokenKind, MarkdownTokenKind>> = ArrayList::new(0)
    let mut index: usize = 0
    while index < line.tokens.length() {
        let token: DataToken<MarkdownTokenKind> = line.tokens⁅index⁆
        children.push(new_syntax_token(token.kind, markdown_token_width(token)))
        index = index + 1
    }
    return children.to_array()
}

micro markdown_line_is_block_start(line: MarkdownLine) -> bool {
    let first: Option<DataToken<MarkdownTokenKind>> = markdown_first_significant(line)
    if first.is_none() {
        return true
    }
    let token: DataToken<MarkdownTokenKind> = first.unwrap()
    match token.kind {
        case Hash:
            return true
        case Backtick:
            return markdown_token_width(token) >= 3
        case Pipe:
            return true
        case Minus:
            return true
        case BracketOpen:
            return true
        else:
            return false
    }
}

micro markdown_collect_paragraph(lines: [MarkdownLine], start: usize) -> MarkdownParagraphOut {
    let mut children: ArrayList<SyntaxNode<MarkdownTokenKind, MarkdownTokenKind>> = ArrayList::new(0)
    let mut index: usize = start
    let mut running: bool = true
    while index < lines.length() && running {
        if index > start && markdown_line_is_block_start(lines⁅index⁆) {
            running = false
        } else {
            let line: MarkdownLine = lines⁅index⁆
            let first: Option<DataToken<MarkdownTokenKind>> = markdown_first_significant(line)
            if first.is_none() {
                running = false
            } else {
                children.push(new_syntax_token(Text, markdown_line_width(line)))
                index = index + 1
            }
        }
    }
    let node: SyntaxNode<MarkdownTokenKind, MarkdownTokenKind> = new_syntax_node(
        NodeParagraph,
        markdown_node_length(children.to_array()),
        children.to_array()
    )
    return MarkdownParagraphOut { node: node, next: index }
}

# 闭合栅栏必须：首个有效 token 是反引号串、宽度不小于开启栅栏、且该行其后只有空白。
private micro markdown_fence_close_ok(line: MarkdownLine, open_width: usize) -> bool {
    let mut index: usize = 0
    let mut fence_width: usize = 0
    let mut seen_fence: bool = false
    while index < line.tokens.length() {
        let token: DataToken<MarkdownTokenKind> = line.tokens⁅index⁆
        match token.kind {
            case Whitespace:
                ()
            case Backtick:
                if seen_fence {
                    return false
                }
                fence_width = markdown_token_width(token)
                seen_fence = true
            else:
                return false
        }
        index = index + 1
    }
    return seen_fence && fence_width >= open_width
}

micro markdown_collect_fence(lines: [MarkdownLine], start: usize) -> MarkdownFenceOut {
    let mut children: ArrayList<SyntaxNode<MarkdownTokenKind, MarkdownTokenKind>> = ArrayList::new(0)
    let open: MarkdownLine = lines⁅start⁆
    let mut open_width: usize = 3
    let open_first: Option<DataToken<MarkdownTokenKind>> = markdown_first_significant(open)
    if open_first.is_some() {
        let open_token: DataToken<MarkdownTokenKind> = open_first.unwrap()
        match open_token.kind {
            case Backtick:
                open_width = markdown_token_width(open_token)
            else:
                open_width = 3
        }
    }
    children.push(new_syntax_token(Backtick, markdown_line_width(open)))
    let mut index: usize = start + 1
    let mut closed: bool = false
    while index < lines.length() && !closed {
        let line: MarkdownLine = lines⁅index⁆
        let is_close: bool = markdown_fence_close_ok(line, open_width)
        if is_close {
            children.push(new_syntax_token(Backtick, markdown_line_width(line)))
            closed = true
            index = index + 1
        } else {
            children.push(new_syntax_token(Text, markdown_line_width(line)))
            index = index + 1
        }
    }
    let node: SyntaxNode<MarkdownTokenKind, MarkdownTokenKind> = new_syntax_node(
        NodeFence,
        markdown_node_length(children.to_array()),
        children.to_array()
    )
    return MarkdownFenceOut { node: node, next: index }
}

micro markdown_collect_table(lines: [MarkdownLine], start: usize) -> MarkdownTableOut {
    let mut children: ArrayList<SyntaxNode<MarkdownTokenKind, MarkdownTokenKind>> = ArrayList::new(0)
    let mut index: usize = start
    let mut running: bool = true
    while index < lines.length() && running {
        let line: MarkdownLine = lines⁅index⁆
        let first: Option<DataToken<MarkdownTokenKind>> = markdown_first_significant(line)
        let mut is_row: bool = false
        if first.is_some() {
            match first.unwrap().kind {
                case Pipe:
                    is_row = true
                else:
                    is_row = false
            }
        }
        if !is_row {
            running = false
        } else {
            let row: SyntaxNode<MarkdownTokenKind, MarkdownTokenKind> = new_syntax_node(
                NodeTableRow,
                markdown_line_width(line),
                markdown_line_children(line)
            )
            children.push(row)
            index = index + 1
        }
    }
    let node: SyntaxNode<MarkdownTokenKind, MarkdownTokenKind> = new_syntax_node(
        NodeTable,
        markdown_node_length(children.to_array()),
        children.to_array()
    )
    return MarkdownTableOut { node: node, next: index }
}

micro markdown_collect_list(lines: [MarkdownLine], start: usize) -> MarkdownListOut {
    let mut children: ArrayList<SyntaxNode<MarkdownTokenKind, MarkdownTokenKind>> = ArrayList::new(0)
    let mut index: usize = start
    let mut running: bool = true
    while index < lines.length() && running {
        if !markdown_is_list_item(lines⁅index⁆) {
            running = false
        } else {
            let line: MarkdownLine = lines⁅index⁆
            let item: SyntaxNode<MarkdownTokenKind, MarkdownTokenKind> = new_syntax_node(
                NodeListItem,
                markdown_line_width(line),
                markdown_line_children(line)
            )
            children.push(item)
            index = index + 1
        }
    }
    let node: SyntaxNode<MarkdownTokenKind, MarkdownTokenKind> = new_syntax_node(
        NodeList,
        markdown_node_length(children.to_array()),
        children.to_array()
    )
    return MarkdownListOut { node: node, next: index }
}
