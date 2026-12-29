namespace std.data.text;

using std.data.{DataRevision, data_source_identity_equal};
using std.data.text.{TextSource, std_data_diagnostic};
using std.diagnostic.{Diagnostic, Span, new_span};
using std.types.{Option, Some, None};
using std.collection.{ArrayList, Equal};
using std.text.{utf8};

# 通用无损语法树：词法类别 `K` 与结构类别 `N` 分开，容器只保存结构类别和相对
# 文本长度，叶子保存词法类别和文本长度。源文本不复制进节点；绝对位置由绑定的
# 不可变快照与当前树视图累计得到，因此子树移动后无需重写任何位置字段。
#
# 节点四态：
# - `Node`：普通容器，`children` 按序持有全部子项（trivia 不丢、可回写）。
# - `Token`：词法叶子，`kind` 归格式包，宽度为原词素长度。
# - `Missing`：结构应有而源缺席的零宽占位，`reason` 记录恢复事实。
# - `Poison`：内容损坏但字节完整保留的容器，`children` 保留被捕获的内部叶。
unite SyntaxNode<K, N> {
    [constructor]
    Node {
        kind: N
        text_length: usize
        children: [SyntaxNode<K, N>]
    }
    [constructor]
    Token {
        kind: K
        text_length: usize
    }
    [constructor]
    Missing {
        text_length: usize
        reason: utf8
    }
    [constructor]
    Poison {
        text_length: usize
        children: [SyntaxNode<K, N>]
        reason: utf8
    }
}

micro new_syntax_node<K, N>(kind: N, text_length: usize, children: [SyntaxNode<K, N>]) -> SyntaxNode<K, N> {
    return Node { kind: kind, text_length: text_length, children: children }
}

micro new_syntax_token<K, N>(kind: K, text_length: usize) -> SyntaxNode<K, N> {
    return Token { kind: kind, text_length: text_length }
}

micro new_syntax_missing<K, N>(text_length: usize, reason: utf8) -> SyntaxNode<K, N> {
    return Missing { text_length: text_length, reason: reason }
}

micro new_syntax_poison<K, N>(text_length: usize, children: [SyntaxNode<K, N>], reason: utf8) -> SyntaxNode<K, N> {
    return Poison { text_length: text_length, children: children, reason: reason }
}

micro syntax_node_length<K, N>(node: SyntaxNode<K, N>) -> usize {
    match node {
        case Node(kind, text_length, children): return text_length
        case Token(kind, text_length): return text_length
        case Missing(text_length, reason): return text_length
        case Poison(text_length, children, reason): return text_length
    }
}

# 树携带解析时的来源修订与内容证据（快照指纹）；只有来源身份、代次与内容指纹
# 同时一致才允许构造视图。指纹不充当来源身份，只证明树与快照是同一份内容。
structure SyntaxTreeOrigin {
    revision: DataRevision
    content_fingerprint: usize
}

structure SyntaxTree<K, N> {
    root: SyntaxNode<K, N>
    origin: Option<SyntaxTreeOrigin>
}

micro new_syntax_tree<K, N>(root: SyntaxNode<K, N>) -> SyntaxTree<K, N> {
    return SyntaxTree { root: root, origin: None }
}

micro new_syntax_tree_for<K, N>(root: SyntaxNode<K, N>, source: TextSource) -> SyntaxTree<K, N> {
    return SyntaxTree {
        root: root,
        origin: Some(SyntaxTreeOrigin {
            revision: source.revision,
            content_fingerprint: source.fingerprint
        })
    }
}

micro syntax_tree_with_source<K, N>(tree: SyntaxTree<K, N>, source: TextSource) -> SyntaxTree<K, N> {
    return SyntaxTree {
        root: tree.root,
        origin: Some(SyntaxTreeOrigin {
            revision: source.revision,
            content_fingerprint: source.fingerprint
        })
    }
}

# ---------- 结构自洽校验 ----------

# 节点宽度是否等于子项宽度之和；Missing 必须零宽；Poison 必须保留被捕获的子项。
# 校验只核对结构事实，不读取原文、不猜测字段名。
micro syntax_node_validate_lengths<K, N>(node: SyntaxNode<K, N>) -> bool {
    match node {
        case Node(kind, text_length, children):
            let mut total: usize = 0
            let mut index: usize = 0
            while index < children.length() {
                let child: SyntaxNode<K, N> = children⁅index⁆
                if !syntax_node_validate_lengths(child) {
                    return false
                }
                total = total + syntax_node_length(child)
                index = index + 1
            }
            return total == text_length
        case Token(kind, text_length):
            return true
        case Missing(text_length, reason):
            return text_length == 0
        case Poison(text_length, children, reason):
            if text_length > 0 && children.length() == 0 {
                return false
            }
            let mut total: usize = 0
            let mut index: usize = 0
            while index < children.length() {
                let child: SyntaxNode<K, N> = children⁅index⁆
                if !syntax_node_validate_lengths(child) {
                    return false
                }
                total = total + syntax_node_length(child)
                index = index + 1
            }
            return total == text_length
    }
}

micro syntax_tree_is_valid<K, N>(tree: SyntaxTree<K, N>) -> bool {
    return syntax_node_validate_lengths(tree.root)
}

# ---------- 绑定快照的定位视图 ----------

# 视图持有不可变文本快照与修订身份；不允许裸 utf8 与树自由组合。
# 树节点不保存绝对位置，定位由当前视图的源快照和相对宽度累计得到。
structure SyntaxTreeView<K, N> {
    tree: SyntaxTree<K, N>
    source: TextSource
}

# 构造视图：树结构自洽、树绑定到同一来源修订、根宽度与快照长度一致时才绑定；
# 任一不符返回 None。来源身份或代次不同（即使根长度相同）一律拒绝。
micro new_syntax_tree_view<K, N>(tree: SyntaxTree<K, N>, source: TextSource) -> Option<SyntaxTreeView<K, N>> {
    if !syntax_tree_is_valid(tree) {
        return None
    }
    match tree.origin {
        case Some(origin):
            if origin.revision.generation != source.revision.generation {
                return None
            }
            if !data_source_identity_equal(origin.revision.source, source.revision.source) {
                return None
            }
            if origin.content_fingerprint != source.fingerprint {
                return None
            }
        case None:
            return None
    }
    if syntax_node_length(tree.root) != source.byte_length {
        return None
    }
    return Some(SyntaxTreeView { tree: tree, source: source })
}

micro syntax_tree_view_root<K, N>(view: SyntaxTreeView<K, N>) -> SyntaxNode<K, N> {
    return view.tree.root
}

micro syntax_tree_view_tree<K, N>(view: SyntaxTreeView<K, N>) -> SyntaxTree<K, N> {
    return view.tree
}

micro syntax_tree_view_source<K, N>(view: SyntaxTreeView<K, N>) -> TextSource {
    return view.source
}

micro syntax_tree_view_length<K, N>(view: SyntaxTreeView<K, N>) -> usize {
    return syntax_node_length(view.tree.root)
}

micro syntax_tree_view_revision<K, N>(view: SyntaxTreeView<K, N>) -> DataRevision {
    return view.source.revision
}

# 视图是否绑定到给定快照的同一修订身份（来源 serial 与 generation 都必须一致）。
# 内容指纹、内存地址、路径都不参与身份判定。
micro syntax_tree_view_is_bound_to<K, N>(view: SyntaxTreeView<K, N>, source: TextSource) -> bool {
    if view.source.revision.generation != source.revision.generation {
        return false
    }
    return data_source_identity_equal(view.source.revision.source, source.revision.source)
}

# 视图级校验：缝隙/重叠（宽度之和）、Missing 零宽、Poison 子项保留、根宽度对齐。
# 聚合全部问题，不在第一个问题上停止；空诊断列表即通过。
micro syntax_tree_view_validate<K, N>(view: SyntaxTreeView<K, N>) -> [Diagnostic] {
    let mut diagnostics: ArrayList<Diagnostic> = ArrayList::new(0)
    let root: SyntaxNode<K, N> = view.tree.root
    if syntax_node_length(root) != view.source.byte_length {
        diagnostics.push(std_data_diagnostic(ViewRootLengthMismatch, new_span(0, view.source.byte_length)))
    }
    if !syntax_tree_is_valid(view.tree) {
        diagnostics.push(std_data_diagnostic(ViewStructureInvalid, new_span(0, syntax_tree_view_length(view))))
    }
    let node_diagnostics: [Diagnostic] = syntax_tree_collect_node_diagnostics(root, 0)
    let mut index: usize = 0
    while index < node_diagnostics.length() {
        diagnostics.push(node_diagnostics⁅index⁆)
        index = index + 1
    }
    return diagnostics.to_array()
}

private micro syntax_tree_collect_node_diagnostics<K, N>(
    node: SyntaxNode<K, N>,
    offset: usize
) -> [Diagnostic] {
    let mut diagnostics: ArrayList<Diagnostic> = ArrayList::new(0)
    match node {
        case Node(kind, text_length, children):
            let mut cursor: usize = offset
            let mut index: usize = 0
            while index < children.length() {
                let child_diagnostics: [Diagnostic] = syntax_tree_collect_node_diagnostics(children⁅index⁆, cursor)
                let mut inner: usize = 0
                while inner < child_diagnostics.length() {
                    diagnostics.push(child_diagnostics⁅inner⁆)
                    inner = inner + 1
                }
                cursor = cursor + syntax_node_length(children⁅index⁆)
                index = index + 1
            }
        case Token(kind, text_length):
            ()
        case Missing(text_length, reason):
            if text_length != 0 {
                diagnostics.push(std_data_diagnostic(MissingNotZeroWidth, new_span(offset, offset + text_length)))
            }
        case Poison(text_length, children, reason):
            if text_length > 0 && children.length() == 0 {
                diagnostics.push(std_data_diagnostic(PoisonChildrenNotRetained, new_span(offset, offset + text_length)))
            }
            let mut cursor: usize = offset
            let mut index: usize = 0
            while index < children.length() {
                let child_diagnostics: [Diagnostic] = syntax_tree_collect_node_diagnostics(children⁅index⁆, cursor)
                let mut inner: usize = 0
                while inner < child_diagnostics.length() {
                    diagnostics.push(child_diagnostics⁅inner⁆)
                    inner = inner + 1
                }
                cursor = cursor + syntax_node_length(children⁅index⁆)
                index = index + 1
            }
    }
    return diagnostics.to_array()
}

# ---------- 绝对定位 ----------

micro syntax_tree_view_root_span<K, N>(view: SyntaxTreeView<K, N>) -> Span {
    return new_span(0, syntax_tree_view_length(view))
}

# 按子项索引路径定位节点的绝对半开区间；路径越界返回 None。
# 宽度由结构自洽校验保证无缝隙、无重叠。
micro syntax_node_locate<K, N>(node: SyntaxNode<K, N>, path: [usize]) -> Option<Span> {
    let mut current: SyntaxNode<K, N> = node
    let mut start: usize = 0
    let mut index: usize = 0
    while index < path.length() {
        let step: usize = path⁅index⁆
        match current {
            case Node(kind, text_length, children):
                if step >= children.length() {
                    return None
                }
                let mut prior: usize = 0
                let mut child_index: usize = 0
                while child_index < step {
                    prior = prior + syntax_node_length(children⁅child_index⁆)
                    child_index = child_index + 1
                }
                start = start + prior
                current = children⁅step⁆
            case Poison(text_length, children, reason):
                if step >= children.length() {
                    return None
                }
                let mut prior: usize = 0
                let mut child_index: usize = 0
                while child_index < step {
                    prior = prior + syntax_node_length(children⁅child_index⁆)
                    child_index = child_index + 1
                }
                start = start + prior
                current = children⁅step⁆
            case Token(kind, text_length):
                return None
            case Missing(text_length, reason):
                return None
        }
        index = index + 1
    }
    return Some(new_span(start, start + syntax_node_length(current)))
}

# ---------- 三态比较：形状 / 内容 / 出现 ----------

# 形状相同：类别、宽度、子项数量与递归结构一致；不比较叶原文与 Missing 理由。
micro syntax_node_same_shape<K, N>(left: SyntaxNode<K, N>, right: SyntaxNode<K, N>) -> bool
    where K: Equal, N: Equal {
    match left {
        case Node(left_kind, left_length, left_children):
            match right {
                case Node(right_kind, right_length, right_children):
                    if left_length != right_length || left_children.length() != right_children.length() || left_kind != right_kind {
                        return false
                    }
                    let mut index: usize = 0
                    while index < left_children.length() {
                        if !syntax_node_same_shape(left_children⁅index⁆, right_children⁅index⁆) {
                            return false
                        }
                        index = index + 1
                    }
                    return true
                else:
                    return false
            }
        case Token(left_kind, left_length):
            match right {
                case Token(right_kind, right_length):
                    return left_length == right_length && left_kind == right_kind
                else:
                    return false
            }
        case Missing(left_length, left_reason):
            match right {
                case Missing(right_length, right_reason):
                    return left_length == right_length
                else:
                    return false
            }
        case Poison(left_length, left_children, left_reason):
            match right {
                case Poison(right_length, right_children, right_reason):
                    if left_length != right_length || left_children.length() != right_children.length() {
                        return false
                    }
                    let mut index: usize = 0
                    while index < left_children.length() {
                        if !syntax_node_same_shape(left_children⁅index⁆, right_children⁅index⁆) {
                            return false
                        }
                        index = index + 1
                    }
                    return true
                else:
                    return false
            }
    }
}

# 跨来源视图内容比较：形状相同，且叶子分别在各自绑定快照与各自出现偏移上按字节拼写比较。
# 禁止在同一个来源同一偏移切两次。
micro syntax_tree_views_same_content<K, N>(left_view: SyntaxTreeView<K, N>, right_view: SyntaxTreeView<K, N>) -> bool
    where K: Equal, N: Equal {
    if !syntax_node_same_shape(left_view.tree.root, right_view.tree.root) {
        return false
    }
    return syntax_node_content_equal_at(
        left_view.tree.root,
        right_view.tree.root,
        left_view.source,
        0,
        right_view.source,
        0
    )
}

private micro syntax_node_content_equal_at<K, N>(
    left: SyntaxNode<K, N>,
    right: SyntaxNode<K, N>,
    left_source: TextSource,
    left_offset: usize,
    right_source: TextSource,
    right_offset: usize
) -> bool {
    match left {
        case Node(left_kind, left_length, left_children):
            match right {
                case Node(right_kind, right_length, right_children):
                    let mut left_cursor: usize = left_offset
                    let mut right_cursor: usize = right_offset
                    let mut index: usize = 0
                    while index < left_children.length() {
                        if !syntax_node_content_equal_at(
                            left_children⁅index⁆,
                            right_children⁅index⁆,
                            left_source,
                            left_cursor,
                            right_source,
                            right_cursor
                        ) {
                            return false
                        }
                        left_cursor = left_cursor + syntax_node_length(left_children⁅index⁆)
                        right_cursor = right_cursor + syntax_node_length(right_children⁅index⁆)
                        index = index + 1
                    }
                    return true
                else:
                    return false
            }
        case Token(left_kind, left_length):
            match right {
                case Token(right_kind, right_length):
                    let spelling: utf8 = left_source.text.byte_slice(left_offset, left_length)
                    let other: utf8 = right_source.text.byte_slice(right_offset, right_length)
                    return spelling == other
                else:
                    return false
            }
        case Missing(left_length, left_reason):
            match right {
                case Missing(right_length, right_reason):
                    return left_reason == right_reason
                else:
                    return false
            }
        case Poison(left_length, left_children, left_reason):
            match right {
                case Poison(right_length, right_children, right_reason):
                    let mut left_cursor: usize = left_offset
                    let mut right_cursor: usize = right_offset
                    let mut index: usize = 0
                    while index < left_children.length() {
                        if !syntax_node_content_equal_at(
                            left_children⁅index⁆,
                            right_children⁅index⁆,
                            left_source,
                            left_cursor,
                            right_source,
                            right_cursor
                        ) {
                            return false
                        }
                        left_cursor = left_cursor + syntax_node_length(left_children⁅index⁆)
                        right_cursor = right_cursor + syntax_node_length(right_children⁅index⁆)
                        index = index + 1
                    }
                    return left_reason == right_reason
                else:
                    return false
            }
    }
}

# 出现相同：内容相同、绑定同一来源修订身份，且绝对区间一致。
# 两段完全相同的子树可以共享内容，但不能共用父节点、诊断或出现身份。
micro syntax_node_same_occurrence<K, N>(
    left: SyntaxNode<K, N>,
    right: SyntaxNode<K, N>,
    left_view: SyntaxTreeView<K, N>,
    right_view: SyntaxTreeView<K, N>,
    left_path: [usize],
    right_path: [usize]
) -> bool {
    if left_view.source.revision.generation != right_view.source.revision.generation {
        return false
    }
    if !data_source_identity_equal(left_view.source.revision.source, right_view.source.revision.source) {
        return false
    }
    if !syntax_tree_views_same_content(left_view, right_view) {
        return false
    }
    let left_span: Option<Span> = syntax_node_locate(left_view.tree.root, left_path)
    let right_span: Option<Span> = syntax_node_locate(right_view.tree.root, right_path)
    if left_span.is_none() || right_span.is_none() {
        return false
    }
    let ls: Span = left_span.unwrap()
    let rs: Span = right_span.unwrap()
    return ls.start == rs.start && ls.end == rs.end
}
