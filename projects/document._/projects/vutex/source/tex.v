namespace vutex;

using std.collection::{HashMap};
using std.data::{DataOutcome, data_outcome_diagnostics, data_outcome_failed, data_outcome_partial, data_outcome_value_or};
using std.data.text::{SyntaxNode, SyntaxTreeView, TextSource, syntax_node_length, syntax_tree_view_root};
using std.data.text.tex::{
    TexTokenKind, tex_parse_source,
    NodeRoot, NodeRow, NodeGroup, NodeAtom, NodeFrac, NodeSqrt, NodeScripts,
    NodeBigOp, NodeDelimited, NodeEnvironment, NodeEnvRow, NodeEnvCell,
    Command, Symbol, Illegal, Sup, Sub
};
using std.diagnostic::{Diagnostic, Span, new_span};
using vutex::{MathNode, math_aligned, math_big_op, math_delimited, math_frac, math_matrix, math_row, math_scripts, math_sqrt, math_symbol};

# 语义段：语法树 -> `vutex::MathNode`。词素按节点相对起点 + 叶子宽度从源切回；
# 不重扫字符串、不复制第二套 token 表。映射规则：`Space` trivia 丢弃（TeX 空白
# 不表义）；`Illegal` 原样映射为可见符号（诊断已在词法段登记）；`Missing`/
# `Poison` 子树跳过（诊断已在语法段登记）；未知命令映射为命令名符号并登记
# `tex.build.unknown_command`（Warning，内容可见可降级）。希腊字母命令映射字形。

# 希腊字母命令 → 字形：表驱动（数据而非控制流）。
micro tex_greek_table() -> HashMap<utf8, utf8> {
    let mut table: HashMap<utf8, utf8> = HashMap::new(32)
    table.insert("alpha", "α")
    table.insert("beta", "β")
    table.insert("gamma", "γ")
    table.insert("delta", "δ")
    table.insert("epsilon", "ε")
    table.insert("zeta", "ζ")
    table.insert("eta", "η")
    table.insert("theta", "θ")
    table.insert("iota", "ι")
    table.insert("kappa", "κ")
    table.insert("lambda", "λ")
    table.insert("mu", "μ")
    table.insert("nu", "ν")
    table.insert("xi", "ξ")
    table.insert("pi", "π")
    table.insert("rho", "ρ")
    table.insert("sigma", "σ")
    table.insert("tau", "τ")
    table.insert("upsilon", "υ")
    table.insert("phi", "φ")
    table.insert("chi", "χ")
    table.insert("psi", "ψ")
    table.insert("omega", "ω")
    return table
}

micro tex_greek_glyph(name: utf8) -> Option<utf8> {
    return tex_greek_table().get(name)
}

structure TexBuildState {
    text: utf8
    diagnostics: [Diagnostic]
    origin: usize
}

structure TexMapOut {
    state: TexBuildState
    has_value: bool
    node: Option<MathNode>
}

micro tex_map_none(state: TexBuildState) -> TexMapOut {
    return TexMapOut {
        state: state,
        has_value: false,
        node: None
    }
}

micro tex_map_some(state: TexBuildState, node: MathNode) -> TexMapOut {
    return TexMapOut {
        state: state,
        has_value: true,
        node: Some(node)
    }
}

micro tex_lexeme(state: TexBuildState, width: usize) -> utf8 {
    return state.text.byte_slice(state.origin, width)
}

micro tex_span(state: TexBuildState, width: usize) -> Span {
    return new_span(state.origin, state.origin + width)
}

micro tex_diagnose(state: TexBuildState, kind: TexDiagnostic, span: Span) -> TexBuildState {
    return TexBuildState {
        text: state.text,
        diagnostics: push(state.diagnostics, tex_diagnostic(kind, span)),
        origin: state.origin
    }
}

# 第 `index` 个子节点的状态：起点为前置兄弟宽度之和。
micro tex_child_state(state: TexBuildState, children: [SyntaxNode<TexTokenKind, TexTokenKind>], index: usize) -> TexBuildState {
    let mut offset: usize = state.origin
    let mut running: usize = 0
    while running < index {
        offset = offset + syntax_node_length(children⁅running⁆)
        running = running + 1
    }
    return TexBuildState {
        text: state.text,
        diagnostics: state.diagnostics,
        origin: offset
    }
}

micro tex_build_children(children: [SyntaxNode<TexTokenKind, TexTokenKind>], state: TexBuildState) -> [MathNode] {
    let mut out: [MathNode] = []
    let mut current: TexBuildState = state
    let mut index: usize = 0
    while index < children.length() {
        let child_state: TexBuildState = tex_child_state(state, children, index)
        let mapped: TexMapOut = tex_build_node(children⁅index⁆, child_state)
        current = mapped.state
        if mapped.has_value {
            out = push(out, mapped.node.unwrap())
        }
        index = index + 1
    }
    return out
}

# 子节点映射（缺席/占位即空行）；诊断经 `TexBuildState` 线程化，不丢。
micro tex_build_child_or_empty(children: [SyntaxNode<TexTokenKind, TexTokenKind>], index: usize, state: TexBuildState) -> TexMapOut {
    if index >= children.length() {
        return tex_map_some(state, math_row([]))
    }
    let child_state: TexBuildState = tex_child_state(state, children, index)
    let mapped: TexMapOut = tex_build_node(children⁅index⁆, child_state)
    if mapped.has_value {
        return mapped
    }
    return tex_map_some(mapped.state, math_row([]))
}

micro tex_build_node(node: SyntaxNode<TexTokenKind, TexTokenKind>, state: TexBuildState) -> TexMapOut {
    match node {
        case Node(kind, _, children):
            match kind {
                case NodeRoot:
                    return tex_map_some(state, math_row(tex_build_children(children, state)))
                case NodeRow:
                    return tex_map_some(state, math_row(tex_build_children(children, state)))
                case NodeGroup:
                    return tex_map_some(state, math_row(tex_build_children(children, state)))
                case NodeAtom:
                    return tex_build_atom(children, state)
                case NodeFrac:
                    return tex_build_frac(children, state)
                case NodeSqrt:
                    return tex_build_sqrt(children, state)
                case NodeScripts:
                    return tex_build_scripts(children, state)
                case NodeBigOp:
                    return tex_map_some(state, math_big_op("∑", [], []))
                case NodeDelimited:
                    return tex_build_delimited(children, state)
                case NodeEnvironment:
                    return tex_build_environment(children, state)
                case NodeEnvRow:
                    return tex_map_some(state, math_row(tex_build_children(children, state)))
                case NodeEnvCell:
                    return tex_map_some(state, math_row(tex_build_children(children, state)))
                else:
                    return tex_map_none(state)
            }
        case Token(kind, width):
            match kind {
                case Illegal:
                    return tex_map_some(state, math_symbol(tex_lexeme(state, width)))
                else:
                    return tex_map_none(state)
            }
        case Missing(_, _):
            return tex_map_none(state)
        case Poison(_, _, _):
            return tex_map_none(state)
    }
}

micro tex_build_atom(children: [SyntaxNode<TexTokenKind, TexTokenKind>], state: TexBuildState) -> TexMapOut {
    if children.length() == 0 {
        return tex_map_none(state)
    }
    let child_state: TexBuildState = tex_child_state(state, children, 0)
    match children⁅0⁆ {
        case Token(kind, width):
            match kind {
                case Command:
                    let lexeme: utf8 = tex_lexeme(child_state, width)
                    let name: utf8 = lexeme.byte_slice(1, width - 1)
                    let glyph: Option<utf8> = tex_greek_glyph(name)
                    if glyph.is_some() {
                        return tex_map_some(state, math_symbol(glyph.unwrap()))
                    }
                    let diagnosed: TexBuildState = tex_diagnose(child_state, BuildUnknownCommand, tex_span(child_state, width))
                    return tex_map_some(diagnosed, math_symbol(name))
                case Symbol:
                    return tex_map_some(state, math_symbol(tex_lexeme(child_state, width)))
                else:
                    return tex_map_none(state)
            }
        else:
            return tex_map_none(state)
    }
}

micro tex_build_frac(children: [SyntaxNode<TexTokenKind, TexTokenKind>], state: TexBuildState) -> TexMapOut {
    let numerator: TexMapOut = tex_build_child_or_empty(children, 1, state)
    let denominator: TexMapOut = tex_build_child_or_empty(children, 2, numerator.state)
    return tex_map_some(denominator.state, math_frac(numerator.node.unwrap(), denominator.node.unwrap()))
}

micro tex_build_sqrt(children: [SyntaxNode<TexTokenKind, TexTokenKind>], state: TexBuildState) -> TexMapOut {
    let radicand: TexMapOut = tex_build_child_or_empty(children, 1, state)
    return tex_map_some(radicand.state, math_sqrt(radicand.node.unwrap()))
}

# 脚本链：基项后跟 `Token(Sup/Sub)` + 原子对；`Poison`（同槽重复）跳过。
micro tex_build_scripts(children: [SyntaxNode<TexTokenKind, TexTokenKind>], state: TexBuildState) -> TexMapOut {
    if children.length() == 0 {
        return tex_map_none(state)
    }
    let base_out: TexMapOut = tex_build_child_or_empty(children, 0, state)
    let base: MathNode = base_out.node.unwrap()
    let mut current: TexBuildState = base_out.state
    let mut superscript: [MathNode] = []
    let mut subscript: [MathNode] = []
    let mut index: usize = 1
    while index < children.length() {
        let mut slot: usize = 0
        let child_state: TexBuildState = tex_child_state(state, children, index)
        match children⁅index⁆ {
            case Token(kind, _):
                match kind {
                    case Sup:
                        slot = 1
                    case Sub:
                        slot = 2
                    else:
                        slot = 0
                }
            else:
                slot = 0
        }
        if slot > 0 && index + 1 < children.length() {
            let script: TexMapOut = tex_build_child_or_empty(children, index + 1, current)
            current = script.state
            if slot == 1 && superscript.length() == 0 {
                superscript = push(superscript, script.node.unwrap())
            }
            if slot == 2 && subscript.length() == 0 {
                subscript = push(subscript, script.node.unwrap())
            }
            index = index + 2
        } else {
            index = index + 1
        }
    }
    if superscript.length() == 0 && subscript.length() == 0 {
        return tex_map_some(current, base)
    }
    # 大算子的上下限：基项是 `NodeBigOp` 时按上下限承载，不按肩标。
    let mut base_is_big_op: bool = false
    match children⁅0⁆ {
        case Node(kind, _, _):
            match kind {
                case NodeBigOp:
                    base_is_big_op = true
                else:
                    base_is_big_op = false
            }
        else:
            base_is_big_op = false
    }
    if base_is_big_op {
        return tex_map_some(current, math_big_op("∑", subscript, superscript))
    }
    return tex_map_some(current, math_scripts(base, superscript, subscript))
}

# 伸缩括号：children = [Token(LeftCommand), 左定界原子, NodeRow 内容, Token(RightCommand), 右定界原子]。
micro tex_build_delimited(children: [SyntaxNode<TexTokenKind, TexTokenKind>], state: TexBuildState) -> TexMapOut {
    let mut left: utf8 = "("
    let mut right: utf8 = ")"
    let mut content: [MathNode] = []
    let mut current: TexBuildState = state
    let left_out: TexMapOut = tex_build_child_or_empty(children, 1, current)
    current = left_out.state
    match left_out.node.unwrap() {
        case MathSymbol(payload):
            left = payload
        else:
            left = "("
    }
    let mut content_index: usize = 2
    if children.length() > 2 {
        let content_state: TexBuildState = tex_child_state(state, children, 2)
        let content_out: TexMapOut = tex_build_node(children⁅2⁆, content_state)
        current = content_out.state
        if content_out.has_value {
            content = [content_out.node.unwrap()]
        }
    }
    if children.length() > 4 {
        let right_out: TexMapOut = tex_build_child_or_empty(children, 4, current)
        current = right_out.state
        match right_out.node.unwrap() {
            case MathSymbol(payload):
                right = payload
            else:
                right = ")"
        }
    }
    if content.length() == 0 {
        return tex_map_some(current, math_delimited(left, right, []))
    }
    match content⁅0⁆ {
        case MathRow(payload):
            return tex_map_some(current, math_delimited(left, right, payload))
        else:
            return tex_map_some(current, math_delimited(left, right, content))
    }
}

# 环境名：编组内符号词素的原样拼接。
micro tex_group_name(node: SyntaxNode<TexTokenKind, TexTokenKind>, state: TexBuildState) -> utf8 {
    match node {
        case Node(_, _, children):
            let mut out: utf8 = ""
            let mut index: usize = 0
            while index < children.length() {
                let child_state: TexBuildState = tex_child_state(state, children, index)
                out = out + tex_group_name(children⁅index⁆, child_state)
                index = index + 1
            }
            return out
        case Token(kind, width):
            match kind {
                case Symbol:
                    return tex_lexeme(state, width)
                else:
                    return ""
            }
        else:
            return ""
    }
}

# 环境：`matrix`/`aligned` 映射为网格；未知名登记 `tex.build.unknown_environment`
# （Warning）并按矩阵网格降级（内容可见）。
micro tex_build_environment(children: [SyntaxNode<TexTokenKind, TexTokenKind>], state: TexBuildState) -> TexMapOut {
    let name: utf8 = if children.length() > 1 {
        let group_state: TexBuildState = tex_child_state(state, children, 1)
        tex_group_name(children⁅1⁆, group_state)
    } else {
        ""
    }
    let mut current: TexBuildState = state
    let mut rows: [[MathNode]] = []
    let mut index: usize = 2
    while index < children.length() {
        let row_state: TexBuildState = tex_child_state(state, children, index)
        match children⁅index⁆ {
            case Node(kind, _, row_children):
                match kind {
                    case NodeEnvRow:
                        let mut cells: [MathNode] = []
                        let mut cell_index: usize = 0
                        while cell_index < row_children.length() {
                            match row_children⁅cell_index⁆ {
                                case Node(cell_kind, _, _):
                                    match cell_kind {
                                        case NodeEnvCell:
                                            let cell_state: TexBuildState = tex_child_state(row_state, row_children, cell_index)
                                            let cell_out: TexMapOut = tex_build_node(row_children⁅cell_index⁆, cell_state)
                                            current = cell_out.state
                                            if cell_out.has_value {
                                                cells = push(cells, cell_out.node.unwrap())
                                            }
                                        else:
                                            current = current
                                    }
                                else:
                                    current = current
                            }
                            cell_index = cell_index + 1
                        }
                        rows = push(rows, cells)
                    else:
                        current = current
                }
            else:
                current = current
        }
        index = index + 1
    }
    if name.equals("matrix") {
        return tex_map_some(current, math_matrix(rows))
    }
    if name.equals("aligned") {
        return tex_map_some(current, math_aligned(rows))
    }
    let first_state: TexBuildState = tex_child_state(state, children, 0)
    let diagnosed: TexBuildState = tex_diagnose(current, BuildUnknownEnvironment, tex_span(first_state, syntax_node_length(children⁅0⁆)))
    return tex_map_some(diagnosed, math_matrix(rows))
}

micro tex_build_view(view: SyntaxTreeView<TexTokenKind, TexTokenKind>) -> DataOutcome<MathNode> {
    let root: SyntaxNode<TexTokenKind, TexTokenKind> = syntax_tree_view_root(view)
    let state: TexBuildState = TexBuildState {
        text: view.source.text,
        diagnostics: [],
        origin: 0
    }
    let mapped: TexMapOut = tex_build_node(root, state)
    if mapped.has_value {
        return data_outcome_partial(mapped.node.unwrap(), mapped.state.diagnostics)
    }
    return data_outcome_partial(math_row([]), mapped.state.diagnostics)
}


micro tex_parse_document(source: TextSource) -> DataOutcome<MathNode> {
    let parsed: DataOutcome<SyntaxTreeView<TexTokenKind, TexTokenKind>> = tex_parse_source(source)
    let mut diagnostics: [Diagnostic] = data_outcome_diagnostics(parsed)
    let built: DataOutcome<MathNode> = match parsed {
        case Fine(view):
            tex_build_view(view)
        case Partial(view, inner):
            diagnostics = tex_concat_diagnostics(diagnostics, inner)
            tex_build_view(view)
        case Failed(inner):
            return data_outcome_failed(tex_concat_diagnostics(diagnostics, inner))
    }
    diagnostics = tex_concat_diagnostics(diagnostics, data_outcome_diagnostics(built))
    match built {
        case Fine(payload):
            return data_outcome_partial(payload.value, diagnostics)
        case Partial(payload):
            return data_outcome_partial(payload.value, diagnostics)
        case Failed(_):
            return data_outcome_failed(diagnostics)
    }
}

micro tex_concat_diagnostics(first: [Diagnostic], second: [Diagnostic]) -> [Diagnostic] {
    let mut out: [Diagnostic] = first
    let mut index: usize = 0
    while index < second.length() {
        out = push(out, second⁅index⁆)
        index = index + 1
    }
    return out
}
