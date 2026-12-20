namespace std.data.text.valkyrie;

using std.collection::{ArrayList};
using std.data.parser::{
    Grammar, GrammarBuilder, GreenNode, GreenTree, ParseToken, parse_token
};

# Valkyrie match 模式语法：使用 std.data.parser 组合子框架描述，
# 是 P0-A 增量解析框架的首个真实语言消费者。
#
# 模式形态：
# - 字面量：integer / float / text / character
# - 变体名：`Pending`
# - 位置载荷：`Fine(module)`、`Some(value)`
# - 记录载荷：`Call { symbol, arguments, return_type }`

micro build_valkyrie_pattern_grammar() -> Grammar {
    let mut g: GrammarBuilder = GrammarBuilder::new()
    let ident: i32 = g.token_kind("identifier")
    let comma: i32 = g.symbol(",")
    let lparen: i32 = g.symbol("(")
    let rparen: i32 = g.symbol(")")
    let lbrace: i32 = g.symbol("\{")
    let rbrace: i32 = g.symbol("\}")
    let binding: i32 = g.named("binding", ident)
    let positional_bindings: i32 = g.delimited_by(g.separated_by(binding, comma, false), lparen, rparen)
    let record_bindings: i32 = g.delimited_by(g.separated_by(binding, comma, true), lbrace, rbrace)
    let name_node: i32 = g.named("name", ident)
    let positional: i32 = g.named("variant_positional", g.sequence([name_node, positional_bindings]))
    let record: i32 = g.named("variant_record", g.sequence([name_node, record_bindings]))
    let bare: i32 = g.named("variant_name", name_node)
    let literal_int: i32 = g.named("literal", g.token_kind("integer"))
    let literal_float: i32 = g.named("literal", g.token_kind("float"))
    let literal_text: i32 = g.named("literal", g.token_kind("text"))
    let literal_char: i32 = g.named("literal", g.token_kind("character"))
    let body: i32 = g.choose([literal_int, literal_float, literal_text, literal_char, positional, record, bare])
    g.rule("pattern", body)
    return g.build()
}

micro val_parse_tokens(tokens: [ValToken]) -> [ParseToken] {
    let mut out: ArrayList<ParseToken> = ArrayList::new(tokens.length())
    let mut index: usize = 0
    while index < tokens.length() {
        let token: ValToken = tokens⁅index⁆
        out.push(parse_token(token.kind, token.text, token.span.start, token.span.stop))
        index = index + 1
    }
    return out.to_array()
}

micro val_tree_first_leaf(tree: GreenTree, node_index: i32, tokens: [ParseToken]) -> utf8 {
    if node_index < 0 || (node_index as usize) >= tree.nodes.length() {
        return ""
    }
    let node: GreenNode = tree.nodes⁅node_index as usize⁆
    if node.token_index >= 0 {
        if (node.token_index as usize) < tokens.length() {
            return tokens⁅node.token_index as usize⁆.text
        }
        return ""
    }
    let mut index: usize = 0
    while index < node.children.length() {
        let text: utf8 = val_tree_first_leaf(tree, node.children⁅index⁆, tokens)
        if text.length() > 0 {
            return text
        }
        index = index + 1
    }
    return ""
}

micro val_tree_find_kind(tree: GreenTree, node_index: i32, kind: utf8) -> i32 {
    if node_index < 0 || (node_index as usize) >= tree.nodes.length() {
        return -1
    }
    let node: GreenNode = tree.nodes⁅node_index as usize⁆
    if node.kind == kind {
        return node_index
    }
    if node.token_index >= 0 {
        return -1
    }
    let mut index: usize = 0
    while index < node.children.length() {
        let found: i32 = val_tree_find_kind(tree, node.children⁅index⁆, kind)
        if found >= 0 {
            return found
        }
        index = index + 1
    }
    return -1
}

micro val_tree_collect_bindings(tree: GreenTree, node_index: i32, tokens: [ParseToken], out: ArrayList<utf8>) -> unit {
    if node_index < 0 || (node_index as usize) >= tree.nodes.length() {
        return
    }
    let node: GreenNode = tree.nodes⁅node_index as usize⁆
    if node.kind == "binding" {
        out.push(val_tree_first_leaf(tree, node_index, tokens))
        return
    }
    if node.token_index >= 0 {
        return
    }
    let mut index: usize = 0
    while index < node.children.length() {
        val_tree_collect_bindings(tree, node.children⁅index⁆, tokens, out)
        index = index + 1
    }
}

micro val_pattern_from_tree(
    tree: GreenTree,
    root: i32,
    tokens: [ParseToken],
    start: usize,
    stop: usize
) -> ValkyriePattern {
    let mut bindings: ArrayList<utf8> = ArrayList::new(4)
    val_tree_collect_bindings(tree, root, tokens, bindings)
    let span: ValkyrieSpan = ValkyrieSpan { start: start, stop: stop }
    let literal_index: i32 = val_tree_find_kind(tree, root, "literal")
    if literal_index >= 0 {
        return ValkyriePattern {
            kind: "literal",
            text: val_tree_first_leaf(tree, literal_index, tokens),
            bindings: bindings.to_array(),
            span: span
        }
    }
    let name_index: i32 = val_tree_find_kind(tree, root, "name")
    let variant_text: utf8 = val_tree_first_leaf(tree, name_index, tokens)
    if val_tree_find_kind(tree, root, "variant_positional") >= 0 {
        return ValkyriePattern {
            kind: "variant_positional",
            text: variant_text,
            bindings: bindings.to_array(),
            span: span
        }
    }
    if val_tree_find_kind(tree, root, "variant_record") >= 0 {
        return ValkyriePattern {
            kind: "variant_record",
            text: variant_text,
            bindings: bindings.to_array(),
            span: span
        }
    }
    return ValkyriePattern {
        kind: "variant_name",
        text: variant_text,
        bindings: bindings.to_array(),
        span: span
    }
}
