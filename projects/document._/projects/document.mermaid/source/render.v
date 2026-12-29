namespace document.mermaid;

using std.data::{DataOutcome, data_outcome_diagnostics, data_outcome_failed, data_outcome_partial};
using std.data.text::{SyntaxTreeView, TextSource};
using std.data.text.mermaid::{mermaid_parse_source};
using std.diagnostic::{Diagnostic};
using document.plot::{plot_emit_svg, plot_flowchart, plot_sequence_full, plot_sequence_spec};

# 便捷管线：已绑定身份的源快照 -> SVG（解析 + 装配 + 布局 + 发射；诊断跨段聚合）。

micro mermaid_render_svg(source: TextSource) -> DataOutcome<utf8> {
    let parsed: DataOutcome<SyntaxTreeView<MermaidTokenKind, MermaidTokenKind>> = mermaid_parse_source(source)
    let mut diagnostics: [Diagnostic] = data_outcome_diagnostics(parsed)
    let built: DataOutcome<MermaidDiagram> = match parsed {
        case Fine(view):
            mermaid_build(view)
        case Partial(view, inner):
            diagnostics = mermaid_concat_diagnostics(diagnostics, inner)
            mermaid_build(view)
        case Failed(inner):
            return data_outcome_failed(mermaid_concat_diagnostics(diagnostics, inner))
    }
    diagnostics = mermaid_concat_diagnostics(diagnostics, data_outcome_diagnostics(built))
    match built {
        case Fine(payload):
            return data_outcome_partial(mermaid_emit(payload.value), diagnostics)
        case Partial(payload):
            return data_outcome_partial(mermaid_emit(payload.value), diagnostics)
        case Failed(_):
            return data_outcome_failed(diagnostics)
    }
}

micro mermaid_emit(diagram: MermaidDiagram) -> utf8 {
    match diagram {
        case MermaidFlowchart(payload):
            return plot_emit_svg(plot_flowchart(payload.nodes, payload.edges))
        case MermaidSequence(payload):
            return plot_emit_svg(plot_sequence_full(plot_sequence_spec(payload.participants, payload.events)))
    }
}

micro mermaid_concat_diagnostics(first: [Diagnostic], second: [Diagnostic]) -> [Diagnostic] {
    let mut out: [Diagnostic] = first
    let mut index: usize = 0
    while index < second.length() {
        out = push(out, second⁅index⁆)
        index = index + 1
    }
    return out
}
