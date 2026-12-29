namespace std.data.text;

using std.data.text.{
    SyntaxNode,
    new_syntax_node,
    new_syntax_token,
    new_syntax_missing,
    new_syntax_poison
};
using std.text.{utf8};

# `SyntaxNode<K, N>` 四个变体各字段声明顺序：
# `Node` 为 `kind`、`text_length`、`children`；`Token` 为 `kind`、`text_length`；
# `Missing` 为 `text_length`、`reason`；`Poison` 为 `text_length`、`children`、`reason`。
micro probe_syntax_node_binding_types(node: SyntaxNode<usize, usize>) -> unit {
    match node {
        case Node(kind, text_length, children):
            let kind_field: usize = kind
            let width_field: usize = text_length
            let children_field: [SyntaxNode<usize, usize>] = children
        case Token(kind, text_length):
            let kind_field: usize = kind
            let width_field: usize = text_length
        case Missing(text_length, reason):
            let width_field: usize = text_length
            let reason_field: utf8 = reason
        case Poison(text_length, children, reason):
            let width_field: usize = text_length
            let children_field: [SyntaxNode<usize, usize>] = children
            let reason_field: utf8 = reason
    }
}

[test]
micro test_syntax_tree_payload_bindings() -> unit {
    let leaf: SyntaxNode<usize, usize> = new_syntax_token::<usize, usize>(7, 1)
    let node: SyntaxNode<usize, usize> = new_syntax_node::<usize, usize>(0, 1, [leaf])
    let missing: SyntaxNode<usize, usize> = new_syntax_missing::<usize, usize>(0, "absent")
    let poison: SyntaxNode<usize, usize> = new_syntax_poison::<usize, usize>(1, [leaf], "dropped")

    probe_syntax_node_binding_types(leaf)
    probe_syntax_node_binding_types(node)
    probe_syntax_node_binding_types(missing)
    probe_syntax_node_binding_types(poison)
}
