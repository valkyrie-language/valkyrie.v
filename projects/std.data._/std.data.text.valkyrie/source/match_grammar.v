namespace std.data.text.valkyrie;

using std.data.text.valkyrie;

using std.collection::{ArrayList};
using std.data.parser::{
    Grammar, GrammarBuilder, GreenNode, GreenTree, ParseToken, ParseVocabulary, parse_token
};

# Valkyrie match 模式语法：使用 std.data.parser 组合子框架描述，
# 是 P0-A 增量解析框架的首个真实语言消费者。
#
# 模式形态：
# - 字面量：integer / float / text / character
# - 变体名：`Pending`
# - 位置载荷：`Fine(module)`、`Some(value)`
# - 记录载荷：`Call { symbol, arguments, return_type }`

micro valkyrie_parse_vocabulary() -> ParseVocabulary {
    return ParseVocabulary {
        eof_kind: val_token_kind_text(EndOfFile),
        keyword_kind: val_token_kind_text(Identifier),
        symbol_kind: val_token_kind_text(Symbol)
    }
}

# 惰性模式语法占位：只有真正解析 match 模式时才构建完整语法。
micro empty_valkyrie_pattern_grammar() -> Grammar {
    return Grammar {
        nodes: [],
        rules: [],
        vocabulary: ParseVocabulary { eof_kind: "", keyword_kind: "", symbol_kind: "" }
    }
}

micro build_valkyrie_pattern_grammar() -> Grammar {
    let mut g: GrammarBuilder = GrammarBuilder::new(valkyrie_parse_vocabulary())
    let ident: i32 = g.token_kind("identifier")
    let comma: i32 = g.symbol(",")
    let lparen: i32 = g.symbol("(")
    let rparen: i32 = g.symbol(")")
    let lbrace: i32 = g.symbol("\{")
    let rbrace: i32 = g.symbol("\}")
    let colon: i32 = g.symbol(":")
    let binding_plain: i32 = g.named("binding_plain", ident)
    let binding_rename: i32 = g.named("binding_rename", g.sequence([ident, colon, ident]))
    let binding: i32 = g.named("binding", g.choose([binding_rename, binding_plain]))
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
        out.push(parse_token(val_token_kind_text(token.kind), token.text, token.span.start, token.span.stop))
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

micro val_tree_last_leaf(tree: GreenTree, node_index: i32, tokens: [ParseToken]) -> utf8 {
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
    let mut index: i32 = node.children.length() as i32 - 1
    while index >= 0 {
        let text: utf8 = val_tree_last_leaf(tree, node.children⁅index as usize⁆, tokens)
        if text.length() > 0 {
            return text
        }
        index = index - 1
    }
    return ""
}

micro val_tree_collect_bindings(tree: GreenTree, node_index: i32, tokens: [ParseToken], names: ArrayList<utf8>, fields: ArrayList<utf8>) -> unit {
    if node_index < 0 || (node_index as usize) >= tree.nodes.length() {
        return
    }
    let node: GreenNode = tree.nodes⁅node_index as usize⁆
    if node.kind == "binding" {
        let field_text: utf8 = val_tree_first_leaf(tree, node_index, tokens)
        fields.push(field_text)
        let rename_index: i32 = val_tree_find_kind(tree, node_index, "binding_rename")
        if rename_index >= 0 {
            names.push(val_tree_last_leaf(tree, rename_index, tokens))
        }
        else {
            names.push(field_text)
        }
        return
    }
    if node.token_index >= 0 {
        return
    }
    let mut index: usize = 0
    while index < node.children.length() {
        val_tree_collect_bindings(tree, node.children⁅index⁆, tokens, names, fields)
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
    let mut binding_fields: ArrayList<utf8> = ArrayList::new(4)
    val_tree_collect_bindings(tree, root, tokens, bindings, binding_fields)
    let span: ValkyrieSpan = ValkyrieSpan { start: start, stop: stop }
    let literal_index: i32 = val_tree_find_kind(tree, root, "literal")
    if literal_index >= 0 {
        return ValkyriePattern {
            kind: Literal,
            text: val_tree_first_leaf(tree, literal_index, tokens),
            bindings: bindings.to_array(),
            binding_fields: binding_fields.to_array(),
            span: span
        }
    }
    let name_index: i32 = val_tree_find_kind(tree, root, "name")
    let variant_text: utf8 = val_tree_first_leaf(tree, name_index, tokens)
    if val_tree_find_kind(tree, root, "variant_positional") >= 0 {
        return ValkyriePattern {
            kind: VariantPositional,
            text: variant_text,
            bindings: bindings.to_array(),
            binding_fields: binding_fields.to_array(),
            span: span
        }
    }
    if val_tree_find_kind(tree, root, "variant_record") >= 0 {
        return ValkyriePattern {
            kind: VariantRecord,
            text: variant_text,
            bindings: bindings.to_array(),
            binding_fields: binding_fields.to_array(),
            span: span
        }
    }
    return ValkyriePattern {
        kind: VariantName,
        text: variant_text,
        bindings: bindings.to_array(),
        binding_fields: binding_fields.to_array(),
        span: span
    }
}
