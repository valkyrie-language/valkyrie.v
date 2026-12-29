namespace std.data.text;

using std.data.{DataOutcome, DataRevision, data_outcome_of, data_outcome_value_or, new_data_source_identity, new_data_source_identity_in_scope, data_source_identity_equal};
using std.data.text.{
    TextSource,
    SyntaxNode,
    SyntaxTree,
    SyntaxTreeView,
    ModelEncoder,
    new_syntax_node,
    new_syntax_token,
    new_syntax_missing,
    new_syntax_poison,
    new_syntax_tree,
    new_syntax_tree_view,
    syntax_tree_with_source,
    write_lossless_tree,
    apply_checked_replacement,
    new_text_edit,
    text_source_new
};
using std.text.{utf8};

micro probe_ab_tree() -> SyntaxTree<usize, usize> {
    let a: SyntaxNode<usize, usize> = new_syntax_token::<usize, usize>(1, 1)
    let b: SyntaxNode<usize, usize> = new_syntax_token::<usize, usize>(2, 1)
    let root: SyntaxNode<usize, usize> = new_syntax_node::<usize, usize>(0, 2, [a, b])
    return new_syntax_tree::<usize, usize>(root)
}

[test]
micro test_write_lossless_tree_replays_bound_snapshot() -> unit {
    let source: TextSource = text_source_new(new_data_source_identity(41, "probe.md"), 0, "ab")
    let view: SyntaxTreeView<usize, usize> = new_syntax_tree_view(syntax_tree_with_source(probe_ab_tree(), source), source).unwrap()
    let result: DataOutcome<utf8> = write_lossless_tree(view)
    let replayed: utf8 = data_outcome_value_or(result, "")
    if replayed != "ab" {
        panic("lossless replay must reproduce the bound snapshot bytes")
    }
}

[test]
micro test_write_lossless_tree_replays_utf8_bytes_not_scalars() -> unit {
    # 树叶宽度是 UTF-8 字节：中=3、😀=4、b=1；按标量切片会错位。
    let source: TextSource = text_source_new(new_data_source_identity(41, "probe.md"), 0, "中😀b")
    let first: SyntaxNode<usize, usize> = new_syntax_token::<usize, usize>(1, 3)
    let second: SyntaxNode<usize, usize> = new_syntax_token::<usize, usize>(2, 4)
    let third: SyntaxNode<usize, usize> = new_syntax_token::<usize, usize>(3, 1)
    let root: SyntaxNode<usize, usize> = new_syntax_node::<usize, usize>(0, 8, [first, second, third])
    let tree: SyntaxTree<usize, usize> = new_syntax_tree::<usize, usize>(root)
    let view: SyntaxTreeView<usize, usize> = new_syntax_tree_view(syntax_tree_with_source(tree, source), source).unwrap()
    let replayed: utf8 = data_outcome_value_or(write_lossless_tree(view), "")
    if replayed != "中😀b" {
        panic("lossless replay must slice leaves by UTF-8 byte offsets")
    }
}

[test]
micro test_write_lossless_tree_keeps_poison_children_and_skips_missing() -> unit {
    let a: SyntaxNode<usize, usize> = new_syntax_token::<usize, usize>(1, 1)
    let b: SyntaxNode<usize, usize> = new_syntax_token::<usize, usize>(2, 1)
    let missing: SyntaxNode<usize, usize> = new_syntax_missing::<usize, usize>(0, "absent")
    let poison: SyntaxNode<usize, usize> = new_syntax_poison::<usize, usize>(1, [b], "dropped")
    let root: SyntaxNode<usize, usize> = new_syntax_node::<usize, usize>(0, 2, [a, missing, poison])
    let tree: SyntaxTree<usize, usize> = new_syntax_tree::<usize, usize>(root)
    let source: TextSource = text_source_new(new_data_source_identity(41, "probe.md"), 0, "ab")
    let view: SyntaxTreeView<usize, usize> = new_syntax_tree_view(syntax_tree_with_source(tree, source), source).unwrap()
    let result: DataOutcome<utf8> = write_lossless_tree(view)
    let replayed: utf8 = data_outcome_value_or(result, "")
    if replayed != "ab" {
        panic("Missing must emit nothing while Poison children are retained")
    }
}

[test]
micro test_checked_replacement_applies_valid_edit() -> unit {
    let source: TextSource = text_source_new(new_data_source_identity(41, "probe.md"), 0, "ab")
    let next: DataOutcome<TextSource> = apply_checked_replacement(source, source.revision, [new_text_edit(0, 1, "x")])
    let next_source: TextSource = data_outcome_value_or(next, source)
    if next_source.text != "xb" {
        panic("valid replacement must produce the new snapshot")
    }
    if next_source.revision.generation != 1 {
        panic("replacement must advance the revision")
    }
}

[test]
micro test_checked_replacement_rejects_overlap() -> unit {
    let source: TextSource = text_source_new(new_data_source_identity(41, "probe.md"), 0, "ab")
    let next: DataOutcome<TextSource> = apply_checked_replacement(
        source,
        source.revision,
        [new_text_edit(0, 1, "x"), new_text_edit(0, 2, "y")]
    )
    match next {
        case Fine(value):
            panic("overlapping edits must be rejected")
        case Partial(value, diagnostics):
            panic("overlapping edits must be rejected, not partially applied")
        case Failed(diagnostics):
            ()
    }
}

[test]
micro test_checked_replacement_rejects_utf8_scalar_split() -> unit {
    # "é" 为两个 UTF-8 字节；在首个续字节处切分必须拒绝。
    let source: TextSource = text_source_new(new_data_source_identity(41, "probe.md"), 0, "é")
    let next: DataOutcome<TextSource> = apply_checked_replacement(source, source.revision, [new_text_edit(0, 1, "x")])
    match next {
        case Fine(value):
            panic("splitting a UTF-8 scalar must be rejected")
        case Partial(value, diagnostics):
            panic("splitting a UTF-8 scalar must be rejected, not partially applied")
        case Failed(diagnostics):
            ()
    }
}

# ---- 模型编码独立接口探针 ----

structure ProbeModel {
    payload: utf8
}

structure ProbeEncodeOptions {
    label: utf8
}

structure ProbeModelEncoder {
}

imply ProbeModelEncoder: ModelEncoder<ProbeModel, ProbeEncodeOptions, utf8> {
    micro encode(self, model: ProbeModel, options: ProbeEncodeOptions) -> DataOutcome<utf8> {
        return data_outcome_of(options.label ++ ":" ++ model.payload)
    }
}

[test]
micro test_model_encoder_produces_format_output() -> unit {
    let encoder: ProbeModelEncoder = ProbeModelEncoder {}
    let result: DataOutcome<utf8> = encoder.encode(ProbeModel { payload: "7" }, ProbeEncodeOptions { label: "n" })
    let output: utf8 = data_outcome_value_or(result, "")
    if output != "n:7" {
        panic("model encoder must produce its format output")
    }
}


[test]
micro test_checked_replacement_rejects_stale_base_revision() -> unit {
    let source: TextSource = text_source_new(new_data_source_identity(41, "probe.md"), 0, "ab")
    let stale_base: DataRevision = source.revision
    let first: TextSource = data_outcome_value_or(
        apply_checked_replacement(source, source.revision, [new_text_edit(0, 1, "x")]),
        source
    )
    # 第一次替换已把 first 推进到代次 1；再拿旧基准 stale_base(0) 去改 first 必须被拒绝。
    let second: DataOutcome<TextSource> = apply_checked_replacement(
        first,
        stale_base,
        [new_text_edit(1, 2, "y")]
    )
    match second {
        case Fine(value):
            panic("stale expected_base_revision must be rejected")
        case Partial(value, diagnostics):
            panic("stale expected_base_revision must fail outright, not partially apply")
        case Failed(diagnostics):
            ()
    }
}

[test]
micro test_source_identity_scope_distinguishes_same_serial() -> unit {
    # 两个不同所有者分配了相同 serial 和 label；scope 不同则身份不相等，跨源基准修订被拒绝。
    let id_a = new_data_source_identity_in_scope("pkg.a", 7, "main.v")
    let id_b = new_data_source_identity_in_scope("pkg.b", 7, "main.v")
    if data_source_identity_equal(id_a, id_b) {
        panic("identities from different owner scopes must not be equal")
    }
    let a: TextSource = text_source_new(id_a, 1, "ab")
    let wrong_rev = DataRevision { source: id_b, generation: 1 }
    match apply_checked_replacement(a, wrong_rev, [new_text_edit(0, 1, "x")]) {
        case Fine(value):
            panic("revision belonging to a different scope must be rejected")
        case Partial(value, diagnostics):
            panic("foreign-scope revision must fail outright")
        case Failed(diagnostics):
            ()
    }
}
