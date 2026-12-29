namespace document.mermaid;

using std.data.text.mermaid::{MermaidTokenKind, Space, Text, Arrow, BiArrow, LBracket, LParen, LBrace, RBracket, RParen, RBrace, Pipe};
using document.plot::{PlotDecl, PlotEdge, PlotNodeShape, Rect, Diamond, Rounded, plot_decl, plot_edge};

# 语句解释与图装配。裸节点语句以 `target.id` 空串编码（内部约定，不出本包）。

enums MermaidBracketKind {
    NoBracket
    SquareBracket
    RoundBracket
    CurlyBracket
}

structure MermaidCursor {
    position: usize
}

micro mermaid_cur_peek(leaves: [MermaidLeaf], cursor: MermaidCursor) -> Option<MermaidLeaf> {
    if cursor.position >= leaves.length() {
        return None
    }
    return Some(leaves⁅cursor.position⁆)
}

micro mermaid_skip_spaces(leaves: [MermaidLeaf], cursor: MermaidCursor) -> MermaidCursor {
    let mut current: MermaidCursor = cursor
    let mut running: bool = true
    while running {
        let maybe: Option<MermaidLeaf> = mermaid_cur_peek(leaves, current)
        let mut is_space: bool = false
        if maybe.is_some() {
            match maybe.unwrap().kind {
                case Space:
                    is_space = true
                else:
                    is_space = false
            }
        }
        if is_space {
            current = MermaidCursor {
                position: current.position + 1
            }
        } else {
            running = false
        }
    }
    return current
}

micro mermaid_read_word(leaves: [MermaidLeaf], cursor: MermaidCursor, state: MermaidBuildState) -> Option<utf8> {
    let here: MermaidCursor = mermaid_skip_spaces(leaves, cursor)
    let maybe: Option<MermaidLeaf> = mermaid_cur_peek(leaves, here)
    if maybe.is_none() {
        return None
    }
    match maybe.unwrap().kind {
        case Text:
            return Some(mermaid_lexeme(state, maybe.unwrap()))
        else:
            return None
    }
}

micro mermaid_bracket_is_none(kind: MermaidBracketKind) -> bool {
    match kind {
        case NoBracket: return true
        else: return false
    }
}

# 节点规格：`id`、`id[label]`、`id(label)`、`id{label}`；游标推进到规格之后。
micro mermaid_parse_node_spec(leaves: [MermaidLeaf], cursor: MermaidCursor, state: MermaidBuildState) -> MermaidSpecOut {
    let word: Option<utf8> = mermaid_read_word(leaves, cursor, state)
    if word.is_none() {
        return MermaidSpecOut {
            cursor: cursor,
            spec: None
        }
    }
    let mut current: MermaidCursor = mermaid_skip_spaces(leaves, cursor)
    current = MermaidCursor {
        position: current.position + 1
    }
    let mut label: Option<utf8> = None
    let mut shape: Option<PlotNodeShape> = None
    let bracket_probe: MermaidCursor = mermaid_skip_spaces(leaves, current)
    let maybe_bracket: Option<MermaidLeaf> = mermaid_cur_peek(leaves, bracket_probe)
    let mut open_kind: MermaidBracketKind = NoBracket
    if maybe_bracket.is_some() {
        match maybe_bracket.unwrap().kind {
            case LBracket:
                open_kind = SquareBracket
            case LParen:
                open_kind = RoundBracket
            case LBrace:
                open_kind = CurlyBracket
            else:
                open_kind = NoBracket
        }
    }
    if !mermaid_bracket_is_none(open_kind) {
        match open_kind {
            case SquareBracket: shape = Some(Rect)
            case RoundBracket: shape = Some(Rounded)
            case CurlyBracket: shape = Some(Diamond)
            case NoBracket: shape = None
        }
        current = MermaidCursor {
            position: bracket_probe.position + 1
        }
        let mut parts: [MermaidLeaf] = []
        let mut closed: bool = false
        let mut running: bool = true
        while running {
            let maybe: Option<MermaidLeaf> = mermaid_cur_peek(leaves, current)
            if maybe.is_none() {
                running = false
            } else {
                let mut is_close: bool = false
                match maybe.unwrap().kind {
                    case RBracket:
                        match open_kind {
                            case SquareBracket: is_close = true
                            else: is_close = false
                        }
                    case RParen:
                        match open_kind {
                            case RoundBracket: is_close = true
                            else: is_close = false
                        }
                    case RBrace:
                        match open_kind {
                            case CurlyBracket: is_close = true
                            else: is_close = false
                        }
                    else:
                        is_close = false
                }
                if is_close {
                    closed = true
                    running = false
                } else {
                    parts = push(parts, maybe.unwrap())
                    current = MermaidCursor {
                        position: current.position + 1
                    }
                }
            }
        }
        if !closed {
            return MermaidSpecOut {
                cursor: cursor,
                spec: None
            }
        }
        current = MermaidCursor {
            position: current.position + 1
        }
        label = Some(mermaid_join_lexemes(parts, state))
    }
    return MermaidSpecOut {
        cursor: current,
        spec: Some(MermaidNodeSpec {
            id: word.unwrap(),
            label: label,
            shape: shape
        })
    }
}

structure MermaidSpecOut {
    cursor: MermaidCursor
    spec: Option<MermaidNodeSpec>
}

# flowchart 语句：裸节点或 `A --> B` / `A <--> B`（可带 `|label|`）。
micro mermaid_interpret_flow_statement(leaves: [MermaidLeaf], state: MermaidBuildState) -> Option<MermaidEdgeSpec> {
    let source_out: MermaidSpecOut = mermaid_parse_node_spec(leaves, MermaidCursor { position: 0 }, state)
    if source_out.spec.is_none() {
        return None
    }
    let source: MermaidNodeSpec = source_out.spec.unwrap()
    let after_source: MermaidCursor = mermaid_skip_spaces(leaves, source_out.cursor)
    if mermaid_cur_peek(leaves, after_source).is_none() {
        return Some(MermaidEdgeSpec {
            source: source,
            target: MermaidNodeSpec {
                id: "",
                label: None,
                shape: None
            },
            label: "",
            bidirectional: false
        })
    }
    let maybe_arrow: Option<MermaidLeaf> = mermaid_cur_peek(leaves, after_source)
    let mut is_arrow: bool = false
    let mut bidirectional: bool = false
    if maybe_arrow.is_some() {
        match maybe_arrow.unwrap().kind {
            case Arrow:
                is_arrow = true
            case BiArrow:
                is_arrow = true
                bidirectional = true
            else:
                is_arrow = false
        }
    }
    if !is_arrow {
        return None
    }
    let mut current: MermaidCursor = mermaid_skip_spaces(leaves, MermaidCursor {
        position: after_source.position + 1
    })
    let mut label: utf8 = ""
    let maybe_pipe: Option<MermaidLeaf> = mermaid_cur_peek(leaves, current)
    let mut has_pipe: bool = false
    if maybe_pipe.is_some() {
        match maybe_pipe.unwrap().kind {
            case Pipe:
                has_pipe = true
            else:
                has_pipe = false
        }
    }
    if has_pipe {
        current = MermaidCursor {
            position: current.position + 1
        }
        let mut parts: [MermaidLeaf] = []
        let mut closed: bool = false
        let mut running: bool = true
        while running {
            let maybe: Option<MermaidLeaf> = mermaid_cur_peek(leaves, current)
            if maybe.is_none() {
                running = false
            } else {
                match maybe.unwrap().kind {
                    case Pipe:
                        closed = true
                        running = false
                    else:
                        parts = push(parts, maybe.unwrap())
                        current = MermaidCursor {
                            position: current.position + 1
                        }
                }
            }
        }
        if !closed {
            return None
        }
        current = mermaid_skip_spaces(leaves, MermaidCursor {
            position: current.position + 1
        })
        label = mermaid_join_lexemes(parts, state)
    }
    let target_out: MermaidSpecOut = mermaid_parse_node_spec(leaves, current, state)
    if target_out.spec.is_none() {
        return None
    }
    return Some(MermaidEdgeSpec {
        source: source,
        target: target_out.spec.unwrap(),
        label: label,
        bidirectional: bidirectional
    })
}

# 节点登记：首次出现定身份；带标签规格后写覆盖标签与非默认形状；
# `cluster` 非空时写入聚类归属（外部 subgraph 上下文传入）。
micro mermaid_register(decls: [PlotDecl], spec: MermaidNodeSpec, cluster: utf8) -> [PlotDecl] {
    let mut index: usize = 0
    while index < decls.length() {
        if decls⁅index⁆.id.equals(spec.id) {
            if spec.label.is_some() || spec.shape.is_some() {
                let mut updated: [PlotDecl] = decls
                let label: utf8 = if spec.label.is_some() { spec.label.unwrap() } else { decls⁅index⁆.label }
                let shape: PlotNodeShape = if spec.shape.is_some() { spec.shape.unwrap() } else { decls⁅index⁆.shape }
                let keep_cluster: utf8 = if decls⁅index⁆.cluster.length() > 0 { decls⁅index⁆.cluster } else { cluster }
                updated⁅index⁆ = plot_decl_clustered(spec.id, label, shape, keep_cluster)
                return updated
            }
            return decls
        }
        index = index + 1
    }
    let shape: PlotNodeShape = if spec.shape.is_some() { spec.shape.unwrap() } else { Rect }
    if spec.label.is_some() {
        return push(decls, plot_decl_clustered(spec.id, spec.label.unwrap(), shape, cluster))
    }
    return push(decls, plot_decl_clustered(spec.id, spec.id, shape, cluster))
}
