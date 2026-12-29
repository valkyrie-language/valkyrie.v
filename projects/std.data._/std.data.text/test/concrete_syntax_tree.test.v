namespace std.data.text;

using std.data.{new_data_source_identity};
using std.data.text.{
    SyntaxNode,
    SyntaxTree,
    SyntaxTreeView,
    TextSource,
    text_source_new,
    new_syntax_node,
    new_syntax_token,
    new_syntax_missing,
    new_syntax_poison,
    new_syntax_tree,
    new_syntax_tree_view,
    syntax_tree_with_source,
    syntax_node_length,
    syntax_tree_is_valid,
    syntax_tree_view_validate,
    syntax_tree_view_source,
    syntax_tree_view_length,
    syntax_tree_view_revision,
    syntax_node_same_shape,
    syntax_tree_views_same_content,
    syntax_node_same_occurrence,
    syntax_node_locate
};
using std.diagnostic.{Diagnostic, Span};
using std.types.{Option};

# 四态结构 + 绑定快照视图的最小验证。kind/结构类别以 usize 占位：0=root，1=a，2=b。

micro probe_probe_tree() -> SyntaxTree<usize, usize> {
    let a: SyntaxNode<usize, usize> = new_syntax_token::<usize, usize>(1, 1)
    let b: SyntaxNode<usize, usize> = new_syntax_token::<usize, usize>(2, 1)
    let root: SyntaxNode<usize, usize> = new_syntax_node::<usize, usize>(0, 2, [a, b])
    return new_syntax_tree::<usize, usize>(root)
}

[test]
micro test_syntax_node_four_states_construct_and_length() -> unit {
    let a: SyntaxNode<usize, usize> = new_syntax_token::<usize, usize>(1, 1)
    let b: SyntaxNode<usize, usize> = new_syntax_token::<usize, usize>(2, 1)
    let missing: SyntaxNode<usize, usize> = new_syntax_missing::<usize, usize>(0, "absent")
    let poison: SyntaxNode<usize, usize> = new_syntax_poison::<usize, usize>(2, [a, b], "dropped")
    let root: SyntaxNode<usize, usize> = new_syntax_node::<usize, usize>(0, 2, [a, b])

    if syntax_node_length(a) != 1 || syntax_node_length(b) != 1 {
        panic("token width must be preserved")
    }
    if syntax_node_length(missing) != 0 {
        panic("missing placeholder must be zero width")
    }
    if syntax_node_length(poison) != 2 {
        panic("poison width must cover retained children")
    }
    if syntax_node_length(root) != 2 {
        panic("node width must equal children width sum")
    }
}

[test]
micro test_syntax_tree_validates_consistent_and_broken_structure() -> unit {
    let good: SyntaxTree<usize, usize> = probe_probe_tree()
    if !syntax_tree_is_valid(good) {
        panic("consistent tree must validate")
    }

    let a: SyntaxNode<usize, usize> = new_syntax_token::<usize, usize>(1, 1)
    let mismatched: SyntaxNode<usize, usize> = new_syntax_node::<usize, usize>(0, 3, [a])
    let broken: SyntaxTree<usize, usize> = new_syntax_tree::<usize, usize>(mismatched)
    if syntax_tree_is_valid(broken) {
        panic("node width not equal to children sum must be rejected")
    }

    let missing: SyntaxNode<usize, usize> = new_syntax_missing::<usize, usize>(1, "not zero width")
    let missing_tree: SyntaxTree<usize, usize> = new_syntax_tree::<usize, usize>(missing)
    if syntax_tree_is_valid(missing_tree) {
        panic("non-zero-width Missing must be rejected")
    }

    let empty_poison: SyntaxNode<usize, usize> = new_syntax_poison::<usize, usize>(2, [], "lost children")
    let poison_tree: SyntaxTree<usize, usize> = new_syntax_tree::<usize, usize>(empty_poison)
    if syntax_tree_is_valid(poison_tree) {
        panic("width-bearing Poison without retained children must be rejected")
    }
}

[test]
micro test_syntax_tree_view_binds_snapshot_and_rejects_length_mismatch() -> unit {
    let source: TextSource = text_source_new(new_data_source_identity(41, "probe.md"), 0, "ab")
    let tree: SyntaxTree<usize, usize> = syntax_tree_with_source(probe_probe_tree(), source)
    let view: Option<SyntaxTreeView<usize, usize>> = new_syntax_tree_view(tree, source)
    if view.is_none() {
        panic("matching root width and snapshot must bind a view")
    }
    let bound: SyntaxTreeView<usize, usize> = view.unwrap()
    if syntax_tree_view_length(bound) != 2 {
        panic("view length must follow the root width")
    }
    if syntax_tree_view_source(bound).revision.generation != 0 {
        panic("view must carry the source revision")
    }
    if syntax_tree_view_revision(bound).source.serial != 41 {
        panic("view must carry the source identity")
    }

    let other: TextSource = text_source_new(new_data_source_identity(42, "other.md"), 0, "abc")
    let mismatched: Option<SyntaxTreeView<usize, usize>> = new_syntax_tree_view(tree, other)
    if mismatched.is_some() {
        panic("root width and snapshot length mismatch must reject binding")
    }

    # 同一身份与代次但内容不同（等长换源）也必须拒绝：内容指纹是树与快照的共同证据。
    let rebased: TextSource = text_source_new(new_data_source_identity(41, "probe.md"), 0, "ba")
    let rebound: Option<SyntaxTreeView<usize, usize>> = new_syntax_tree_view(tree, rebased)
    if rebound.is_some() {
        panic("same identity and generation with different content must reject binding")
    }
}

[test]
micro test_syntax_tree_view_collects_structure_diagnostics() -> unit {
    let a: SyntaxNode<usize, usize> = new_syntax_token::<usize, usize>(1, 1)
    let missing: SyntaxNode<usize, usize> = new_syntax_missing::<usize, usize>(1, "non zero")
    let root: SyntaxNode<usize, usize> = new_syntax_node::<usize, usize>(0, 2, [a, missing])
    let tree: SyntaxTree<usize, usize> = new_syntax_tree::<usize, usize>(root)
    let source: TextSource = text_source_new(new_data_source_identity(41, "probe.md"), 0, "ab")
    let view: Option<SyntaxTreeView<usize, usize>> = new_syntax_tree_view(syntax_tree_with_source(tree, source), source)
    if view.is_some() {
        let diagnostics: [Diagnostic] = syntax_tree_view_validate(view.unwrap())
        if diagnostics.length() == 0 {
            panic("non-zero-width Missing must be reported by view validation")
        }
    }
}

[test]
micro test_same_shape_content_and_occurrence_are_distinct() -> unit {
    let source: TextSource = text_source_new(new_data_source_identity(41, "probe.md"), 0, "ab")

    let left_tree: SyntaxTree<usize, usize> = syntax_tree_with_source(probe_probe_tree(), source)
    let left_view: SyntaxTreeView<usize, usize> = new_syntax_tree_view(left_tree, source).unwrap()
    let clone_tree: SyntaxTree<usize, usize> = syntax_tree_with_source(probe_probe_tree(), source)
    let clone_view: SyntaxTreeView<usize, usize> = new_syntax_tree_view(clone_tree, source).unwrap()

    # 形状相同：类别、宽度、子项数量与递归结构一致。
    if !syntax_node_same_shape(left_tree.root, clone_tree.root) {
        panic("equal category, width and child count must be same shape")
    }
    # 内容相同：同形且按各自快照切回的叶拼写一致。
    if !syntax_tree_views_same_content(left_view, clone_view) {
        panic("identical tree over the bound snapshot must be same content")
    }
    let other_source: TextSource = text_source_new(new_data_source_identity(42, "other.md"), 0, "cd")
    let other_tree: SyntaxTree<usize, usize> = syntax_tree_with_source(clone_tree, other_source)
    let other_view: SyntaxTreeView<usize, usize> = new_syntax_tree_view(other_tree, other_source).unwrap()
    if syntax_tree_views_same_content(left_view, other_view) {
        panic("same shape over different spellings must not be same content")
    }

    # 内容不同：同形但 Missing 理由不同，内容必须不等。
    let empty_source: TextSource = text_source_new(new_data_source_identity(43, "empty.md"), 0, "")
    let left_missing: SyntaxNode<usize, usize> = new_syntax_missing::<usize, usize>(0, "absent")
    let right_missing: SyntaxNode<usize, usize> = new_syntax_missing::<usize, usize>(0, "elsewhere")
    if !syntax_node_same_shape(left_missing, right_missing) {
        panic("missing placeholders with equal width must be same shape")
    }
    let left_missing_view: SyntaxTreeView<usize, usize> = new_syntax_tree_view(syntax_tree_with_source(new_syntax_tree::<usize, usize>(left_missing), empty_source), empty_source).unwrap()
    let right_missing_view: SyntaxTreeView<usize, usize> = new_syntax_tree_view(syntax_tree_with_source(new_syntax_tree::<usize, usize>(right_missing), empty_source), empty_source).unwrap()
    if syntax_tree_views_same_content(left_missing_view, right_missing_view) {
        panic("different missing reason must fail content equality")
    }

    # 出现相同：同一快照、同一路径；不同路径区间不同。
    let repeated: bool = syntax_node_same_occurrence(
        left_tree.root,
        clone_tree.root,
        left_view,
        clone_view,
        [],
        []
    )
    if !repeated {
        panic("same snapshot, same path must be the same occurrence")
    }
    let repeated_child: bool = syntax_node_same_occurrence(
        left_tree.root,
        clone_tree.root,
        left_view,
        clone_view,
        [0],
        [1]
    )
    if repeated_child {
        panic("different child paths must not be the same occurrence")
    }

    let left_span: Option<Span> = syntax_node_locate(left_view.tree.root, [0])
    let right_span: Option<Span> = syntax_node_locate(clone_view.tree.root, [1])
    if left_span.is_none() || right_span.is_none() {
        panic("locator must resolve child paths")
    }
    if left_span.unwrap().start == right_span.unwrap().start {
        panic("different child paths must locate different spans")
    }
}

# 等长换源：同一棵树、同长度但不同来源的字节（`foo` 对 `bar`）必须拒绝绑定；
# 未绑定来源的树不得直接挂到任意快照；同来源但不同代次同样拒绝。
[test]
micro test_syntax_tree_view_rejects_equal_length_foreign_source_and_unbound_tree() -> unit {
    let foo_source: TextSource = text_source_new(new_data_source_identity(41, "foo.v"), 0, "foo")
    let bar_source: TextSource = text_source_new(new_data_source_identity(42, "bar.v"), 0, "bar")
    let foo_leaf: SyntaxNode<usize, usize> = new_syntax_token::<usize, usize>(1, 3)
    let foo_root: SyntaxNode<usize, usize> = new_syntax_node::<usize, usize>(0, 3, [foo_leaf])
    let foo_tree: SyntaxTree<usize, usize> = syntax_tree_with_source(new_syntax_tree::<usize, usize>(foo_root), foo_source)

    if new_syntax_tree_view(foo_tree, bar_source).is_some() {
        panic("equal-length foreign source must be rejected")
    }
    if new_syntax_tree_view(foo_tree, foo_source).is_none() {
        panic("tree bound to its own source must still bind")
    }
    let unbound: SyntaxTree<usize, usize> = new_syntax_tree::<usize, usize>(foo_root)
    if new_syntax_tree_view(unbound, foo_source).is_some() {
        panic("unbound tree must not bind to an arbitrary snapshot")
    }
    let next_revision: TextSource = text_source_new(new_data_source_identity(41, "foo.v"), 1, "foo")
    if new_syntax_tree_view(foo_tree, next_revision).is_some() {
        panic("different revision generation must be rejected")
    }
}
