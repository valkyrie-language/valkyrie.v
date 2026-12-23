namespace nyar.language.valkyrie;

using nyar.language.valkyrie;

using std.data.text.valkyrie;

# 类型身份与元组归一化：
# - `()` 是 unit（零元组），`(T)` 是分组后的 T，`(T,)` 是单元素元组。
# - 类型比较基于归一化后的结构文本，不依赖未归一化的显示拼写。
# - 元组类型按元素个数组装方法检索键，使 `(T,)` 实现可匹配 `(i64,)` 接收者。

# 语法边界构建类型结构节点：显示文本到节点只在这里解析一次。
# 0=名义，1=数组，2=引用，3=函数，4=元组/分组，5=原始指针，6=可选。
micro valkyrie_type_node(ty: utf8) -> ValkyrieTypeNode {
    let trimmed: utf8 = valkyrie_trim_type_text(ty)
    if trimmed.length() == 0 || valkyrie_type_is_canonical_text(trimmed) {
        return ValkyrieTypeNode {
            kind: 0,
            inner: trimmed,
            parameters: [],
            return_type: "",
            prefix_len: 0 as usize
        }
    }
    if trimmed.length() >= 3 && trimmed.starts_with("[") && trimmed.ends_with("]") {
        return ValkyrieTypeNode {
            kind: 1,
            inner: valkyrie_trim_type_text(trimmed.slice(1, trimmed.length() - 2)),
            parameters: [],
            return_type: "",
            prefix_len: 1 as usize
        }
    }
    if trimmed.length() >= 2 && trimmed.starts_with("&") {
        let rest: utf8 = valkyrie_trim_type_text(trimmed.slice(1, trimmed.length() - 1))
        let mut target: utf8 = rest
        if rest.starts_with("mut") && rest.length() > 3 {
            target = valkyrie_trim_type_text(rest.slice(3, rest.length() - 3))
        }
        return ValkyrieTypeNode {
            kind: 2,
            inner: target,
            parameters: [],
            return_type: "",
            prefix_len: 1 as usize
        }
    }
    if (trimmed.starts_with("micro(") || trimmed.starts_with("fn(")) && valkyrie_type_arrow_index(trimmed) > 0 {
        let arrow: i32 = valkyrie_type_arrow_index(trimmed)
        let mut prefix: usize = 3 as usize
        if trimmed.starts_with("micro(") {
            prefix = 6 as usize
        }
        let left: utf8 = trimmed.slice(0, arrow as usize).trim()
        let mut params: [utf8] = []
        if left.length() >= prefix + 1 {
            params = valkyrie_split_type_list(left.slice(prefix, left.length() - prefix - 1))
        }
        return ValkyrieTypeNode {
            kind: 3,
            inner: left,
            parameters: params,
            return_type: trimmed.slice(arrow as usize + 2, trimmed.length() - arrow as usize - 2).trim(),
            prefix_len: prefix
        }
    }
    if trimmed.length() >= 2 && trimmed.starts_with("(") && trimmed.ends_with(")") {
        let inside: utf8 = valkyrie_trim_type_text(trimmed.slice(1, trimmed.length() - 2))
        let mut parts: [utf8] = []
        if inside.length() > 0 {
            parts = valkyrie_split_type_list(inside)
        }
        return ValkyrieTypeNode {
            kind: 4,
            inner: inside,
            parameters: parts,
            return_type: "",
            prefix_len: 1 as usize
        }
    }
    if trimmed.length() >= 2 && (trimmed.starts_with("◇") || trimmed.starts_with("◆")) {
        return ValkyrieTypeNode {
            kind: 5,
            inner: valkyrie_trim_type_text(trimmed.slice(1, trimmed.length() - 1)),
            parameters: [],
            return_type: "",
            prefix_len: 1 as usize
        }
    }
    if trimmed.length() >= 2 && trimmed.ends_with("?") {
        return ValkyrieTypeNode {
            kind: 6,
            inner: valkyrie_trim_type_text(trimmed.slice(0, trimmed.length() - 1)),
            parameters: [],
            return_type: "",
            prefix_len: 0 as usize
        }
    }
    return ValkyrieTypeNode {
        kind: 0,
        inner: trimmed,
        parameters: [],
        return_type: "",
        prefix_len: 0 as usize
    }
}

# 原始指针类型：`◇T` 只读、`◆T` 可变。
micro valkyrie_type_is_raw_pointer(ty: utf8) -> bool {
    let trimmed: utf8 = valkyrie_trim_type_text(ty)
    if trimmed.length() < 2 {
        return false
    }
    let prefix: utf8 = trimmed.slice(0, 1)
    return prefix == "◇" || prefix == "◆"
}

# 简单类型文本判定：仅含 ASCII 标识符/点号字符，不含任何需要规范化的结构记号。
# 对此类文本，`valkyrie_type_canonical(trim)` 恒等于 `trim`，可跳过递归规范化与字符串重建。
micro valkyrie_type_is_canonical_text(ty: utf8) -> bool {
    let bytes: usize = ty.byte_length()
    let mut index: usize = 0
    while index < bytes {
        let byte: u8 = ty.byte_at(index)
        if byte >= 0x80 as u8 {
            return false
        }
        if byte == 38 as u8 || byte == 40 as u8 || byte == 41 as u8
            || byte == 60 as u8 || byte == 62 as u8
            || byte == 91 as u8 || byte == 93 as u8
            || byte == 63 as u8 || byte == 44 as u8 {
            return false
        }
        index = index + 1
    }
    return true
}

# 顶层逗号判定：按字节扫描推进，避免逐码点切片带来的 O(n²) 成本。
micro valkyrie_type_has_top_level_comma(inner: utf8) -> bool {
    let bytes: usize = inner.byte_length()
    let mut depth: i32 = 0
    let mut byte_index: usize = 0
    while byte_index < bytes {
        let byte: u8 = inner.byte_at(byte_index)
        if byte == 60 as u8 || byte == 40 as u8 || byte == 91 as u8 {
            depth = depth + 1
        }
        else if byte == 62 as u8 || byte == 41 as u8 || byte == 93 as u8 {
            if depth > 0 {
                depth = depth - 1
            }
        }
        else if byte == 44 as u8 && depth == 0 {
            return true
        }
        else if byte == 0xE2 as u8 && byte_index + 2 < bytes
            && inner.byte_at(byte_index + 1) == 0x9F as u8 {
            let third: u8 = inner.byte_at(byte_index + 2)
            if third == 0xA8 as u8 {
                depth = depth + 1
            }
            else if third == 0xA9 as u8 {
                if depth > 0 {
                    depth = depth - 1
                }
            }
        }
        let width: usize = inner.char_width_at(byte_index)
        if width == 0 {
            byte_index = byte_index + 1
        }
        else {
            byte_index = byte_index + width
        }
    }
    return false
}

micro valkyrie_type_tuple_arity(ty: utf8) -> i32 {
    let trimmed: utf8 = valkyrie_trim_type_text(ty)
    if !trimmed.starts_with("(") || !trimmed.ends_with(")") || trimmed.length() < 3 {
        return -1
    }
    let inner: utf8 = trimmed.slice(1, trimmed.length() - 2).trim()
    if inner.length() == 0 {
        return 0
    }
    if !valkyrie_type_has_top_level_comma(inner) {
        return -1
    }
    let parts: [utf8] = valkyrie_split_type_list(inner)
    return parts.length() as i32
}

micro valkyrie_type_canonical(ty: utf8) -> utf8 {
    let trimmed: utf8 = valkyrie_trim_type_text(ty)
    if trimmed.length() == 0 {
        return trimmed
    }
    if trimmed.starts_with("micro(") || trimmed.starts_with("mezzo(")
        || trimmed.starts_with("macro(") || trimmed.starts_with("fn(") {
        return trimmed
    }
    if trimmed == "()" {
        return "unit"
    }
    if trimmed.starts_with("&") {
        let rest: utf8 = trimmed.slice(1, trimmed.length() - 1).trim()
        if rest.starts_with("mut") && rest.length() > 3 {
            return "&mut" ++ valkyrie_type_canonical(rest.slice(3, rest.length() - 3).trim())
        }
        return "&" ++ valkyrie_type_canonical(rest)
    }
    if trimmed.starts_with("◇") || trimmed.starts_with("◆") {
        let prefix: utf8 = trimmed.slice(0, 1)
        return prefix ++ valkyrie_type_canonical(trimmed.slice(1, trimmed.length() - 1))
    }
    if valkyrie_type_is_array_sugar(trimmed) {
        let inner: utf8 = valkyrie_type_canonical(trimmed.slice(1, trimmed.length() - 2))
        return "[" ++ inner ++ "]"
    }
    if trimmed.starts_with("(") && trimmed.ends_with(")") && trimmed.length() >= 2 {
        let inner: utf8 = trimmed.slice(1, trimmed.length() - 2).trim()
        if inner.length() == 0 {
            return "unit"
        }
        if !valkyrie_type_has_top_level_comma(inner) {
            return valkyrie_type_canonical(inner)
        }
        let parts: [utf8] = valkyrie_split_type_list(inner)
        let mut result: utf8 = "("
        let mut index: usize = 0
        while index < parts.length() {
            if index > 0 {
                result = result ++ ","
            }
            result = result ++ valkyrie_type_canonical(parts⁅index⁆)
            index = index + 1
        }
        if parts.length() == 1 {
            result = result ++ ","
        }
        result = result ++ ")"
        return result
    }
    let base: utf8 = valkyrie_type_base(trimmed)
    let args: [utf8] = valkyrie_type_arguments(trimmed)
    if args.length() > 0 {
        let mut result: utf8 = ""
        let mut index: usize = 0
        while index < args.length() {
            if index > 0 {
                result = result ++ ","
            }
            result = result ++ valkyrie_type_canonical(args⁅index⁆)
            index = index + 1
        }
        return base ++ "<" ++ result ++ ">"
    }
    return trimmed
}

micro valkyrie_type_is_tuple_type(ty: utf8) -> bool {
    return valkyrie_type_tuple_arity(ty) > 0
}

# 方法检索键：单元类型保持 `unit`，元组按 arity 归并，数组走既有 `Array` 通道。
# 内建文本别名与标准库声明类型共用同一所有者身份（`utf8`/`string` → `Utf8Text`，`utf16` → `Utf16Text`）。
micro valkyrie_method_owner_key(ty: utf8) -> utf8 {
    let trimmed: utf8 = valkyrie_trim_type_text(ty)
    let arity: i32 = valkyrie_type_tuple_arity(trimmed)
    if arity > 0 {
        return "__tuple" ++ "{arity}"
    }
    let base_text: utf8 = valkyrie_normalize_separators(valkyrie_type_base(trimmed))
    let base: utf8 = valkyrie_type_last_segment(base_text)
    if valkyrie_type_is_array_sugar(trimmed) {
        return "std.collection.Array"
    }
    if base_text == "utf8" || base_text == "string" {
        return "std.text.Utf8Text"
    }
    if base_text == "utf16" {
        return "std.text.Utf16Text"
    }
    if base_text.length() > base.length() {
        return base_text
    }
    return base
}
