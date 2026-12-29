namespace document.mermaid;

using std.data::{DataOutcome, data_outcome_failed, data_outcome_partial};
using std.data.text::{SyntaxNode, SyntaxTreeView, syntax_node_length, syntax_tree_view_root};
using std.data.text.mermaid::{MermaidTokenKind, NodeStatement, Arrow, SeqArrow, Colon};
using std.diagnostic::{new_span};
using document.plot::{PlotDecl, PlotEdge, PlotSeqEvent, SeqActivate, SeqDeactivate, SeqFrameBegin, SeqFrameElse, SeqFrameEnd, SeqMessage, SeqNote, plot_decl_clustered, plot_edge_full, plot_flowchart, plot_sequence_full, plot_sequence_spec};

# 图装配与便捷管线。header 词定图类：`graph TD/TB`、`flowchart TD/TB`、
# `sequenceDiagram`；不支持即 `Failed`（`mermaid.build.unsupported_header`）。
# sequence 语句：`participant X [as Label]` 与 `A->>B: message`。

structure MermaidDiagramOut {
    state: MermaidBuildState
    has_value: bool
    diagram: Option<MermaidDiagram>
}

micro mermaid_header_words(node: SyntaxNode<MermaidTokenKind, MermaidTokenKind>, state: MermaidBuildState) -> [utf8] {
    return mermaid_text_words(mermaid_statement_leaves(node), state)
}

micro mermaid_build(view: SyntaxTreeView<MermaidTokenKind, MermaidTokenKind>) -> DataOutcome<MermaidDiagram> {
    let root: SyntaxNode<MermaidTokenKind, MermaidTokenKind> = syntax_tree_view_root(view)
    let state: MermaidBuildState = MermaidBuildState {
        text: view.source.text,
        diagnostics: [],
        origin: 0
    }
    let out: MermaidDiagramOut = mermaid_build_diagram(root, state)
    if out.has_value {
        return data_outcome_partial(out.diagram.unwrap(), out.state.diagnostics)
    }
    return data_outcome_failed(out.state.diagnostics)
}

micro mermaid_build_diagram(node: SyntaxNode<MermaidTokenKind, MermaidTokenKind>, state: MermaidBuildState) -> MermaidDiagramOut {
    match node {
        case Node(_, _, children):
            if children.length() == 0 {
                let diagnosed: MermaidBuildState = mermaid_diagnose(state, BuildEmptyDiagram, new_span(0, 0))
                return MermaidDiagramOut {
                    state: diagnosed,
                    has_value: false,
                    diagram: None
                }
            }
            let header: SyntaxNode<MermaidTokenKind, MermaidTokenKind> = children⁅0⁆
            let words: [utf8] = mermaid_header_words(header, state)
            if words.length() == 0 {
                let diagnosed: MermaidBuildState = mermaid_diagnose(state, BuildUnsupportedHeaderEmpty, new_span(0, 0))
                return MermaidDiagramOut {
                    state: diagnosed,
                    has_value: false,
                    diagram: None
                }
            }
            let first: utf8 = words⁅0⁆
            if first.equals("sequenceDiagram") {
                return mermaid_build_sequence(children, state)
            }
            let mut is_flowchart: bool = false
            if first.equals("graph") || first.equals("flowchart") {
                is_flowchart = true
            }
            if is_flowchart && words.length() >= 2 && (words⁅1⁆.equals("TD") || words⁅1⁆.equals("TB")) {
                return mermaid_build_flowchart(children, state)
            }
            let diagnosed: MermaidBuildState = mermaid_diagnose(state, BuildUnsupportedHeaderSubset, new_span(0, 0))
            return MermaidDiagramOut {
                state: diagnosed,
                has_value: false,
                diagram: None
            }
        else:
            let diagnosed: MermaidBuildState = mermaid_diagnose(state, BuildMalformedCstRoot, new_span(0, 0))
            return MermaidDiagramOut {
                state: diagnosed,
                has_value: false,
                diagram: None
            }
    }
}

micro mermaid_remove_text(items: [utf8], index: usize) -> [utf8] {
    let mut out: [utf8] = []
    let mut position: usize = 0
    while position < items.length() {
        if position != index {
            out = push(out, items⁅position⁆)
        }
        position = position + 1
    }
    return out
}

micro mermaid_build_flowchart(children: [SyntaxNode<MermaidTokenKind, MermaidTokenKind>], state: MermaidBuildState) -> MermaidDiagramOut {
    let mut current: MermaidBuildState = state
    let mut decls: [PlotDecl] = []
    let mut edges: [PlotEdge] = []
    let mut cluster_stack: [utf8] = []
    let mut origin: usize = 0
    let mut index: usize = 1
    while index < children.length() {
        let child: SyntaxNode<MermaidTokenKind, MermaidTokenKind> = children⁅index⁆
        let stmt_state: MermaidBuildState = MermaidBuildState {
            text: current.text,
            diagnostics: current.diagnostics,
            origin: origin
        }
        let mut handled: bool = false
        match child {
            case Node(kind, _, _):
                match kind {
                    case NodeStatement:
                        handled = true
                        let leaves: [MermaidLeaf] = mermaid_statement_leaves(child)
                        let words: [utf8] = mermaid_text_words(leaves, stmt_state)
                        if words.length() > 0 && words⁅0⁆.equals("subgraph") {
                            if words.length() >= 2 {
                                cluster_stack = push(cluster_stack, words⁅1⁆)
                            } else {
                                cluster_stack = push(cluster_stack, "subgraph")
                            }
                        } else if words.length() == 1 && words⁅0⁆.equals("end") {
                            if cluster_stack.length() > 0 {
                                cluster_stack = mermaid_remove_text(cluster_stack, cluster_stack.length() - 1)
                            }
                        } else {
                            let spec: Option<MermaidEdgeSpec> = mermaid_interpret_flow_statement(leaves, stmt_state)
                            if spec.is_none() {
                                current = mermaid_diagnose(stmt_state, BuildMalformedStatement, mermaid_node_span(child, stmt_state))
                            } else {
                                let edge: MermaidEdgeSpec = spec.unwrap()
                                let cluster: utf8 = if cluster_stack.length() > 0 { cluster_stack⁅cluster_stack.length() - 1⁆ } else { "" }
                                decls = mermaid_register(decls, edge.source, cluster)
                                if edge.target.id.length() > 0 {
                                    decls = mermaid_register(decls, edge.target, cluster)
                                    edges = push(edges, plot_edge_full(edge.source.id, edge.target.id, edge.label, edge.bidirectional))
                                }
                                current = stmt_state
                            }
                        }
                    else:
                        handled = false
                }
            else:
                handled = false
        }
        if !handled {
            current = current
        }
        origin = origin + syntax_node_length(child)
        index = index + 1
    }
    return MermaidDiagramOut {
        state: current,
        has_value: true,
        diagram: Some(MermaidFlowchart {
            nodes: decls,
            edges: edges
        })
    }
}

micro mermaid_build_sequence(children: [SyntaxNode<MermaidTokenKind, MermaidTokenKind>], state: MermaidBuildState) -> MermaidDiagramOut {
    let mut current: MermaidBuildState = state
    let mut decls: [PlotDecl] = []
    let mut events: [PlotSeqEvent] = []
    let mut origin: usize = 0
    let mut index: usize = 1
    while index < children.length() {
        let child: SyntaxNode<MermaidTokenKind, MermaidTokenKind> = children⁅index⁆
        let stmt_state: MermaidBuildState = MermaidBuildState {
            text: current.text,
            diagnostics: current.diagnostics,
            origin: origin
        }
        match child {
            case Node(kind, _, _):
                match kind {
                    case NodeStatement:
                        let leaves: [MermaidLeaf] = mermaid_statement_leaves(child)
                        let words: [utf8] = mermaid_text_words(leaves, stmt_state)
                        if words.length() > 0 && words⁅0⁆.equals("participant") {
                            let participant: Option<MermaidNodeSpec> = mermaid_interpret_participant(leaves, stmt_state)
                            if participant.is_none() {
                                current = mermaid_diagnose(stmt_state, BuildMalformedParticipant, mermaid_node_span(child, stmt_state))
                            } else {
                                decls = mermaid_register(decls, participant.unwrap(), "")
                                current = stmt_state
                            }
                        } else if words.length() > 0 && words⁅0⁆.equals("activate") && words.length() >= 2 {
                            events = push(events, SeqActivate {
                                target: words⁅1⁆
                            })
                            decls = mermaid_register(decls, MermaidNodeSpec { id: words⁅1⁆, label: None, shape: None }, "")
                        } else if words.length() > 0 && words⁅0⁆.equals("deactivate") && words.length() >= 2 {
                            events = push(events, SeqDeactivate {
                                target: words⁅1⁆
                            })
                        } else if words.length() >= 4 && words⁅0⁆.equals("note") {
                            let event: Option<PlotSeqEvent> = mermaid_interpret_note(leaves, stmt_state)
                            if event.is_none() {
                                current = mermaid_diagnose(stmt_state, BuildMalformedNote, mermaid_node_span(child, stmt_state))
                            } else {
                                events = push(events, event.unwrap())
                                current = stmt_state
                            }
                        } else if words.length() > 0 && words⁅0⁆.equals("alt") {
                            let mut label: utf8 = ""
                            let mut word_index: usize = 1
                            while word_index < words.length() {
                                if word_index > 1 {
                                    label = label + " "
                                }
                                label = label + words⁅word_index⁆
                                word_index = word_index + 1
                            }
                            events = push(events, SeqFrameBegin {
                                label: "alt " + label
                            })
                        } else if words.length() > 0 && words⁅0⁆.equals("else") {
                            let mut label: utf8 = ""
                            let mut word_index: usize = 1
                            while word_index < words.length() {
                                if word_index > 1 {
                                    label = label + " "
                                }
                                label = label + words⁅word_index⁆
                                word_index = word_index + 1
                            }
                            events = push(events, SeqFrameElse {
                                label: label
                            })
                        } else if words.length() > 0 && words⁅0⁆.equals("end") {
                            events = push(events, SeqFrameEnd)
                        } else {
                            let message: Option<MermaidEdgeSpec> = mermaid_interpret_message(leaves, stmt_state)
                            if message.is_none() {
                                current = mermaid_diagnose(stmt_state, BuildMalformedMessage, mermaid_node_span(child, stmt_state))
                            } else {
                                let spec: MermaidEdgeSpec = message.unwrap()
                                decls = mermaid_register(decls, spec.source, "")
                                decls = mermaid_register(decls, spec.target, "")
                                events = push(events, SeqMessage {
                                    source: spec.source.id,
                                    target: spec.target.id,
                                    label: spec.label
                                })
                                current = stmt_state
                            }
                        }
                    else:
                        current = current
                }
            else:
                current = current
        }
        origin = origin + syntax_node_length(child)
        index = index + 1
    }
    return MermaidDiagramOut {
        state: current,
        has_value: true,
        diagram: Some(MermaidSequence {
            participants: decls,
            events: events
        })
    }
}

micro mermaid_interpret_participant(leaves: [MermaidLeaf], state: MermaidBuildState) -> Option<MermaidNodeSpec> {
    let word: Option<utf8> = mermaid_read_word(leaves, MermaidCursor { position: 1 }, state)
    if word.is_none() {
        return None
    }
    let mut label: Option<utf8> = None
    let words: [utf8] = mermaid_text_words(leaves, state)
    if words.length() >= 4 && words⁅2⁆.equals("as") {
        let mut text: utf8 = ""
        let mut index: usize = 3
        while index < words.length() {
            if index > 3 {
                text = text + " "
            }
            text = text + words⁅index⁆
            index = index + 1
        }
        label = Some(text)
    }
    return Some(MermaidNodeSpec {
        id: word.unwrap(),
        label: label,
        shape: None
    })
}

# `note left of X: text` / `note right of X: text`。
micro mermaid_interpret_note(leaves: [MermaidLeaf], state: MermaidBuildState) -> Option<PlotSeqEvent> {
    let words: [utf8] = mermaid_text_words(leaves, state)
    if words.length() < 4 {
        return None
    }
    let mut side: i32 = 0
    if words⁅1⁆.equals("left") {
        side = -1
    }
    if words⁅1⁆.equals("right") {
        side = 1
    }
    if side == 0 {
        return None
    }
    if !words⁅2⁆.equals("of") {
        return None
    }
    let mut colon_index: i32 = -1
    let mut index: usize = 0
    while index < leaves.length() {
        match leaves⁅index⁆.kind {
            case Colon:
                colon_index = index as i32
            else:
                colon_index = colon_index
        }
        index = index + 1
    }
    if colon_index < 0 {
        return None
    }
    let mut parts: [MermaidLeaf] = []
    index = (colon_index as usize) + 1
    while index < leaves.length() {
        parts = push(parts, leaves⁅index⁆)
        index = index + 1
    }
    return Some(SeqNote {
        target: words⁅3⁆,
        side: side,
        text: mermaid_join_lexemes(parts, state)
    })
}

structure MermaidWordOut {
    cursor: MermaidCursor
    word: Option<utf8>
}

micro mermaid_take_word(leaves: [MermaidLeaf], cursor: MermaidCursor, state: MermaidBuildState) -> MermaidWordOut {
    let here: MermaidCursor = mermaid_skip_spaces(leaves, cursor)
    let maybe: Option<MermaidLeaf> = mermaid_cur_peek(leaves, here)
    if maybe.is_none() {
        return MermaidWordOut {
            cursor: cursor,
            word: None
        }
    }
    match maybe.unwrap().kind {
        case Text:
            return MermaidWordOut {
                cursor: MermaidCursor {
                    position: here.position + 1
                },
                word: Some(mermaid_lexeme(state, maybe.unwrap()))
            }
        else:
            return MermaidWordOut {
                cursor: cursor,
                word: None
            }
    }
}

micro mermaid_kind_equal(left: MermaidTokenKind, right: MermaidTokenKind) -> bool {
    match left {
        case Arrow:
            match right {
                case Arrow: return true
                else: return false
            }
        case SeqArrow:
            match right {
                case SeqArrow: return true
                else: return false
            }
        case Colon:
            match right {
                case Colon: return true
                else: return false
            }
        else:
            return false
    }
}

micro mermaid_expect_kind(leaves: [MermaidLeaf], cursor: MermaidCursor, kind: MermaidTokenKind) -> Option<MermaidCursor> {
    let here: MermaidCursor = mermaid_skip_spaces(leaves, cursor)
    let maybe: Option<MermaidLeaf> = mermaid_cur_peek(leaves, here)
    if maybe.is_none() {
        return None
    }
    if !mermaid_kind_equal(maybe.unwrap().kind, kind) {
        return None
    }
    return Some(MermaidCursor {
        position: here.position + 1
    })
}

micro mermaid_interpret_message(leaves: [MermaidLeaf], state: MermaidBuildState) -> Option<MermaidEdgeSpec> {
    let source_out: MermaidWordOut = mermaid_take_word(leaves, MermaidCursor { position: 0 }, state)
    if source_out.word.is_none() {
        return None
    }
    let arrow: Option<MermaidCursor> = mermaid_expect_kind(leaves, source_out.cursor, SeqArrow)
    if arrow.is_none() {
        return None
    }
    let target_out: MermaidWordOut = mermaid_take_word(leaves, arrow.unwrap(), state)
    if target_out.word.is_none() {
        return None
    }
    let colon: Option<MermaidCursor> = mermaid_expect_kind(leaves, target_out.cursor, Colon)
    if colon.is_none() {
        return None
    }
    let mut parts: [MermaidLeaf] = []
    let mut index: usize = colon.unwrap().position
    while index < leaves.length() {
        parts = push(parts, leaves⁅index⁆)
        index = index + 1
    }
    return Some(MermaidEdgeSpec {
        source: MermaidNodeSpec {
            id: source_out.word.unwrap(),
            label: None,
            shape: None
        },
        target: MermaidNodeSpec {
            id: target_out.word.unwrap(),
            label: None,
            shape: None
        },
        label: mermaid_join_lexemes(parts, state),
        bidirectional: false
    })
}
