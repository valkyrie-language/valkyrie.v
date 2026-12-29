namespace std.data.text.tex;

using std.collection.{ArrayList};
using std.data.text.{DataToken, SyntaxNode, TokenStream, new_syntax_node, new_syntax_missing};
using std.diagnostic.{Span, new_span};
using std.types.{Option};

# 环境与伸缩括号的语法段（`tex_parse_atom` 的下挂实现）。
#
# 环境：`\begin{name}` + 行/单元内容（`\\` 分行、`&` 分单元）+ `\end{name}`；
# 未闭合以 `Missing` 占位并登记 `tex.parse.unclosed_environment`。
# 伸缩括号：`\left X ... \right Y`；未闭合登记 `tex.parse.unclosed_delimiter`。

micro tex_parse_delimited(tokens: TokenStream<TexTokenKind>, state: TexParseState, depth: usize) -> TexOut {
    let left_command: DataToken<TexTokenKind> = tex_peek(state).unwrap()
    let mut current: TexParseState = tex_consume(state)
    let mut children: ArrayList<SyntaxNode<TexTokenKind, TexTokenKind>> = ArrayList::new(0)
    children.push(tex_token_node(left_command))

    # 左定界符：单个符号原子（缺失即 Missing）。
    let left: TexOut = tex_parse_atom(tokens, current, depth)
    children.push(left.node)
    current = left.state

    # 内容：直到 RightCommand 或源末。
    let mut running: bool = true
    let mut content: ArrayList<SyntaxNode<TexTokenKind, TexTokenKind>> = ArrayList::new(0)
    while running {
        let maybe: Option<DataToken<TexTokenKind>> = tex_peek(current)
        if maybe.is_none() {
            running = false
        } else {
            match maybe.unwrap().kind {
                case RightCommand:
                    running = false
                else:
                    let item: TexOut = tex_parse_item(tokens, current, depth)
                    content.push(item.node)
                    current = item.state
            }
        }
    }
    children.push(new_syntax_node(NodeRow, tex_node_length(content.to_array()), content.to_array()))

    let right_probe: Option<DataToken<TexTokenKind>> = tex_peek(current)
    if right_probe.is_some() {
        match right_probe.unwrap().kind {
            case RightCommand:
                children.push(tex_token_node(right_probe.unwrap()))
                current = tex_consume(current)
                let right: TexOut = tex_parse_atom(tokens, current, depth)
                children.push(right.node)
                current = right.state
            else:
                current = current
        }
    }

    if tex_last_is_right(children.to_array()) {
        let delimited: SyntaxNode<TexTokenKind, TexTokenKind> = new_syntax_node(
            NodeDelimited, tex_node_length(children.to_array()), children.to_array()
        )
        return tex_out(delimited, current)
    }
    current = tex_diagnose(current, ParseUnclosedDelimiter, new_span(0, 0))
    children.push(new_syntax_missing(0, "right delimiter expected"))
    let delimited: SyntaxNode<TexTokenKind, TexTokenKind> = new_syntax_node(
        NodeDelimited, tex_node_length(children.to_array()), children.to_array()
    )
    return tex_out(delimited, current)
}

micro tex_last_is_right(children: [SyntaxNode<TexTokenKind, TexTokenKind>]) -> bool {
    if children.length() == 0 {
        return false
    }
    match children⁅children.length() - 1⁆ {
        case Node(NodeAtom, _, _):
            return true
        else:
            return false
    }
}

micro tex_parse_environment(tokens: TokenStream<TexTokenKind>, state: TexParseState, depth: usize) -> TexOut {
    let begin_command: DataToken<TexTokenKind> = tex_peek(state).unwrap()
    let mut current: TexParseState = tex_consume(state)
    let mut children: ArrayList<SyntaxNode<TexTokenKind, TexTokenKind>> = ArrayList::new(0)
    children.push(tex_token_node(begin_command))
    let name: TexOut = tex_parse_atom(tokens, current, depth)
    children.push(name.node)
    current = name.state

    let mut running: bool = true
    while running {
        let maybe: Option<DataToken<TexTokenKind>> = tex_peek(current)
        if maybe.is_none() {
            running = false
        } else {
            match maybe.unwrap().kind {
                case EndCommand:
                    running = false
                case DoubleBackslash:
                    children.push(tex_token_node(maybe.unwrap()))
                    current = tex_consume(current)
                else:
                    let row: TexOut = tex_parse_env_row(tokens, current, depth)
                    children.push(row.node)
                    current = row.state
            }
        }
    }

    let end_probe: Option<DataToken<TexTokenKind>> = tex_peek(current)
    if end_probe.is_some() {
        children.push(tex_token_node(end_probe.unwrap()))
        current = tex_consume(current)
        let end_name: TexOut = tex_parse_atom(tokens, current, depth)
        children.push(end_name.node)
        current = end_name.state
    } else {
        current = tex_diagnose(current, ParseUnclosedEnvironment, new_span(0, 0))
        children.push(new_syntax_missing(0, "end command expected"))
    }
    let env: SyntaxNode<TexTokenKind, TexTokenKind> = new_syntax_node(
        NodeEnvironment, tex_node_length(children.to_array()), children.to_array()
    )
    return tex_out(env, current)
}

# 环境行：`&` 分单元、`\\` 在行级由调用方推进；行内容解析到分隔符或行末。
micro tex_parse_env_row(tokens: TokenStream<TexTokenKind>, state: TexParseState, depth: usize) -> TexOut {
    let mut current: TexParseState = state
    let mut cells: ArrayList<SyntaxNode<TexTokenKind, TexTokenKind>> = ArrayList::new(0)
    let mut running: bool = true
    while running {
        let cell: TexOut = tex_parse_env_cell(tokens, current, depth)
        cells.push(cell.node)
        current = cell.state
        let maybe: Option<DataToken<TexTokenKind>> = tex_peek(current)
        let mut more: bool = false
        if maybe.is_some() {
            match maybe.unwrap().kind {
                case Ampersand:
                    more = true
                else:
                    more = false
            }
        }
        if more {
            let amp: Option<DataToken<TexTokenKind>> = tex_peek(current)
            if amp.is_some() {
                cells.push(tex_token_node(amp.unwrap()))
            }
            current = tex_consume(current)
        } else {
            running = false
        }
    }
    let row: SyntaxNode<TexTokenKind, TexTokenKind> = new_syntax_node(
        NodeEnvRow, tex_node_length(cells.to_array()), cells.to_array()
    )
    return tex_out(row, current)
}

micro tex_parse_env_cell(tokens: TokenStream<TexTokenKind>, state: TexParseState, depth: usize) -> TexOut {
    let mut current: TexParseState = state
    let mut children: ArrayList<SyntaxNode<TexTokenKind, TexTokenKind>> = ArrayList::new(0)
    let mut running: bool = true
    while running {
        let maybe: Option<DataToken<TexTokenKind>> = tex_peek(current)
        if maybe.is_none() {
            running = false
        } else {
            match maybe.unwrap().kind {
                case Ampersand:
                    running = false
                case DoubleBackslash:
                    running = false
                case EndCommand:
                    running = false
                else:
                    let item: TexOut = tex_parse_item(tokens, current, depth)
                    children.push(item.node)
                    current = item.state
            }
        }
    }
    let cell: SyntaxNode<TexTokenKind, TexTokenKind> = new_syntax_node(
        NodeEnvCell, tex_node_length(children.to_array()), children.to_array()
    )
    return tex_out(cell, current)
}
