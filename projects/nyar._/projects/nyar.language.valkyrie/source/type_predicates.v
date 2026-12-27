namespace nyar.language.valkyrie;

using nyar.language.valkyrie;
using nyar.language.valkyrie.type_table;

micro valkyrie_pointer_pointee(ty: utf8) -> utf8 {
    let node: ValkyrieTypeNode = valkyrie_type_node(ty)
    if !valkyrie_node_is_pointer(node) { return "" }
    return node.inner
}
