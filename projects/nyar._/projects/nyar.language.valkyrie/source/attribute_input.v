namespace nyar.language.valkyrie;
using nyar.language.valkyrie;
using std.data.text.valkyrie;

# 仅在存在 `::` 时归一化为 `.`，常见点分路径直接复用原文本避免分配。
micro valkyrie_normalize_separators(text: utf8) -> utf8 {
    let bytes: usize = text.byte_length()
    let mut index: usize = 0
    while index + 1 < bytes {
        if text.byte_at(index) == b':' && text.byte_at(index + 1) == b':' {
            return text.replace("::", ".")
        }
        index = index + 1
    }
    return text
}

micro attribute_path(module: ValkyrieModule, expression: i32) -> utf8 {
    if expression < 0 || expression as usize >= module.expressions.length() { return "" }
    let node: ValkyrieExpression = module.expressions⁅expression as usize⁆
    if !valkyrie_function_form_is_ordinary(node.form) { return "" }
    match node.kind {
        case Name { path, applied_types }:
            if applied_types.length() != 0 { return "" }
            return valkyrie_normalize_separators(path)
        case Field { object, field }:
            let prefix: utf8 = attribute_path(module, object)
            if prefix.length() == 0 { return "" }
            return prefix ++ "." ++ field
        else: return ""
    }
}

micro attribute_string(module: ValkyrieModule, argument: ValkyrieAttributeArgument) -> utf8 {
    let id: i32 = argument.expression
    if id < 0 || id as usize >= module.expressions.length() { return "" }
    match module.expressions⁅id as usize⁆.kind {
        case StringLiteral { value, quote, quote_prefix, template }:
            if !template && quote_prefix.length() == 0 && quote == '"' { return value }
        else: return ""
    }
    return ""
}
