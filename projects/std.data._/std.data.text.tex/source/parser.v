namespace std.data.text.tex;

using std.collection.{ArrayList};
using std.data::{DataOutcome, data_outcome_of, data_outcome_partial, data_outcome_failed};
using std.data.text.{
    DataToken, SyntaxNode, SyntaxTree, TextSource, TokenStream, TokenStreamCursor,
    new_syntax_node, new_syntax_token, new_syntax_missing, new_syntax_poison,
    new_syntax_tree, new_syntax_tree_view, syntax_tree_with_source, SyntaxTreeView,
    token_stream_cursor, syntax_node_length
};
using std.diagnostic.{Diagnostic, Span, new_span};
using std.types.{Option, Some, None};

# 语法段：`TokenStream<TexTokenKind>` -> 无损语法树
# （`SyntaxNode<TexTokenKind, TexTokenKind>`）。`Space` trivia 不进语法通道；`Illegal`
# 原样挂入。恢复语义：未闭合编组/环境/定界符以 `Missing` 占位；游离 `}`、悬空脚本、
# 缺原子、重复脚本槽、编组深度超限分别登记对应诊断；重复脚本槽后者挂 `Poison`。
# 节点只保存相对文本长度；绝对位置由绑定的 `TextSource` 视图累计得到。

structure TexParseState {
    cursor: TokenStreamCursor<TexTokenKind>
    diagnostics: ArrayList<Diagnostic>
}

structure TexOut {
    node: SyntaxNode<TexTokenKind, TexTokenKind>
    state: TexParseState
}

private micro tex_max_depth() -> usize {
    return 64
}

micro tex_out(node: SyntaxNode<TexTokenKind, TexTokenKind>, state: TexParseState) -> TexOut {
    return TexOut { node: node, state: state }
}

micro tex_token_width(token: DataToken<TexTokenKind>) -> usize {
    return token.span.end - token.span.start
}

micro tex_node_length(children: [SyntaxNode<TexTokenKind, TexTokenKind>]) -> usize {
    let mut total: usize = 0
    let mut index: usize = 0
    while index < children.length() {
        total = total + syntax_node_length(children⁅index⁆)
        index = index + 1
    }
    return total
}

micro tex_token_node(token: DataToken<TexTokenKind>) -> SyntaxNode<TexTokenKind, TexTokenKind> {
    return new_syntax_token(token.kind, tex_token_width(token))
}

micro tex_peek(state: TexParseState) -> Option<DataToken<TexTokenKind>> {
    return state.cursor.current()
}

micro tex_consume(state: TexParseState) -> TexParseState {
    let mut cursor: TokenStreamCursor<TexTokenKind> = state.cursor
    cursor.advance()
    return TexParseState { cursor: cursor, diagnostics: state.diagnostics }
}

micro tex_diagnose(state: TexParseState, kind: TexDiagnostic, span: Span) -> TexParseState {
    let mut diagnostics: ArrayList<Diagnostic> = state.diagnostics
    diagnostics.push(tex_diagnostic(kind, span))
    return TexParseState { cursor: state.cursor, diagnostics: diagnostics }
}

micro tex_kind_is_atom(kind: TexTokenKind) -> bool {
    match kind {
        case Command:
            return true
        case Symbol:
            return true
        else:
            return false
    }
}

# 单原子：编组 / 结构命令 / 环境 / 大算子 / 伸缩括号 / 普通原子；无法构成时产 `Missing`。
micro tex_parse_atom(tokens: TokenStream<TexTokenKind>, state: TexParseState, depth: usize) -> TexOut {
    let maybe: Option<DataToken<TexTokenKind>> = tex_peek(state)
    if maybe.is_none() {
        let missing: SyntaxNode<TexTokenKind, TexTokenKind> = new_syntax_missing(0, "atom expected at end of input")
        return tex_out(missing, tex_diagnose(state, ParseMissingAtom, new_span(0, 0)))
    }
    let token: DataToken<TexTokenKind> = maybe.unwrap()
    if tex_kind_is_atom(token.kind) {
        let atom: SyntaxNode<TexTokenKind, TexTokenKind> = new_syntax_node(
            NodeAtom, tex_token_width(token), [tex_token_node(token)]
        )
        return tex_out(atom, tex_consume(state))
    }
    match token.kind {
        case OpenBrace:
            return tex_parse_group(tokens, state, depth)
        case FracCommand:
            return tex_parse_frac(tokens, state, depth)
        case SqrtCommand:
            return tex_parse_sqrt(tokens, state, depth)
        case SumCommand:
            let op: SyntaxNode<TexTokenKind, TexTokenKind> = new_syntax_node(
                NodeBigOp, tex_token_width(token), [tex_token_node(token)]
            )
            return tex_out(op, tex_consume(state))
        case LeftCommand:
            return tex_parse_delimited(tokens, state, depth)
        case BeginCommand:
            return tex_parse_environment(tokens, state, depth)
        else:
            let missing: SyntaxNode<TexTokenKind, TexTokenKind> = new_syntax_missing(tex_token_width(token), "atom expected")
            return tex_out(missing, tex_diagnose(tex_consume(state), ParseMissingAtom, token.span))
    }
}

micro tex_parse_group(tokens: TokenStream<TexTokenKind>, state: TexParseState, depth: usize) -> TexOut {
    let open: DataToken<TexTokenKind> = tex_peek(state).unwrap()
    let mut current: TexParseState = tex_consume(state)
    if depth + 1 > tex_max_depth() {
        let mut poisoned: ArrayList<SyntaxNode<TexTokenKind, TexTokenKind>> = ArrayList::new(0)
        poisoned.push(tex_token_node(open))
        let mut inner_depth: usize = 1
        let mut running: bool = true
        while running {
            let maybe: Option<DataToken<TexTokenKind>> = tex_peek(current)
            if maybe.is_none() {
                running = false
            } else {
                let token: DataToken<TexTokenKind> = maybe.unwrap()
                poisoned.push(tex_token_node(token))
                current = tex_consume(current)
                match token.kind {
                    case OpenBrace:
                        inner_depth = inner_depth + 1
                    case CloseBrace:
                        inner_depth = inner_depth - 1
                        if inner_depth == 0 {
                            running = false
                        }
                    else:
                        inner_depth = inner_depth
                }
            }
        }
        current = tex_diagnose(current, ParseDepthExceeded, new_span(open.span.start, open.span.end))
        let poison: SyntaxNode<TexTokenKind, TexTokenKind> = new_syntax_poison(
            tex_node_length(poisoned.to_array()), poisoned.to_array(), "depth exceeded"
        )
        return tex_out(poison, current)
    }

    let row: TexOut = tex_parse_row(tokens, current, true, depth + 1)
    current = row.state
    let mut children: ArrayList<SyntaxNode<TexTokenKind, TexTokenKind>> = ArrayList::new(0)
    children.push(tex_token_node(open))
    children.push(row.node)

    let closing: Option<DataToken<TexTokenKind>> = tex_peek(current)
    if closing.is_some() {
        match closing.unwrap().kind {
            case CloseBrace:
                children.push(tex_token_node(closing.unwrap()))
                current = tex_consume(current)
            else:
                children.push(new_syntax_missing(0, "close brace expected"))
                current = tex_diagnose(current, ParseUnclosedGroup, new_span(0, 0))
        }
    } else {
        children.push(new_syntax_missing(0, "close brace expected"))
        current = tex_diagnose(current, ParseUnclosedGroup, new_span(0, 0))
    }
    let group: SyntaxNode<TexTokenKind, TexTokenKind> = new_syntax_node(
        NodeGroup, tex_node_length(children.to_array()), children.to_array()
    )
    return tex_out(group, current)
}

micro tex_parse_frac(tokens: TokenStream<TexTokenKind>, state: TexParseState, depth: usize) -> TexOut {
    let command: DataToken<TexTokenKind> = tex_peek(state).unwrap()
    let numerator: TexOut = tex_parse_atom(tokens, tex_consume(state), depth)
    let denominator: TexOut = tex_parse_atom(tokens, numerator.state, depth)
    let children: [SyntaxNode<TexTokenKind, TexTokenKind>] = [
        tex_token_node(command), numerator.node, denominator.node
    ]
    let frac: SyntaxNode<TexTokenKind, TexTokenKind> = new_syntax_node(
        NodeFrac, tex_node_length(children), children
    )
    return tex_out(frac, denominator.state)
}

micro tex_parse_sqrt(tokens: TokenStream<TexTokenKind>, state: TexParseState, depth: usize) -> TexOut {
    let command: DataToken<TexTokenKind> = tex_peek(state).unwrap()
    let radicand: TexOut = tex_parse_atom(tokens, tex_consume(state), depth)
    let children: [SyntaxNode<TexTokenKind, TexTokenKind>] = [tex_token_node(command), radicand.node]
    let sqrt: SyntaxNode<TexTokenKind, TexTokenKind> = new_syntax_node(
        NodeSqrt, tex_node_length(children), children
    )
    return tex_out(sqrt, radicand.state)
}

# 行解析：直到源末或（`in_group` 时）闭合花括号（闭合符由调用方消费）。
micro tex_parse_row(tokens: TokenStream<TexTokenKind>, state: TexParseState, in_group: bool, depth: usize) -> TexOut {
    let mut current: TexParseState = state
    let mut children: ArrayList<SyntaxNode<TexTokenKind, TexTokenKind>> = ArrayList::new(0)
    let mut running: bool = true
    while running {
        let maybe: Option<DataToken<TexTokenKind>> = tex_peek(current)
        if maybe.is_none() {
            running = false
        } else {
            let token: DataToken<TexTokenKind> = maybe.unwrap()
            match token.kind {
                case CloseBrace:
                    if in_group {
                        running = false
                    } else {
                        children.push(tex_token_node(token))
                        current = tex_diagnose(tex_consume(current), ParseStrayClose, token.span)
                    }
                case Sup:
                    children.push(tex_token_node(token))
                    current = tex_diagnose(tex_consume(current), ParseScriptWithoutBase, token.span)
                case Sub:
                    children.push(tex_token_node(token))
                    current = tex_diagnose(tex_consume(current), ParseScriptWithoutBase, token.span)
                case Illegal:
                    children.push(tex_token_node(token))
                    current = tex_consume(current)
                else:
                    let item: TexOut = tex_parse_item(tokens, current, depth)
                    children.push(item.node)
                    current = item.state
            }
        }
    }
    let row: SyntaxNode<TexTokenKind, TexTokenKind> = new_syntax_node(
        NodeRow, tex_node_length(children.to_array()), children.to_array()
    )
    return tex_out(row, current)
}

# 单项：原子加可选脚本链（可换序；同槽重复的后者挂 `Poison`）。
micro tex_parse_item(tokens: TokenStream<TexTokenKind>, state: TexParseState, depth: usize) -> TexOut {
    let base: TexOut = tex_parse_atom(tokens, state, depth)
    let mut current: TexParseState = base.state
    let mut has_sup: bool = false
    let mut has_sub: bool = false
    let mut children: ArrayList<SyntaxNode<TexTokenKind, TexTokenKind>> = ArrayList::new(0)
    children.push(base.node)
    let mut scripted: bool = false
    let mut scanning: bool = true
    while scanning {
        let maybe: Option<DataToken<TexTokenKind>> = tex_peek(current)
        let mut is_marker: bool = false
        let mut is_sup: bool = false
        if maybe.is_some() {
            match maybe.unwrap().kind {
                case Sup:
                    is_marker = true
                    is_sup = true
                case Sub:
                    is_marker = true
                    is_sup = false
                else:
                    is_marker = false
            }
        }
        if !is_marker {
            scanning = false
        } else {
            let marker: DataToken<TexTokenKind> = maybe.unwrap()
            let duplicate: bool = (is_sup && has_sup) || (!is_sup && has_sub)
            if is_sup {
                has_sup = true
            } else {
                has_sub = true
            }
            let script: TexOut = tex_parse_atom(tokens, tex_consume(current), depth)
            current = script.state
            scripted = true
            if duplicate {
                let poison_children: [SyntaxNode<TexTokenKind, TexTokenKind>] = [tex_token_node(marker), script.node]
                let poison: SyntaxNode<TexTokenKind, TexTokenKind> = new_syntax_poison(
                    tex_node_length(poison_children), poison_children, "duplicate script slot"
                )
                children.push(poison)
                current = tex_diagnose(current, ParseDuplicateScript, marker.span)
            } else {
                children.push(tex_token_node(marker))
                children.push(script.node)
            }
        }
    }
    if !scripted {
        return tex_out(base.node, current)
    }
    let scripts: SyntaxNode<TexTokenKind, TexTokenKind> = new_syntax_node(
        NodeScripts, tex_node_length(children.to_array()), children.to_array()
    )
    return tex_out(scripts, current)
}

micro tex_parse_stream(stream: TokenStream<TexTokenKind>) -> DataOutcome<SyntaxTree<TexTokenKind, TexTokenKind>> {
    let cursor: TokenStreamCursor<TexTokenKind> = token_stream_cursor(stream)
    let state: TexParseState = TexParseState { cursor: cursor, diagnostics: ArrayList::new(0) }
    let row: TexOut = tex_parse_row(stream, state, false, 0)
    let root_children: [SyntaxNode<TexTokenKind, TexTokenKind>] = [row.node]
    let root: SyntaxNode<TexTokenKind, TexTokenKind> = new_syntax_node(
        NodeRoot, tex_node_length(root_children), root_children
    )
    if row.state.diagnostics.length() > 0 {
        return data_outcome_partial(new_syntax_tree(root), row.state.diagnostics.to_array())
    }
    return data_outcome_of(new_syntax_tree(root))
}

private micro tex_bind_view(tree: SyntaxTree<TexTokenKind, TexTokenKind>, source: TextSource) -> Option<SyntaxTreeView<TexTokenKind, TexTokenKind>> {
    return new_syntax_tree_view(syntax_tree_with_source(tree, source), source)
}

micro tex_parse_source(source: TextSource) -> DataOutcome<SyntaxTreeView<TexTokenKind, TexTokenKind>> {
    match tex_lex(source) {
        case Fine(stream):
            match tex_parse_stream(stream) {
                case Fine(tree):
                    match tex_bind_view(tree, source) {
                        case Some(view):
                            return data_outcome_of(view)
                        case None:
                            return data_outcome_failed::<SyntaxTreeView<TexTokenKind, TexTokenKind>>([
                                tex_diagnostic(ParseMissingAtom, new_span(0, 0))
                            ])
                    }
                case Partial(tree, diagnostics):
                    match tex_bind_view(tree, source) {
                        case Some(view):
                            return data_outcome_partial(view, diagnostics)
                        case None:
                            return data_outcome_failed::<SyntaxTreeView<TexTokenKind, TexTokenKind>>(diagnostics)
                    }
                case Failed(diagnostics):
                    return data_outcome_failed::<SyntaxTreeView<TexTokenKind, TexTokenKind>>(diagnostics)
            }
        case Partial(stream, diagnostics):
            match tex_parse_stream(stream) {
                case Fine(tree):
                    match tex_bind_view(tree, source) {
                        case Some(view):
                            return data_outcome_partial(view, diagnostics)
                        case None:
                            return data_outcome_failed::<SyntaxTreeView<TexTokenKind, TexTokenKind>>(diagnostics)
                    }
                case Partial(tree, inner):
                    match tex_bind_view(tree, source) {
                        case Some(view):
                            return data_outcome_partial(view, diagnostics)
                        case None:
                            return data_outcome_failed::<SyntaxTreeView<TexTokenKind, TexTokenKind>>(inner)
                    }
                case Failed(inner):
                    return data_outcome_failed::<SyntaxTreeView<TexTokenKind, TexTokenKind>>(inner)
            }
        case Failed(diagnostics):
            return data_outcome_failed::<SyntaxTreeView<TexTokenKind, TexTokenKind>>(diagnostics)
    }
}
