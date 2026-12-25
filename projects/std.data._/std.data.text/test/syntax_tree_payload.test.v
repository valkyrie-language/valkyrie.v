namespace std.data.text;

using std.diagnostic::{Span, new_span};

# `DataCstNode<K>` 的四个变体各字段声明顺序：
# `Node` 为 `kind`、`span`、`children`；`Token` 为 `token`；
# `Missing` 为 `span`、`reason`；`Poison` 为 `span`、`children`、`reason`。
micro probe_data_cst_binding_types(node: DataCstNode<usize>) -> unit {
    match node {
        case Node(kind, span, children):
            let kind_field: usize = kind
            let span_field: Span = span
            let children_field: [DataCstNode<usize>] = children
        case Token(token):
            let token_field: DataToken<usize> = token
        case Missing(span, reason):
            let span_field: Span = span
            let reason_field: utf8 = reason
        case Poison(span, children, reason):
            let span_field: Span = span
            let children_field: [DataCstNode<usize>] = children
            let reason_field: utf8 = reason
    }
}

[test]
micro test_syntax_tree_payload_bindings() -> unit {
    let leaf: DataCstNode<usize> = data_cst_token::<usize>(new_data_token::<usize>(7, 0, 1))
    probe_data_cst_binding_types(leaf)
    probe_data_cst_binding_types(data_cst_node::<usize>(0, new_span(0, 1), [leaf]))
}
