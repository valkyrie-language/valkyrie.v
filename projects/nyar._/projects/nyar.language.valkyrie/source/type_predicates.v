namespace nyar.language.valkyrie;

using nyar.language.valkyrie;
using nyar.language.valkyrie.hir;
using nyar.language.valkyrie.mir;

# 语言类型引用/根追踪资格：目标 lowering 不解释类型文本或引用规则。

micro valkyrie_type_is_reference(ty: utf8) -> bool {
    return mir_type_is_reference(ty)
}

# 根槽保守判定：类型未知（空串）时按引用追踪，避免遗漏对象根。
micro valkyrie_type_may_track(ty: utf8) -> bool {
    let text: utf8 = ty.trim()
    if text.length() == 0 {
        return true
    }
    return mir_type_is_reference(text)
}

# 指针被指对象语义与整数符号性：目标 lowering 接收已确定的类型事实。
micro valkyrie_pointer_pointee(ty: utf8) -> utf8 {
    let trimmed: utf8 = ty.trim()
    if trimmed.length() < 2 {
        return ""
    }
    let prefix: utf8 = trimmed.slice(0, 1)
    if prefix != "◇" && prefix != "◆" {
        return ""
    }
    return trimmed.slice(1, trimmed.length() - 1).trim()
}

enums ValkyriePointeeWidth {
    Bytes1
    Bytes2
    Bytes4
    Bytes8
    Unknown
}

micro valkyrie_pointee_width(ty: utf8) -> ValkyriePointeeWidth {
    if ty == "u8" || ty == "i8" || ty == "bool" {
        return Bytes1
    }
    if ty == "u16" || ty == "i16" {
        return Bytes2
    }
    if ty == "u32" || ty == "i32" || ty == "char" || ty == "f32" {
        return Bytes4
    }
    if ty == "u64" || ty == "i64" || ty == "f64" || ty == "usize" || ty == "isize" {
        return Bytes8
    }
    return Unknown
}

micro valkyrie_pointee_signed(ty: utf8) -> bool {
    if ty == "i8" || ty == "i16" || ty == "i32" || ty == "i64" || ty == "isize" {
        return true
    }
    return false
}

micro valkyrie_type_is_unsigned(ty: utf8) -> bool {
    if ty == "u8" || ty == "u16" || ty == "u32" || ty == "u64" || ty == "usize" || ty == "char" {
        return true
    }
    return false
}

micro valkyrie_is_concat_operator(op: ValkyrieBinaryOperator) -> bool {
    match op {
        case Concat:
            return true
        else:
            return false
    }
}

enums ValkyrieIntegerNormalize {
    Sign8
    Sign16
    Sign32
    Zero8
    Zero16
    Zero32
    Wide
}

micro valkyrie_integer_normalize_of(ty: utf8) -> ValkyrieIntegerNormalize {
    if ty == "i8" { return Sign8 }
    if ty == "i16" { return Sign16 }
    if ty == "i32" { return Sign32 }
    if ty == "u8" { return Zero8 }
    if ty == "u16" { return Zero16 }
    if ty == "u32" { return Zero32 }
    if ty == "char" { return Zero32 }
    return Wide
}

micro valkyrie_integer_needs_normalize(op: ValkyrieIntegerNormalize) -> bool {
    match op {
        case Wide:
            return false
        case _:
            return true
    }
}

# 数组类型 `[T]` 的元素是否为托管引用。
micro valkyrie_array_element_is_reference(ty: utf8) -> bool {
    let text: utf8 = ty.trim()
    if text.starts_with("[") && text.ends_with("]") && text.length() >= 3 {
        return mir_type_is_reference(text.slice(1, text.length() - 2).trim())
    }
    return false
}

# 元组类型 `(T1, T2, ...)` 的引用元素偏移（元素槽从 16 字节头之后开始）。
micro valkyrie_tuple_reference_offsets(ty: utf8) -> [u32] {
    let text: utf8 = ty.trim()
    let mut result: ArrayList<u32> = ArrayList::new(0)
    if !(text.starts_with("(") && text.ends_with(")") && text.length() >= 3) {
        return result.to_array()
    }
    let inner: utf8 = text.slice(1, text.length() - 2)
    let mut depth: i32 = 0
    let mut start: usize = 0
    let mut element_index: usize = 0
    let mut index: usize = 0
    while index <= inner.length() {
        let at_end: bool = index == inner.length()
        let ch: utf8 = if at_end { "" } else { inner.slice(index, 1) }
        if ch == "(" || ch == "[" || ch == "<" {
            depth = depth + 1
        }
        else if ch == ")" || ch == "]" || ch == ">" {
            if depth > 0 {
                depth = depth - 1
            }
        }
        if at_end || (ch == "," && depth == 0) {
            let part: utf8 = inner.slice(start, index - start).trim()
            if mir_type_is_reference(part) {
                result.push((16 + element_index * 8) as u32)
            }
            element_index = element_index + 1
            start = index + 1
        }
        index = index + 1
    }
    return result.to_array()
}

