namespace document.mermaid;

using std.data.text::{SyntaxNode, syntax_node_length};
using std.data.text.mermaid::{MermaidTokenKind, Space, Text};
using std.diagnostic::{Diagnostic, Span, new_span};
using document.plot::{PlotDecl, PlotEdge};

# 语义段：语法树 -> `MermaidDiagram`。词素按节点相对起点 + 叶子宽度从源切回；
# 不重扫字符串、不复制第二套 token 表。header 决定图类（`graph TD/TB`、
# `flowchart TD/TB`、`sequenceDiagram`）；不支持的 header 记
# `mermaid.build.unsupported_header` 并 `Failed`。语句级失败在语法段已登记；
# builder 对 `Poison` 子树跳过不补。节点登记：首次出现定身份；带标签规格后写覆盖标签。

# 语句内可见叶子（相对语句节点起点的区间）。
structure MermaidLeaf {
    kind: MermaidTokenKind
    start: usize
    end: usize
}

structure MermaidBuildState {
    text: utf8
    diagnostics: [Diagnostic]
    origin: usize
}

micro mermaid_lexeme(state: MermaidBuildState, leaf: MermaidLeaf) -> utf8 {
    return state.text.byte_slice(state.origin + leaf.start, leaf.end - leaf.start)
}

micro mermaid_node_span(node: SyntaxNode<MermaidTokenKind, MermaidTokenKind>, state: MermaidBuildState) -> Span {
    return new_span(state.origin, state.origin + syntax_node_length(node))
}

micro mermaid_diagnose(state: MermaidBuildState, kind: MermaidDiagnostic, span: Span) -> MermaidBuildState {
    return MermaidBuildState {
        text: state.text,
        diagnostics: push(state.diagnostics, mermaid_diagnostic(kind, span)),
        origin: state.origin
    }
}

micro mermaid_collect_leaves(children: [SyntaxNode<MermaidTokenKind, MermaidTokenKind>], offset: usize, acc: [MermaidLeaf]) -> [MermaidLeaf] {
    let mut out: [MermaidLeaf] = acc
    let mut running_offset: usize = offset
    let mut index: usize = 0
    while index < children.length() {
        match children⁅index⁆ {
            case Token(kind, width):
                out = push(out, MermaidLeaf { kind: kind, start: running_offset, end: running_offset + width })
                running_offset = running_offset + width
            case Node(_, _, node_children):
                out = mermaid_collect_leaves(node_children, running_offset, out)
                running_offset = running_offset + syntax_node_length(children⁅index⁆)
            case Poison(_, poison_children, _):
                out = mermaid_collect_leaves(poison_children, running_offset, out)
                running_offset = running_offset + syntax_node_length(children⁅index⁆)
            case Missing(_, _):
                running_offset = running_offset + syntax_node_length(children⁅index⁆)
        }
        index = index + 1
    }
    return out
}

micro mermaid_statement_leaves(node: SyntaxNode<MermaidTokenKind, MermaidTokenKind>) -> [MermaidLeaf] {
    match node {
        case Node(_, _, children):
            return mermaid_collect_leaves(children, 0, [])
        case Poison(_, children, _):
            return mermaid_collect_leaves(children, 0, [])
        else:
            return []
    }
}

# 语句可见词素拼接（`Space` 折叠为单个空格）。
micro mermaid_join_lexemes(leaves: [MermaidLeaf], state: MermaidBuildState) -> utf8 {
    let mut out: utf8 = ""
    let mut spaced: bool = false
    let mut index: usize = 0
    while index < leaves.length() {
        match leaves⁅index⁆.kind {
            case Space:
                spaced = true
            else:
                if out.length() > 0 && spaced {
                    out = out + " "
                }
                out = out + mermaid_lexeme(state, leaves⁅index⁆)
                spaced = false
        }
        index = index + 1
    }
    return out
}

# 语句的 `Text` 片段列表（忽略其他叶子）。
micro mermaid_text_words(leaves: [MermaidLeaf], state: MermaidBuildState) -> [utf8] {
    let mut out: [utf8] = []
    let mut index: usize = 0
    while index < leaves.length() {
        match leaves⁅index⁆.kind {
            case Text:
                out = push(out, mermaid_lexeme(state, leaves⁅index⁆))
            else:
                out = out
        }
        index = index + 1
    }
    return out
}
