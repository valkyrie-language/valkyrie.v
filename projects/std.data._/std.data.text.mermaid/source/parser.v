namespace std.data.text.mermaid;

using std.collection.{ArrayList};
using std.data::{DataOutcome, data_outcome_of, data_outcome_partial, data_outcome_failed};
using std.data.text.{
    DataToken, SyntaxNode, SyntaxTree, TokenStream, new_syntax_node, new_syntax_token,
    new_syntax_poison, new_syntax_tree, new_syntax_tree_view, syntax_tree_with_source, SyntaxTreeView,
    token_stream_significant_tokens, syntax_node_length
};
using std.diagnostic.{Diagnostic, Span, new_span};
using std.types.{Option, Some, None};

# 语法段：`TokenStream<MermaidTokenKind>` -> 语句级无损语法树
# （`SyntaxNode<MermaidTokenKind, MermaidTokenKind>`）。
# `Newline` 为语句分隔；首条非注释语句为 `NodeHeader`；行首连续 `Percent`
# 起至行尾折为 `NodeComment`；空行丢弃。
# 节点只保存相对文本长度；绝对位置由绑定的 `TextSource` 视图累计得到。

structure MermaidLine {
    tokens: [DataToken<MermaidTokenKind>]
}

micro mermaid_token_width(token: DataToken<MermaidTokenKind>) -> usize {
    return token.span.end - token.span.start
}

micro mermaid_line_width(line: MermaidLine) -> usize {
    let mut total: usize = 0
    let mut index: usize = 0
    while index < line.tokens.length() {
        total = total + mermaid_token_width(line.tokens⁅index⁆)
        index = index + 1
    }
    return total
}

micro mermaid_fold_lines(stream: TokenStream<MermaidTokenKind>) -> [MermaidLine] {
    let all: [DataToken<MermaidTokenKind>] = token_stream_significant_tokens(stream)
    let mut lines: ArrayList<MermaidLine> = ArrayList::new(0)
    let mut current: ArrayList<DataToken<MermaidTokenKind>> = ArrayList::new(0)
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
                lines.push(MermaidLine { tokens: current.to_array() })
                current = ArrayList::new(0)
            }
        } else {
            current.push(all⁅index⁆)
        }
        index = index + 1
    }
    return lines.to_array()
}

micro mermaid_is_comment_line(line: MermaidLine) -> bool {
    let mut index: usize = 0
    while index < line.tokens.length() {
        match line.tokens⁅index⁆.kind {
            case Space:
                index = index + 1
            case Percent:
                return true
            else:
                return false
        }
    }
    return false
}

private micro mermaid_line_tokens(line: MermaidLine) -> [SyntaxNode<MermaidTokenKind, MermaidTokenKind>] {
    let mut children: ArrayList<SyntaxNode<MermaidTokenKind, MermaidTokenKind>> = ArrayList::new(0)
    let mut index: usize = 0
    while index < line.tokens.length() {
        let token: DataToken<MermaidTokenKind> = line.tokens⁅index⁆
        children.push(new_syntax_token(token.kind, mermaid_token_width(token)))
        index = index + 1
    }
    return children.to_array()
}

micro mermaid_node_length(children: [SyntaxNode<MermaidTokenKind, MermaidTokenKind>]) -> usize {
    let mut total: usize = 0
    let mut index: usize = 0
    while index < children.length() {
        total = total + syntax_node_length(children⁅index⁆)
        index = index + 1
    }
    return total
}

micro mermaid_fold_statement(line: MermaidLine, ordinal: usize) -> SyntaxNode<MermaidTokenKind, MermaidTokenKind> {
    let children: [SyntaxNode<MermaidTokenKind, MermaidTokenKind>] = mermaid_line_tokens(line)
    if mermaid_is_comment_line(line) {
        return new_syntax_node(NodeComment, mermaid_line_width(line), children)
    }

    let mut has_arrow: bool = false
    let mut has_seq_arrow: bool = false
    let mut has_bracket: bool = false
    let mut has_colon: bool = false
    let mut has_text: bool = false
    let mut index: usize = 0
    while index < line.tokens.length() {
        match line.tokens⁅index⁆.kind {
            case Arrow:
                has_arrow = true
            case SeqArrow:
                has_seq_arrow = true
            case LBracket:
                has_bracket = true
            case Colon:
                has_colon = true
            case Text:
                has_text = true
            else:
                ()
        }
        index = index + 1
    }

    let mut shaped: bool = false
    if has_text && has_arrow {
        shaped = true
    }
    if has_text && has_bracket {
        shaped = true
    }
    if has_text && has_seq_arrow && has_colon {
        shaped = true
    }
    if ordinal == 0 && has_text {
        shaped = true
    }
    if shaped {
        return new_syntax_node(NodeStatement, mermaid_line_width(line), children)
    }
    return new_syntax_poison(mermaid_line_width(line), children, "statement outside the supported mermaid subset")
}

micro mermaid_parse_stream(stream: TokenStream<MermaidTokenKind>) -> DataOutcome<SyntaxTree<MermaidTokenKind, MermaidTokenKind>> {
    let mut diagnostics: ArrayList<Diagnostic> = ArrayList::new(0)
    let lines: [MermaidLine] = mermaid_fold_lines(stream)
    let mut statements: ArrayList<SyntaxNode<MermaidTokenKind, MermaidTokenKind>> = ArrayList::new(0)
    let mut index: usize = 0
    while index < lines.length() {
        let statement: SyntaxNode<MermaidTokenKind, MermaidTokenKind> = mermaid_fold_statement(lines⁅index⁆, statements.length())
        match statement {
            case Poison(_, _, _):
                diagnostics.push(mermaid_diagnostic(ParseUnexpectedStatement, new_span(0, mermaid_node_length([statement]))))
            else:
                ()
        }
        statements.push(statement)
        index = index + 1
    }

    let mut children: ArrayList<SyntaxNode<MermaidTokenKind, MermaidTokenKind>> = ArrayList::new(0)
    let mut header_done: bool = false
    let mut index2: usize = 0
    while index2 < statements.length() {
        let statement: SyntaxNode<MermaidTokenKind, MermaidTokenKind> = statements⁅index2⁆
        let mut is_comment: bool = false
        match statement {
            case Node(NodeComment, _, _):
                is_comment = true
            else:
                is_comment = false
        }
        if !header_done && !is_comment {
            match statement {
                case Node(kind, _, payload_children):
                    children.push(new_syntax_node(NodeHeader, syntax_node_length(statement), payload_children))
                else:
                    children.push(statement)
            }
            header_done = true
        } else {
            children.push(statement)
        }
        index2 = index2 + 1
    }

    let root: SyntaxNode<MermaidTokenKind, MermaidTokenKind> = new_syntax_node(
        NodeDiagram,
        mermaid_node_length(children.to_array()),
        children.to_array()
    )
    if diagnostics.length() > 0 {
        return data_outcome_partial(new_syntax_tree(root), diagnostics.to_array())
    }
    return data_outcome_of(new_syntax_tree(root))
}

private micro mermaid_bind_view(tree: SyntaxTree<MermaidTokenKind, MermaidTokenKind>, source: TextSource) -> Option<SyntaxTreeView<MermaidTokenKind, MermaidTokenKind>> {
    return new_syntax_tree_view(syntax_tree_with_source(tree, source), source)
}

micro mermaid_parse_source(source: TextSource) -> DataOutcome<SyntaxTreeView<MermaidTokenKind, MermaidTokenKind>> {
    match mermaid_lex(source) {
        case Fine(stream):
            match mermaid_parse_stream(stream) {
                case Fine(tree):
                    match mermaid_bind_view(tree, source) {
                        case Some(view):
                            return data_outcome_of(view)
                        case None:
                            return data_outcome_failed::<SyntaxTreeView<MermaidTokenKind, MermaidTokenKind>>([
                                mermaid_diagnostic(ParseUnexpectedStatement, new_span(0, 0))
                            ])
                    }
                case Partial(tree, inner):
                    match mermaid_bind_view(tree, source) {
                        case Some(view):
                            return data_outcome_partial(view, inner)
                        case None:
                            return data_outcome_failed::<SyntaxTreeView<MermaidTokenKind, MermaidTokenKind>>(inner)
                    }
                case Failed(inner):
                    return data_outcome_failed::<SyntaxTreeView<MermaidTokenKind, MermaidTokenKind>>(inner)
            }
        case Partial(stream, diagnostics):
            match mermaid_parse_stream(stream) {
                case Fine(tree):
                    match mermaid_bind_view(tree, source) {
                        case Some(view):
                            return data_outcome_partial(view, diagnostics)
                        case None:
                            return data_outcome_failed::<SyntaxTreeView<MermaidTokenKind, MermaidTokenKind>>(diagnostics)
                    }
                case Partial(tree, inner):
                    match mermaid_bind_view(tree, source) {
                        case Some(view):
                            return data_outcome_partial(view, inner)
                        case None:
                            return data_outcome_failed::<SyntaxTreeView<MermaidTokenKind, MermaidTokenKind>>(inner)
                    }
                case Failed(inner):
                    return data_outcome_failed::<SyntaxTreeView<MermaidTokenKind, MermaidTokenKind>>(inner)
            }
        case Failed(diagnostics):
            return data_outcome_failed::<SyntaxTreeView<MermaidTokenKind, MermaidTokenKind>>(diagnostics)
    }
}
