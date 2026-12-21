namespace nyar.language.valkyrie;

using std.data.text.valkyrie;
using nyar.language.valkyrie.hir;

# Valkyrie 语义分析：跨包符号绑定、泛型实例化、类型检查与 HIR 构造。
# 每个失败仅记录首个诊断；调用方按 stage 判断失败归因。

structure ValkyrieFunctionSymbol {
    symbol: utf8
    package_name: utf8
    namespace_name: utf8
    owner_type: utf8
    name: utf8
    module_index: usize
    function_index: usize
    param_names: [utf8]
    param_types: [utf8]
    return_type: utf8
    type_parameters: [utf8]
    is_private: bool
    is_exported: bool
    has_self: bool
}

structure ValkyrieLocal {
    name: utf8
    ty: utf8
    is_mutable: bool
}

structure ValkyrieModuleAnnotation {
    expr_types: [utf8]
    call_symbols: [utf8]
    variant_types: [utf8]
    variant_names: [utf8]
    pattern_types: [utf8]
    method_receivers: [i32]
}

structure ValkyriePatternLayout {
    ok: bool
    message: utf8
    field_names: [utf8]
    binding_types: [utf8]
}

structure ValkyrieCandidateMatch {
    ok: bool
    return_type: utf8
    expected_types: [utf8]
    # 候选匹配是否依赖数组容器强制转换（ArrayList/List/Array 充当 [T]）。
    # 选择重载时精确匹配优先，两侧同精度才报歧义。
    coerced: bool
}

structure ValkyrieBindOutcome {
    ok: bool
    bindings: [utf8]
    expected: utf8
    coerced: bool
}

structure ValkyrieBoundMap {
    params: [utf8]
    args: [utf8]
}

micro valkan_push<T>(items: [T], value: T) -> [T] {
    let mut list: ArrayList<T> = ArrayList::new(items.length() + 1)
    let mut index: usize = 0
    while index < items.length() {
        list.push(items⁅index⁆)
        index = index + 1
    }
    list.push(value)
    return list.to_array()
}

micro valkan_string_list_contains(items: [utf8], value: utf8) -> bool {
    let mut index: usize = 0
    while index < items.length() {
        if items⁅index⁆ == value {
            return true
        }
        index = index + 1
    }
    return false
}

micro valkan_string_list_index(items: [utf8], value: utf8) -> i32 {
    let mut index: usize = 0
    while index < items.length() {
        if items⁅index⁆ == value {
            return index as i32
        }
        index = index + 1
    }
    return -1
}

micro valkan_empty_strings(count: usize) -> [utf8] {
    let mut result: ArrayList<utf8> = ArrayList::new(count)
    let mut index: usize = 0
    while index < count {
        result.push("")
        index = index + 1
    }
    return result.to_array()
}

micro valkan_filled_i32(count: usize, value: i32) -> [i32] {
    let mut result: ArrayList<i32> = ArrayList::new(count)
    let mut index: usize = 0
    while index < count {
        result.push(value)
        index = index + 1
    }
    return result.to_array()
}

micro valkyrie_unwrap_reference(ty: utf8) -> utf8 {
    let mut text: utf8 = valkyrie_trim_type_text(ty)
    while text.starts_with("&") {
        text = valkyrie_trim_type_text(text.slice(1, text.length() - 1))
        if text.starts_with("mut ") {
            text = valkyrie_trim_type_text(text.slice(4, text.length() - 4))
        }
    }
    return text
}

micro valkyrie_normalize_optional(ty: utf8) -> utf8 {
    let text: utf8 = valkyrie_trim_type_text(ty)
    if text.ends_with("?") && text.length() >= 2 {
        let inner: utf8 = valkyrie_trim_type_text(text.slice(0, text.length() - 1))
        if inner.length() > 0 {
            return "Option<" ++ inner ++ ">"
        }
    }
    return text
}

micro valkyrie_strip_mut_prefix(ty: utf8) -> utf8 {
    let text: utf8 = valkyrie_trim_type_text(ty)
    if text.starts_with("mut") && text.length() > 3 {
        let rest: utf8 = valkyrie_trim_type_text(text.slice(3, text.length() - 3))
        if rest.length() > 0 {
            return rest
        }
    }
    return text
}

micro valkyrie_type_base(ty: utf8) -> utf8 {
    let text: utf8 = valkyrie_trim_type_text(ty)
    let byte_length: usize = text.byte_length()
    let mut byte_index: usize = 0
    let mut scalar_index: usize = 0
    while byte_index < byte_length {
        let byte: u8 = text.byte_at(byte_index)
        if byte == 60 {
            return text.slice(0, scalar_index)
        }
        if byte == 0xE2 && byte_index + 2 < byte_length
            && text.byte_at(byte_index + 1) == 0x9F && text.byte_at(byte_index + 2) == 0xA8 {
            return text.slice(0, scalar_index)
        }
        let width: usize = text.char_width_at(byte_index)
        if width == 0 {
            byte_index = byte_index + 1
        }
        else {
            byte_index = byte_index + width
        }
        scalar_index = scalar_index + 1
    }
    return text
}

micro valkyrie_type_arrow_index(ty: utf8) -> i32 {
    let mut index: usize = 0
    while index + 1 < ty.length() {
        if ty.slice(index, 2) == "->" {
            return index as i32
        }
        index = index + 1
    }
    return -1
}

micro valkyrie_type_generic_first_arg(ty: utf8) -> utf8 {
    let text: utf8 = valkyrie_trim_type_text(ty)
    let byte_length: usize = text.byte_length()
    let mut byte_index: usize = 0
    let mut scalar_index: usize = 0
    let mut open_scalar: i32 = -1
    let mut open_byte: usize = 0
    while byte_index < byte_length {
        let byte: u8 = text.byte_at(byte_index)
        let is_open: bool = byte == 60
            || (byte == 0xE2 && byte_index + 2 < byte_length
                && text.byte_at(byte_index + 1) == 0x9F && text.byte_at(byte_index + 2) == 0xA8)
        if is_open {
            open_scalar = scalar_index as i32
            open_byte = byte_index
            break
        }
        let width: usize = text.char_width_at(byte_index)
        if width == 0 {
            byte_index = byte_index + 1
        }
        else {
            byte_index = byte_index + width
        }
        scalar_index = scalar_index + 1
    }
    if open_scalar < 0 {
        return ""
    }
    let start_scalar: usize = open_scalar as usize + 1
    let mut depth: i32 = 0
    let mut cursor_byte: usize = open_byte
    let mut cursor_scalar: usize = open_scalar as usize
    let mut stop_scalar: i32 = -1
    while cursor_byte < byte_length {
        let byte: u8 = text.byte_at(cursor_byte)
        let is_open: bool = byte == 60 || byte == 91 || byte == 40
            || (byte == 0xE2 && cursor_byte + 2 < byte_length
                && text.byte_at(cursor_byte + 1) == 0x9F && text.byte_at(cursor_byte + 2) == 0xA8)
        let is_close: bool = byte == 62 || byte == 93 || byte == 41
            || (byte == 0xE2 && cursor_byte + 2 < byte_length
                && text.byte_at(cursor_byte + 1) == 0x9F && text.byte_at(cursor_byte + 2) == 0xA9)
        if is_open {
            depth = depth + 1
        }
        else if is_close {
            if depth == 1 {
                stop_scalar = cursor_scalar as i32
                break
            }
            depth = depth - 1
        }
        else if byte == 44 && depth == 1 {
            stop_scalar = cursor_scalar as i32
            break
        }
        let width: usize = text.char_width_at(cursor_byte)
        if width == 0 {
            cursor_byte = cursor_byte + 1
        }
        else {
            cursor_byte = cursor_byte + width
        }
        cursor_scalar = cursor_scalar + 1
    }
    if stop_scalar < 0 || stop_scalar as usize <= start_scalar {
        return ""
    }
    return text.slice(start_scalar, stop_scalar as usize - start_scalar).trim()
}

micro valkyrie_type_last_segment(name: utf8) -> utf8 {
    let byte_length: usize = name.byte_length()
    if byte_length == 0 {
        return name
    }
    let mut byte_index: usize = 0
    let mut scalar_index: usize = 0
    let mut segment_start: usize = 0
    let mut found: bool = false
    let mut last_start: usize = 0
    let mut last_count: usize = 0
    while byte_index < byte_length {
        let byte: u8 = name.byte_at(byte_index)
        let mut separator: usize = 0
        if byte == 46 {
            separator = 1
        }
        else if byte == 58 && byte_index + 1 < byte_length && name.byte_at(byte_index + 1) == 58 {
            separator = 2
        }
        if separator > 0 {
            if scalar_index > segment_start {
                found = true
                last_start = segment_start
                last_count = scalar_index - segment_start
            }
            let width: usize = name.char_width_at(byte_index)
            let mut char_count: usize = separator
            if width > char_count {
                char_count = width
            }
            byte_index = byte_index + separator
            scalar_index = scalar_index + char_count
            segment_start = scalar_index
        }
        else {
            let width: usize = name.char_width_at(byte_index)
            if width == 0 {
                byte_index = byte_index + 1
            }
            else {
                byte_index = byte_index + width
            }
            scalar_index = scalar_index + 1
        }
    }
    if scalar_index > segment_start {
        found = true
        last_start = segment_start
        last_count = scalar_index - segment_start
    }
    if !found {
        if name.contains("::") {
            return name.replace("::", ".")
        }
        return name
    }
    if last_start == 0 && last_count == scalar_index {
        return name
    }
    return name.slice(last_start, last_count)
}

micro valkyrie_last_separator_index(text: utf8) -> i32 {
    let mut last: i32 = -1
    let mut index: usize = 0
    while index < text.length() {
        let ch: utf8 = text.slice(index, 1)
        if ch == "." {
            last = index as i32
        }
        index = index + 1
    }
    return last
}

micro valkyrie_generic_inner(ty: utf8) -> utf8 {
    let trimmed: utf8 = valkyrie_trim_type_text(ty)
    let byte_length: usize = trimmed.byte_length()
    let mut byte_index: usize = 0
    let mut scalar_index: usize = 0
    let mut open_scalar: i32 = -1
    let mut open_byte: usize = 0
    while byte_index < byte_length {
        let byte: u8 = trimmed.byte_at(byte_index)
        let is_open: bool = byte == 60
            || (byte == 0xE2 && byte_index + 2 < byte_length
                && trimmed.byte_at(byte_index + 1) == 0x9F && trimmed.byte_at(byte_index + 2) == 0xA8)
        if is_open {
            open_scalar = scalar_index as i32
            open_byte = byte_index
            break
        }
        let width: usize = trimmed.char_width_at(byte_index)
        if width == 0 {
            byte_index = byte_index + 1
        }
        else {
            byte_index = byte_index + width
        }
        scalar_index = scalar_index + 1
    }
    if open_scalar < 0 {
        return ""
    }
    let mut depth: i32 = 0
    let mut cursor_byte: usize = open_byte
    let mut cursor_scalar: usize = open_scalar as usize
    while cursor_byte < byte_length {
        let byte: u8 = trimmed.byte_at(cursor_byte)
        let is_open: bool = byte == 60
            || (byte == 0xE2 && cursor_byte + 2 < byte_length
                && trimmed.byte_at(cursor_byte + 1) == 0x9F && trimmed.byte_at(cursor_byte + 2) == 0xA8)
        let is_close: bool = byte == 62
            || (byte == 0xE2 && cursor_byte + 2 < byte_length
                && trimmed.byte_at(cursor_byte + 1) == 0x9F && trimmed.byte_at(cursor_byte + 2) == 0xA9)
        if is_open {
            depth = depth + 1
        }
        else if is_close {
            depth = depth - 1
            if depth == 0 {
                return trimmed.slice(open_scalar as usize + 1, cursor_scalar - open_scalar as usize - 1)
            }
        }
        let width: usize = trimmed.char_width_at(cursor_byte)
        if width == 0 {
            cursor_byte = cursor_byte + 1
        }
        else {
            cursor_byte = cursor_byte + width
        }
        cursor_scalar = cursor_scalar + 1
    }
    return ""
}

micro valkyrie_split_type_list(inner: utf8) -> [utf8] {
    let mut result: [utf8] = []
    let byte_length: usize = inner.byte_length()
    if byte_length == 0 {
        return result
    }
    let mut depth: i32 = 0
    let mut start: usize = 0
    let mut byte_index: usize = 0
    let mut scalar_index: usize = 0
    while byte_index < byte_length {
        let byte: u8 = inner.byte_at(byte_index)
        let mut is_open: bool = byte == 60 || byte == 40 || byte == 91
        let mut is_close: bool = byte == 62 || byte == 41 || byte == 93
        if byte == 0xE2 && byte_index + 2 < byte_length && inner.byte_at(byte_index + 1) == 0x9F {
            let third: u8 = inner.byte_at(byte_index + 2)
            if third == 0xA8 {
                is_open = true
            }
            else if third == 0xA9 {
                is_close = true
            }
        }
        if is_open {
            depth = depth + 1
        }
        else if is_close {
            if depth > 0 {
                depth = depth - 1
            }
        }
        else if byte == 44 && depth == 0 {
            let part: utf8 = inner.slice(start, scalar_index - start).trim()
            if part.length() > 0 {
                result = valkan_push(result, part)
            }
            start = scalar_index + 1
        }
        let width: usize = inner.char_width_at(byte_index)
        if width == 0 {
            byte_index = byte_index + 1
        }
        else {
            byte_index = byte_index + width
        }
        scalar_index = scalar_index + 1
    }
    if scalar_index > start {
        let tail: utf8 = inner.slice(start, scalar_index - start).trim()
        if tail.length() > 0 {
            result = valkan_push(result, tail)
        }
    }
    return result
}

# 判断类型文本是否按标识符边界引用了给定名称（类型形参名）。
micro valkyrie_type_references_name(ty: utf8, name: utf8) -> bool {
    let target: usize = name.byte_length()
    if target == 0 {
        return false
    }
    let byte_length: usize = ty.byte_length()
    let mut byte_index: usize = 0
    let mut scalar_index: usize = 0
    let mut run_start_scalar: i32 = -1
    let mut run_start_byte: usize = 0
    while byte_index <= byte_length {
        let mut is_part: bool = false
        let mut is_start: bool = false
        if byte_index < byte_length {
            let byte: u8 = ty.byte_at(byte_index)
            is_part = (byte >= 48 && byte <= 57) || (byte >= 65 && byte <= 90) || (byte >= 97 && byte <= 122) || byte == 95
            is_start = (byte >= 65 && byte <= 90) || (byte >= 97 && byte <= 122) || byte == 95
        }
        if is_part {
            if run_start_scalar < 0 && is_start {
                run_start_scalar = scalar_index as i32
                run_start_byte = byte_index
            }
            let width: usize = ty.char_width_at(byte_index)
            if width == 0 {
                byte_index = byte_index + 1
            }
            else {
                byte_index = byte_index + width
            }
            scalar_index = scalar_index + 1
            continue
        }
        if run_start_scalar >= 0 {
            let run_scalar: usize = scalar_index - run_start_scalar as usize
            if byte_index - run_start_byte == target
                && ty.slice(run_start_scalar as usize, run_scalar) == name {
                return true
            }
            run_start_scalar = -1
        }
        if byte_index >= byte_length {
            break
        }
        let width: usize = ty.char_width_at(byte_index)
        if width == 0 {
            byte_index = byte_index + 1
        }
        else {
            byte_index = byte_index + width
        }
        scalar_index = scalar_index + 1
    }
    return false
}

micro valkyrie_owner_type_parameters(owner_type: utf8) -> [utf8] {
    let trimmed: utf8 = valkyrie_trim_type_text(owner_type)
    if trimmed.starts_with("(") && trimmed.ends_with(")") && trimmed.length() >= 3 {
        return valkyrie_split_type_list(trimmed.slice(1, trimmed.length() - 2))
    }
    return valkyrie_split_type_list(valkyrie_generic_inner(owner_type))
}

micro valkyrie_type_arguments(type_name: utf8) -> [utf8] {
    let trimmed: utf8 = valkyrie_trim_type_text(type_name)
    if trimmed.starts_with("(") && trimmed.ends_with(")") && trimmed.length() >= 3 {
        return valkyrie_split_type_list(trimmed.slice(1, trimmed.length() - 2))
    }
    return valkyrie_split_type_list(valkyrie_generic_inner(type_name))
}

micro valkyrie_substitute_type(ty: utf8, params: [utf8], args: [utf8]) -> utf8 {
    let trimmed: utf8 = valkyrie_trim_type_text(ty)
    if trimmed.length() == 0 {
        return trimmed
    }
    let slot: i32 = valkan_string_list_index(params, trimmed)
    if slot >= 0 && slot < args.length() as i32 {
        return args⁅slot as usize⁆
    }
    if trimmed.starts_with("micro(") || trimmed.starts_with("fn(") {
        let mut arrow: i32 = -1
        let mut arrow_scan: usize = 0
        while arrow_scan + 1 < trimmed.length() {
            if trimmed.slice(arrow_scan, 2) == "->" {
                arrow = arrow_scan as i32
                break
            }
            arrow_scan = arrow_scan + 1
        }
        if arrow >= 0 {
            let prefix_len: usize = if trimmed.starts_with("micro(") { 6 as usize } else { 3 as usize }
            let left_text: utf8 = trimmed.slice(0, arrow as usize).trim()
            if left_text.length() >= prefix_len + 1 {
                let params_inner: utf8 = left_text.slice(prefix_len, left_text.length() - prefix_len - 1)
                let param_parts: [utf8] = valkyrie_split_type_list(params_inner)
                let mut result: utf8 = trimmed.slice(0, prefix_len)
                let mut part_index: usize = 0
                while part_index < param_parts.length() {
                    if part_index > 0 {
                        result = result ++ ","
                    }
                    result = result ++ valkyrie_substitute_type(valkyrie_strip_mut_prefix(param_parts⁅part_index⁆), params, args)
                    part_index = part_index + 1
                }
                result = result ++ ")"
                let return_text: utf8 = trimmed.slice(arrow as usize + 2, trimmed.length() - arrow as usize - 2).trim()
                result = result ++ "->" ++ valkyrie_substitute_type(return_text, params, args)
                return result
            }
        }
    }
    if valkyrie_type_is_array_sugar(trimmed) {
        let inner: utf8 = valkyrie_substitute_type(trimmed.slice(1, trimmed.length() - 2), params, args)
        return "[" ++ inner ++ "]"
    }
    if trimmed.starts_with("(") && trimmed.ends_with(")") && trimmed.length() >= 3 {
        let inner_text: utf8 = trimmed.slice(1, trimmed.length() - 2)
        let parts: [utf8] = valkyrie_split_type_list(inner_text)
        let mut result: utf8 = "("
        let mut index: usize = 0
        while index < parts.length() {
            if index > 0 {
                result = result ++ ","
            }
            result = result ++ valkyrie_substitute_type(parts⁅index⁆, params, args)
            index = index + 1
        }
        if parts.length() == 1 && valkyrie_type_has_top_level_comma(inner_text) {
            result = result ++ ","
        }
        result = result ++ ")"
        return result
    }
    let base: utf8 = valkyrie_type_base(trimmed)
    let generic_args: [utf8] = valkyrie_type_arguments(trimmed)
    if generic_args.length() > 0 {
        let mut result: utf8 = base ++ "<"
        let mut index: usize = 0
        while index < generic_args.length() {
            if index > 0 {
                result = result ++ ","
            }
            result = result ++ valkyrie_substitute_type(generic_args⁅index⁆, params, args)
            index = index + 1
        }
        result = result ++ ">"
        return result
    }
    return trimmed
}

micro valkyrie_has_integer_suffix(text: utf8) -> bool {
    let trimmed: utf8 = text.trim()
    if trimmed.starts_with("0x") || trimmed.starts_with("0X")
        || trimmed.starts_with("0b") || trimmed.starts_with("0B")
        || trimmed.starts_with("0o") || trimmed.starts_with("0O") {
        return false
    }
    let suffixes: [utf8] = ["i8", "i16", "i32", "i64", "u8", "u16", "u32", "u64", "isize", "usize", "f32", "f64"]
    let mut index: usize = 0
    while index < suffixes.length() {
        if trimmed.ends_with(suffixes⁅index⁆) {
            return true
        }
        index = index + 1
    }
    return false
}

micro valkyrie_integer_literal_type(text: utf8) -> utf8 {
    let text_trimmed: utf8 = text.trim()
    if text_trimmed == "" {
        return "i64"
    }
    let last: utf8 = text_trimmed.slice(text_trimmed.length() - 1, 1)
    if last == "l" {
        return "i64"
    }
    let mut suffixes: [utf8] = ["i8", "i16", "i32", "i64", "u8", "u16", "u32", "u64", "isize", "usize"]
    let mut index: usize = 0
    while index < suffixes.length() {
        let suffix: utf8 = suffixes⁅index⁆
        if text_trimmed.length() > suffix.length() && text_trimmed.ends_with(suffix) {
            return suffix
        }
        index = index + 1
    }
    return "i64"
}

micro valkyrie_flags_digit(ch: utf8, radix: i64) -> i64 {
    if ch == "0" { return 0 }
    if ch == "1" { return 1 }
    if ch == "2" { return 2 }
    if ch == "3" { return 3 }
    if ch == "4" { return 4 }
    if ch == "5" { return 5 }
    if ch == "6" { return 6 }
    if ch == "7" { return 7 }
    if ch == "8" { return 8 }
    if ch == "9" { return 9 }
    if radix == 16 {
        if ch == "a" || ch == "A" { return 10 }
        if ch == "b" || ch == "B" { return 11 }
        if ch == "c" || ch == "C" { return 12 }
        if ch == "d" || ch == "D" { return 13 }
        if ch == "e" || ch == "E" { return 14 }
        if ch == "f" || ch == "F" { return 15 }
    }
    return -1
}

micro valkyrie_flags_parse_int(text: utf8) -> i64 {
    let trimmed: utf8 = text.trim()
    if trimmed.length() == 0 {
        return -1
    }
    let mut start: usize = 0
    let mut radix: i64 = 10
    if trimmed.length() >= 2 {
        let prefix: utf8 = trimmed.slice(0, 2)
        if prefix == "0x" || prefix == "0X" {
            radix = 16
            start = 2
        }
        else if prefix == "0b" || prefix == "0B" {
            radix = 2
            start = 2
        }
        else if prefix == "0o" || prefix == "0O" {
            radix = 8
            start = 2
        }
    }
    if start >= trimmed.length() {
        return -1
    }
    let max_value: i64 = ((1 as i64) << 62) - (1 as i64) + ((1 as i64) << 62)
    let mut value: i64 = 0
    let mut index: usize = start
    while index < trimmed.length() {
        let digit: i64 = valkyrie_flags_digit(trimmed.slice(index, 1), radix)
        if digit < 0 || digit >= radix {
            return -1
        }
        if value > (max_value - digit) / radix {
            return -1
        }
        value = value * radix + digit
        index = index + 1
    }
    return value
}

micro valkyrie_flags_eval(module: ValkyrieModule, flags_decl: ValkyrieFlags, expr_id: i32, depth: i32) -> i64 {
    if expr_id < 0 || expr_id as usize >= module.expressions.length() || depth > 16 {
        return -1
    }
    let expr: ValkyrieExpression = module.expressions⁅expr_id as usize⁆
    match expr.kind {
        case IntegerLiteral { value }:
            return valkyrie_flags_parse_int(value)
        case Unary { op, operand }:
            let operand_value: i64 = valkyrie_flags_eval(module, flags_decl, operand, depth + 1)
            if operand_value < 0 {
                return -1
            }
            match op {
                case Negate:
                    return -operand_value
                else:
                    return -1
            }
        case Binary { op, left, right }:
            let left_value: i64 = valkyrie_flags_eval(module, flags_decl, left, depth + 1)
            let right_value: i64 = valkyrie_flags_eval(module, flags_decl, right, depth + 1)
            if left_value < 0 || right_value < 0 {
                return -1
            }
            match op {
                case BitOr:
                    return left_value | right_value
                case BitAnd:
                    return left_value & right_value
                case BitXor:
                    return left_value ^ right_value
                case ShiftLeft:
                    return left_value << right_value
                case ShiftRight:
                    return left_value >> right_value
                else:
                    return -1
            }
        case Name { path }:
            let normalized: utf8 = path.replace("::", ".")
            let sep: i32 = valkyrie_last_separator_index(normalized)
            if sep >= 0 {
                let prefix: utf8 = normalized.slice(0, sep as usize)
                if valkyrie_type_last_segment(prefix) != flags_decl.name.name {
                    return -1
                }
            }
            let member_name: utf8 = valkyrie_type_last_segment(normalized)
            let mut index: usize = 0
            while index < flags_decl.members.length() {
                let member: ValkyrieFlagMember = flags_decl.members⁅index⁆
                if member.name == member_name {
                    if member.value_expr < 0 {
                        return -1
                    }
                    return valkyrie_flags_eval(module, flags_decl, member.value_expr, depth + 1)
                }
                index = index + 1
            }
            return -1
        else:
            return -1
    }
}

class ValkyrieAnalyzer {
    _units: [ValkyrieSourceUnit]
    _modules: [ValkyrieModule]
    _symbols: [ValkyrieFunctionSymbol]
    _annotations: [ValkyrieModuleAnnotation]
    _failed: bool
    _error: ValkyrieCompileError
    _current_module: usize
    _current_function: usize
    _current_return_type: utf8
    _current_owner_type: utf8
    _current_type_parameters: [utf8]
    _current_locals: [ValkyrieLocal]
    _current_loop_depth: i32
    _current_has_return: bool
    _expr_types: [utf8]
    _call_symbols: [utf8]
    _variant_types: [utf8]
    _variant_names: [utf8]
    _pattern_types: [utf8]
    _method_receivers: [i32]
    _constant_names: [utf8]
    _constant_types: [utf8]
    _constructor_variants: [utf8]
    _alias_names: [utf8]
    _alias_targets: [utf8]
    _expected_type_hint: utf8
}

imply ValkyrieAnalyzer {
    micro new(units: [ValkyrieSourceUnit], modules: [ValkyrieModule]) -> Self {
        return ValkyrieAnalyzer {
            _units: units,
            _modules: modules,
            _symbols: [],
            _annotations: [],
            _failed: false,
            _error: empty_compile_error(),
            _current_module: 0,
            _current_function: 0,
            _current_return_type: "unit",
            _current_owner_type: "",
            _current_type_parameters: [],
            _current_locals: [],
            _current_loop_depth: 0,
            _current_has_return: false,
            _expr_types: [],
            _call_symbols: [],
            _variant_types: [],
            _variant_names: [],
            _pattern_types: [],
            _method_receivers: [],
            _constant_names: [],
            _constant_types: [],
            _constructor_variants: [],
            _alias_names: [],
            _alias_targets: [],
            _expected_type_hint: ""
        }
    }

    micro clear_expected_type_hint(mut self) -> unit {
        let empty_hint: utf8 = ""
        self._expected_type_hint = empty_hint
    }

    micro failed(self) -> bool {
        return self._failed
    }

    micro error(self) -> ValkyrieCompileError {
        return self._error
    }

    micro modules(self) -> [ValkyrieModule] {
        return self._modules
    }

    micro symbols(self) -> [ValkyrieFunctionSymbol] {
        return self._symbols
    }

    micro annotations(self) -> [ValkyrieModuleAnnotation] {
        return self._annotations
    }

    # 结构化诊断：message 留空，由诊断呈现层按 owner/code 与参数渲染本地化文案。
    micro fail_at_with_arguments(
        mut self,
        stage: CompilationStage,
        code: utf8,
        message: utf8,
        arguments: [DiagnosticArgument],
        module_index: usize,
        span: ValkyrieSpan
    ) -> unit {
        if self._failed {
            return
        }
        if module_index >= self._units.length() {
            self._error = compile_error_with_owner(stage, "nyar.language.valkyrie", code, message, arguments, "", span, 1, 1)
            self._failed = true
            return
        }
        let unit: ValkyrieSourceUnit = self._units⁅module_index⁆
        let position: TextPosition = valkyrie_position_at(unit.source, span.start)
        self._error = compile_error_with_owner(
            stage,
            "nyar.language.valkyrie",
            code,
            message,
            arguments,
            unit.path,
            span,
            position.line,
            position.column
        )
        self._failed = true
    }

    micro collect_constructor_variant_names(mut self) -> unit {
        let mut names: [utf8] = []
        let mut module_index: usize = 0
        while module_index < self._modules.length() {
            let module: ValkyrieModule = self._modules⁅module_index⁆
            let mut unite_index: usize = 0
            while unite_index < module.unites.length() {
                let item: ValkyrieUnite = module.unites⁅unite_index⁆
                let mut variant_index: usize = 0
                while variant_index < item.variants.length() {
                    let variant: ValkyrieVariant = item.variants⁅variant_index⁆
                    if self.variant_has_constructor(variant) && valkan_string_list_index(names, variant.name) < 0 {
                        names = valkan_push(names, variant.name)
                    }
                    variant_index = variant_index + 1
                }
                unite_index = unite_index + 1
            }
            module_index = module_index + 1
        }
        self._constructor_variants = names
    }

    micro collect_alias_targets(mut self) -> unit {
        let mut names: [utf8] = []
        let mut targets: [utf8] = []
        let mut module_index: usize = 0
        while module_index < self._modules.length() {
            let module: ValkyrieModule = self._modules⁅module_index⁆
            let mut structure_index: usize = 0
            while structure_index < module.structures.length() {
                let item: ValkyrieStructure = module.structures⁅structure_index⁆
                if item.fields.length() == 1 && item.fields⁅0⁆.name == "target" {
                    let alias_name: utf8 = valkyrie_type_last_segment(valkyrie_type_base(item.name.name))
                    let target: utf8 = valkyrie_trim_type_text(item.fields⁅0⁆.ty)
                    if alias_name.length() > 0 && target.length() > 0 && target != alias_name {
                        let slot: i32 = valkan_string_list_index(names, alias_name)
                        if slot < 0 {
                            names = valkan_push(names, alias_name)
                            targets = valkan_push(targets, target)
                        }
                    }
                }
                structure_index = structure_index + 1
            }
            module_index = module_index + 1
        }
        self._alias_names = names
        self._alias_targets = targets
    }

    micro analyze(mut self) -> bool {
        self.collect_constructor_variant_names()
        self.collect_alias_targets()
        self.collect_symbols()
        if self._failed {
            return false
        }
        self.typecheck_all()
        if self._failed {
            return false
        }
        return true
    }

    # ── 绑定阶段 ──────────────────────────────────────────────

    micro module_namespace(self, module_index: usize) -> utf8 {
        let module: ValkyrieModule = self._modules⁅module_index⁆
        if module.namespace_path.length() > 0 {
            return module.namespace_path
        }
        return self._units⁅module_index⁆.package_name
    }

    micro function_namespace(self, module_index: usize, function_index: usize) -> utf8 {
        let function_decl: ValkyrieFunction = self._modules⁅module_index⁆.functions⁅function_index⁆
        if function_decl.namespace_path.length() > 0 {
            return function_decl.namespace_path
        }
        return self.module_namespace(module_index)
    }

    micro function_base_symbol(self, module_index: usize, function_index: usize) -> utf8 {
        let function_decl: ValkyrieFunction = self._modules⁅module_index⁆.functions⁅function_index⁆
        let ns: utf8 = self.function_namespace(module_index, function_index)
        if function_decl.owner_type.length() > 0 {
            let owner_base: utf8 = valkyrie_type_base(function_decl.owner_type)
            if ns.length() > 0 {
                return ns ++ "." ++ owner_base ++ "." ++ function_decl.name.name
            }
            return owner_base ++ "." ++ function_decl.name.name
        }
        if ns.length() > 0 {
            return ns ++ "." ++ function_decl.name.name
        }
        return function_decl.name.name
    }

    # 链接符号中的类型片段只保留稳定标识字符，避免标签集出现空白或分隔符。
    micro overload_symbol_sanitize(self, text: utf8) -> utf8 {
        let mut out: utf8 = ""
        let mut index: usize = 0
        while index < text.length() {
            let ch: utf8 = text.slice(index, 1)
            if ch == "&" || ch == "<" || ch == ">" || ch == "," || ch == "[" || ch == "]"
                || ch == " " || ch == "." || ch == ":" || ch == "/" || ch == "\\" || ch == "\{" || ch == "\}" || ch == "\t" || ch == "\n" || ch == "\r" {
                out = out ++ "_"
            }
            else {
                out = out ++ ch
            }
            index = index + 1
        }
        return out
    }

    micro overload_symbol(self, base_symbol: utf8, param_types: [utf8]) -> utf8 {
        let mut suffix: utf8 = ""
        let mut index: usize = 0
        while index < param_types.length() {
            suffix = suffix ++ "_" ++ self.overload_symbol_sanitize(param_types⁅index⁆)
            index = index + 1
        }
        return base_symbol ++ "$ov" ++ suffix
    }

    micro collect_symbols(mut self) -> unit {
        let mut base_names: [utf8] = []
        let mut base_counts: [i64] = []
        let mut pre_module: usize = 0
        while pre_module < self._modules.length() {
            let pre_functions: [ValkyrieFunction] = self._modules⁅pre_module⁆.functions
            let mut pre_function: usize = 0
            while pre_function < pre_functions.length() {
                let base: utf8 = self.function_base_symbol(pre_module, pre_function)
                let slot: i32 = valkan_string_list_index(base_names, base)
                if slot >= 0 {
                    base_counts⁅slot as usize⁆ = base_counts⁅slot as usize⁆ + 1
                }
                else {
                    base_names = valkan_push(base_names, base)
                    base_counts = valkan_push(base_counts, 1)
                }
                pre_function = pre_function + 1
            }
            pre_module = pre_module + 1
        }
        let mut module_index: usize = 0
        while module_index < self._modules.length() && !self._failed {
            let module: ValkyrieModule = self._modules⁅module_index⁆
            self.validate_imports(module_index)
            if self._failed {
                return
            }
            let mut function_index: usize = 0
            while function_index < module.functions.length() && !self._failed {
                let function_decl: ValkyrieFunction = module.functions⁅function_index⁆
                let ns: utf8 = self.function_namespace(module_index, function_index)
                let mut param_names: [utf8] = []
                let mut param_types: [utf8] = []
                let mut has_self: bool = false
                let mut param_index: usize = 0
                while param_index < function_decl.parameters.length() {
                    let param: ValkyrieParameter = function_decl.parameters⁅param_index⁆
                    param_names = valkan_push(param_names, param.name.name)
                    let mut p_ty: utf8 = valkyrie_trim_type_text(param.ty)
                    if param.is_self {
                        has_self = true
                        if p_ty.length() == 0 {
                            p_ty = function_decl.owner_type
                        }
                    }
                    param_types = valkan_push(param_types, p_ty)
                    param_index = param_index + 1
                }
                let base_symbol: utf8 = self.function_base_symbol(module_index, function_index)
                let mut symbol_name: utf8 = base_symbol
                let base_slot: i32 = valkan_string_list_index(base_names, base_symbol)
                if base_slot >= 0 && base_counts⁅base_slot as usize⁆ > 1 {
                    symbol_name = self.overload_symbol(base_symbol, param_types)
                }
                let is_exported: bool = hir_function_is_exported(function_decl.attributes)
                let existing: i32 = self.find_symbol_exact(symbol_name, param_types)
                if existing >= 0 {
                    self.fail_at_with_arguments(
                        Bind,
                        "VAL_BIND_DUPLICATE_FUNCTION",
                        "",
                        [DiagnosticArgument { name: "name", value: symbol_name }],
                        module_index,
                        function_decl.span
                    )
                    return
                }
                let mut type_params: [utf8] = []
                let mut tp_index: usize = 0
                while tp_index < function_decl.type_parameters.length() {
                    type_params = valkan_push(type_params, function_decl.type_parameters⁅tp_index⁆)
                    tp_index = tp_index + 1
                }
                let owner_params: [utf8] = valkyrie_owner_type_parameters(function_decl.owner_type)
                let mut owner_param_index: usize = 0
                while owner_param_index < owner_params.length() {
                    if valkan_string_list_index(type_params, owner_params⁅owner_param_index⁆) < 0 {
                        type_params = valkan_push(type_params, owner_params⁅owner_param_index⁆)
                    }
                    owner_param_index = owner_param_index + 1
                }
                self._symbols = valkan_push(self._symbols, ValkyrieFunctionSymbol {
                    symbol: symbol_name,
                    package_name: self._units⁅module_index⁆.package_name,
                    namespace_name: ns,
                    owner_type: function_decl.owner_type,
                    name: function_decl.name.name,
                    module_index: module_index,
                    function_index: function_index,
                    param_names: param_names,
                    param_types: param_types,
                    return_type: valkyrie_trim_type_text(function_decl.return_type),
                    type_parameters: type_params,
                    is_private: function_decl.is_private,
                    is_exported: is_exported,
                    has_self: has_self
                })
                function_index = function_index + 1
            }
            module_index = module_index + 1
        }
    }

    micro find_symbol_exact(self, symbol: utf8, param_types: [utf8]) -> i32 {
        let mut index: usize = 0
        while index < self._symbols.length() {
            let candidate: ValkyrieFunctionSymbol = self._symbols⁅index⁆
            if candidate.symbol == symbol && candidate.param_types.length() == param_types.length() {
                let mut same: bool = true
                let mut param_index: usize = 0
                while param_index < param_types.length() {
                    if candidate.param_types⁅param_index⁆ != param_types⁅param_index⁆ {
                        same = false
                    }
                    param_index = param_index + 1
                }
                if same {
                    return index as i32
                }
            }
            index = index + 1
        }
        return -1
    }

    micro import_target_exists(self, path: utf8) -> bool {
        let mut module_index: usize = 0
        while module_index < self._modules.length() {
            let module: ValkyrieModule = self._modules⁅module_index⁆
            let unit: ValkyrieSourceUnit = self._units⁅module_index⁆
            if unit.package_name == path || module.namespace_path == path {
                return true
            }
            if module.namespace_path.starts_with(path ++ ".") {
                return true
            }
            module_index = module_index + 1
        }
        return false
    }

    micro validate_imports(mut self, module_index: usize) -> unit {
        let module: ValkyrieModule = self._modules⁅module_index⁆
        let mut import_index: usize = 0
        while import_index < module.imports.length() {
            let item: ValkyrieImport = module.imports⁅import_index⁆
            let normalized: utf8 = item.path.replace("::", ".")
            if !self.import_target_exists(normalized) {
                self.fail_at_with_arguments(
                    Bind,
                    "VAL_BIND_MISSING_DEPENDENCY",
                    "",
                    [DiagnosticArgument { name: "path", value: item.path }],
                    module_index,
                    item.span
                )
                return
            }
            import_index = import_index + 1
        }
    }

    # ── 类型检查阶段 ──────────────────────────────────────────

    micro typecheck_all(mut self) -> unit {
        self._constant_names = []
        self._constant_types = []
        let mut module_index: usize = 0
        while module_index < self._modules.length() && !self._failed {
            let module: ValkyrieModule = self._modules⁅module_index⁆
            self._current_module = module_index
            self._expr_types = valkan_empty_strings(module.expressions.length())
            self._call_symbols = valkan_empty_strings(module.expressions.length())
            self._variant_types = valkan_empty_strings(module.expressions.length())
            self._variant_names = valkan_empty_strings(module.expressions.length())
            self._pattern_types = valkan_empty_strings(module.patterns.length())
            self._method_receivers = valkan_filled_i32(module.expressions.length(), -1)
            self.check_type_declarations(module_index)
            if self._failed {
                return
            }
            let mut constant_index: usize = 0
            while constant_index < module.constants.length() && !self._failed {
                let constant: ValkyrieConstant = module.constants⁅constant_index⁆
                self._current_locals = []
                self._current_type_parameters = []
                let mut declared: utf8 = valkyrie_trim_type_text(constant.ty)
                let mut init_type: utf8 = "unit"
                if constant.has_init && constant.init >= 0 {
                    init_type = self.check_expr(constant.init)
                    if self._failed {
                        return
                    }
                }
                if !constant.has_type {
                    declared = init_type
                }
                else if constant.has_init {
                    if !self.types_compatible(declared, init_type, constant.init) {
                        self.fail_at_with_arguments(
                            Typecheck,
                            "VAL_TYPECHECK_CONSTANT_INITIALIZATION_MISMATCH",
                            "",
                            [
                                DiagnosticArgument { name: "expected", value: declared },
                                DiagnosticArgument { name: "actual", value: init_type }
                            ],
                            module_index,
                            constant.span
                        )
                        return
                    }
                }
                let ns: utf8 = self.module_namespace(module_index)
                let full_name: utf8 = if ns.length() > 0 { ns ++ "." ++ constant.name.name } else { constant.name.name }
                self._constant_names = valkan_push(self._constant_names, full_name)
                self._constant_types = valkan_push(self._constant_types, declared)
                constant_index = constant_index + 1
            }
            let mut function_index: usize = 0
            while function_index < module.functions.length() && !self._failed {
                self.check_function(module_index, function_index)
                function_index = function_index + 1
            }
            self._annotations = valkan_push(self._annotations, ValkyrieModuleAnnotation {
                expr_types: self._expr_types,
                call_symbols: self._call_symbols,
                variant_types: self._variant_types,
                variant_names: self._variant_names,
                pattern_types: self._pattern_types,
                method_receivers: self._method_receivers
            })
            module_index = module_index + 1
        }
    }

    micro check_type_declarations(self, module_index: usize) -> unit {
        let module: ValkyrieModule = self._modules⁅module_index⁆
        let mut index: usize = 0
        while index < module.structures.length() {
            let item: ValkyrieStructure = module.structures⁅index⁆
            self._current_type_parameters = item.type_parameters
            let mut field_index: usize = 0
            while field_index < item.fields.length() {
                let field: ValkyrieField = item.fields⁅field_index⁆
                if field.ty.length() > 0 && !self.type_is_known(field.ty) {
                    self.fail_at_with_arguments(
                        Typecheck,
                        "VAL_TYPECHECK_UNKNOWN_FIELD_TYPE",
                        "",
                        [DiagnosticArgument { name: "type", value: field.ty }],
                        module_index,
                        field.span
                    )
                    return
                }
                field_index = field_index + 1
            }
            index = index + 1
        }
        let mut enum_index: usize = 0
        while enum_index < module.enum_declarations.length() {
            let item: ValkyrieEnum = module.enum_declarations⁅enum_index⁆
            let mut variant_index: usize = 0
            while variant_index < item.variants.length() {
                let mut previous: usize = 0
                while previous < variant_index {
                    if item.variants⁅previous⁆ == item.variants⁅variant_index⁆ {
                        self.fail_at_with_arguments(
                            Typecheck,
                            "VAL_TYPECHECK_ENUM_DUPLICATE",
                            "",
                            [
                                DiagnosticArgument { name: "enum", value: item.name.name },
                                DiagnosticArgument { name: "variant", value: item.variants⁅variant_index⁆ }
                            ],
                            module_index,
                            item.span
                        )
                        return
                    }
                    previous = previous + 1
                }
                variant_index = variant_index + 1
            }
            enum_index = enum_index + 1
        }
        let mut unite_index: usize = 0
        while unite_index < module.unites.length() {
            let item: ValkyrieUnite = module.unites⁅unite_index⁆
            let mut variant_index: usize = 0
            while variant_index < item.variants.length() {
                let variant: ValkyrieVariant = item.variants⁅variant_index⁆
                let mut constructor_attr: i32 = -1
                let mut attr_index: usize = 0
                while attr_index < variant.attributes.length() {
                    if variant.attributes⁅attr_index⁆.name == "constructor" {
                        constructor_attr = attr_index as i32
                    }
                    attr_index = attr_index + 1
                }
                if constructor_attr >= 0 && (!variant.has_payload || variant.fields.length() == 0) {
                    let attr_span: ValkyrieSpan = variant.attributes⁅constructor_attr as usize⁆.span
                    self.fail_at_with_arguments(
                        Typecheck,
                        "VAL_TYPECHECK_CONSTRUCTOR_ATTR",
                        "",
                        [DiagnosticArgument { name: "variant", value: item.name.name ++ "." ++ variant.name }],
                        module_index,
                        attr_span
                    )
                    return
                }
                variant_index = variant_index + 1
            }
            unite_index = unite_index + 1
        }
        let mut flag_index: usize = 0
        while flag_index < module.flag_declarations.length() {
            let item: ValkyrieFlags = module.flag_declarations⁅flag_index⁆
            let mut member_index: usize = 0
            while member_index < item.members.length() {
                let member: ValkyrieFlagMember = item.members⁅member_index⁆
                let mut previous: usize = 0
                while previous < member_index {
                    if item.members⁅previous⁆.name == member.name {
                        self.fail_at_with_arguments(
                            Typecheck,
                            "VAL_TYPECHECK_FLAGS_DUPLICATE",
                            "",
                            [
                                DiagnosticArgument { name: "flags", value: item.name.name },
                                DiagnosticArgument { name: "member", value: member.name }
                            ],
                            module_index,
                            item.span
                        )
                        return
                    }
                    previous = previous + 1
                }
                if member.value_expr < 0 {
                    self.fail_at_with_arguments(
                        Typecheck,
                        "VAL_TYPECHECK_FLAGS_VALUE_MISSING",
                        "",
                        [
                            DiagnosticArgument { name: "flags", value: item.name.name },
                            DiagnosticArgument { name: "member", value: member.name }
                        ],
                        module_index,
                        member.span
                    )
                    return
                }
                let value: i64 = valkyrie_flags_eval(module, item, member.value_expr, 0)
                if value < 0 {
                    self.fail_at_with_arguments(
                        Typecheck,
                        "VAL_TYPECHECK_FLAGS_VALUE_INVALID",
                        "",
                        [
                            DiagnosticArgument { name: "flags", value: item.name.name },
                            DiagnosticArgument { name: "member", value: member.name }
                        ],
                        module_index,
                        member.span
                    )
                    return
                }
                if value > 0 && (value & (value - (1 as i64))) == 0 {
                    let mut bit_previous: usize = 0
                    while bit_previous < member_index {
                        let previous_member: ValkyrieFlagMember = item.members⁅bit_previous⁆
                        if previous_member.value_expr >= 0 {
                            let previous_value: i64 = valkyrie_flags_eval(module, item, previous_member.value_expr, 0)
                            if previous_value == value {
                                self.fail_at_with_arguments(
                                    Typecheck,
                                    "VAL_TYPECHECK_FLAGS_DUPLICATE_BIT",
                                    "",
                                    [
                                        DiagnosticArgument { name: "flags", value: item.name.name },
                                        DiagnosticArgument { name: "member", value: member.name }
                                    ],
                                    module_index,
                                    member.span
                                )
                                return
                            }
                        }
                        bit_previous = bit_previous + 1
                    }
                }
                member_index = member_index + 1
            }
            flag_index = flag_index + 1
        }
    }

    micro flags_hir_members(self, module: ValkyrieModule, flags_decl: ValkyrieFlags) -> [HirFlagMember] {
        let mut members: [HirFlagMember] = []
        let mut index: usize = 0
        while index < flags_decl.members.length() {
            let member: ValkyrieFlagMember = flags_decl.members⁅index⁆
            let mut value: i64 = 0
            if member.value_expr >= 0 {
                let evaluated: i64 = valkyrie_flags_eval(module, flags_decl, member.value_expr, 0)
                if evaluated >= 0 {
                    value = evaluated
                }
            }
            members = valkan_push(members, HirFlagMember {
                name: member.name,
                value: "{value}"
            })
            index = index + 1
        }
        return members
    }

    micro enum_declaration_variants(self, type_name: utf8) -> [utf8] {
        let base: utf8 = valkyrie_type_last_segment(valkyrie_type_base(type_name))
        let mut module_index: usize = 0
        while module_index < self._modules.length() {
            let module: ValkyrieModule = self._modules⁅module_index⁆
            let mut index: usize = 0
            while index < module.enum_declarations.length() {
                let item: ValkyrieEnum = module.enum_declarations⁅index⁆
                if item.name.name == base || item.name.name == type_name {
                    return item.variants
                }
                index = index + 1
            }
            module_index = module_index + 1
        }
        return []
    }

    micro enum_type_exists(self, type_name: utf8) -> bool {
        let base: utf8 = valkyrie_type_last_segment(valkyrie_type_base(type_name))
        let mut module_index: usize = 0
        while module_index < self._modules.length() {
            let module: ValkyrieModule = self._modules⁅module_index⁆
            let mut index: usize = 0
            while index < module.enum_declarations.length() {
                let item: ValkyrieEnum = module.enum_declarations⁅index⁆
                if item.name.name == base || item.name.name == type_name {
                    return true
                }
                index = index + 1
            }
            module_index = module_index + 1
        }
        return false
    }

    micro enum_has_variant(self, type_name: utf8, variant: utf8) -> bool {
        return valkan_string_list_contains(self.enum_declaration_variants(type_name), variant)
    }

    micro flags_type_exists(self, type_name: utf8) -> bool {
        let base: utf8 = valkyrie_type_last_segment(valkyrie_type_base(type_name))
        let mut module_index: usize = 0
        while module_index < self._modules.length() {
            let module: ValkyrieModule = self._modules⁅module_index⁆
            let mut index: usize = 0
            while index < module.flag_declarations.length() {
                let item: ValkyrieFlags = module.flag_declarations⁅index⁆
                if item.name.name == base || item.name.name == type_name {
                    return true
                }
                index = index + 1
            }
            module_index = module_index + 1
        }
        return false
    }

    micro flags_valid_mask(self, type_name: utf8) -> i64 {
        let base: utf8 = valkyrie_type_last_segment(valkyrie_type_base(type_name))
        let mut module_index: usize = 0
        while module_index < self._modules.length() {
            let module: ValkyrieModule = self._modules⁅module_index⁆
            let mut index: usize = 0
            while index < module.flag_declarations.length() {
                let item: ValkyrieFlags = module.flag_declarations⁅index⁆
                if item.name.name == base || item.name.name == type_name {
                    let mut mask: i64 = 0
                    let mut member_index: usize = 0
                    while member_index < item.members.length() {
                        let member: ValkyrieFlagMember = item.members⁅member_index⁆
                        if member.value_expr >= 0 {
                            let value: i64 = valkyrie_flags_eval(module, item, member.value_expr, 0)
                            if value > 0 {
                                mask = mask | value
                            }
                        }
                        member_index = member_index + 1
                    }
                    return mask
                }
                index = index + 1
            }
            module_index = module_index + 1
        }
        return 0
    }

    micro flags_has_member(self, type_name: utf8, member: utf8) -> bool {
        let base: utf8 = valkyrie_type_last_segment(valkyrie_type_base(type_name))
        let mut module_index: usize = 0
        while module_index < self._modules.length() {
            let module: ValkyrieModule = self._modules⁅module_index⁆
            let mut index: usize = 0
            while index < module.flag_declarations.length() {
                let item: ValkyrieFlags = module.flag_declarations⁅index⁆
                if item.name.name == base || item.name.name == type_name {
                    let mut member_index: usize = 0
                    while member_index < item.members.length() {
                        if item.members⁅member_index⁆.name == member {
                            return true
                        }
                        member_index = member_index + 1
                    }
                }
                index = index + 1
            }
            module_index = module_index + 1
        }
        return false
    }

    micro unite_declaration_variants(self, type_name: utf8) -> [ValkyrieVariant] {
        let base: utf8 = valkyrie_type_last_segment(valkyrie_type_base(type_name))
        let mut module_index: usize = 0
        while module_index < self._modules.length() {
            let module: ValkyrieModule = self._modules⁅module_index⁆
            let mut index: usize = 0
            while index < module.unites.length() {
                let item: ValkyrieUnite = module.unites⁅index⁆
                if item.name.name == base || item.name.name == type_name {
                    return item.variants
                }
                index = index + 1
            }
            module_index = module_index + 1
        }
        return []
    }

    micro unite_has_variant(self, type_name: utf8, variant_name: utf8) -> bool {
        let variants: [ValkyrieVariant] = self.unite_declaration_variants(type_name)
        let mut index: usize = 0
        while index < variants.length() {
            if variants⁅index⁆.name == variant_name {
                return true
            }
            index = index + 1
        }
        return false
    }

    micro unite_variant_fields(self, type_name: utf8, variant_name: utf8) -> [ValkyrieField] {
        let variants: [ValkyrieVariant] = self.unite_declaration_variants(type_name)
        let mut index: usize = 0
        while index < variants.length() {
            if variants⁅index⁆.name == variant_name {
                return variants⁅index⁆.fields
            }
            index = index + 1
        }
        return []
    }

    micro unite_type_parameters(self, type_name: utf8) -> [utf8] {
        let base: utf8 = valkyrie_type_last_segment(valkyrie_type_base(type_name))
        let mut module_index: usize = 0
        while module_index < self._modules.length() {
            let module: ValkyrieModule = self._modules⁅module_index⁆
            let mut index: usize = 0
            while index < module.unites.length() {
                let item: ValkyrieUnite = module.unites⁅index⁆
                if item.name.name == base || item.name.name == type_name {
                    return item.type_parameters
                }
                index = index + 1
            }
            module_index = module_index + 1
        }
        return []
    }

    micro pattern_binding_layout(self, pattern: ValkyriePattern, type_name: utf8) -> ValkyriePatternLayout {
        let fields: [ValkyrieField] = self.unite_variant_fields(type_name, pattern.text)
        let params: [utf8] = self.unite_type_parameters(type_name)
        let args: [utf8] = valkyrie_type_arguments(type_name)
        match pattern.kind {
            case VariantName:
                if fields.length() > 0 {
                    return ValkyriePatternLayout {
                        ok: false,
                        message: "变体 " ++ pattern.text ++ " 需要绑定字段",
                        field_names: [],
                        binding_types: []
                    }
                }
                return ValkyriePatternLayout { ok: true, message: "", field_names: [], binding_types: [] }
            case VariantPositional:
                if pattern.bindings.length() != fields.length() {
                    return ValkyriePatternLayout {
                        ok: false,
                        message: "变体 " ++ pattern.text ++ " 需要 " ++ "{fields.length()}" ++ " 个绑定，实际 " ++ "{pattern.bindings.length()}",
                        field_names: [],
                        binding_types: []
                    }
                }
                let mut names: [utf8] = []
                let mut types: [utf8] = []
                let mut index: usize = 0
                while index < fields.length() {
                    names = valkan_push(names, fields⁅index⁆.name)
                    types = valkan_push(types, valkyrie_substitute_type(fields⁅index⁆.ty, params, args))
                    index = index + 1
                }
                return ValkyriePatternLayout { ok: true, message: "", field_names: names, binding_types: types }
            case VariantRecord:
                let mut names: [utf8] = []
                let mut types: [utf8] = []
                let mut index: usize = 0
                while index < pattern.bindings.length() {
                    let binding_name: utf8 = pattern.bindings⁅index⁆
                    let field_name: utf8 = if index < pattern.binding_fields.length() && pattern.binding_fields⁅index⁆.length() > 0 {
                        pattern.binding_fields⁅index⁆
                    }
                    else {
                        binding_name
                    }
                    let mut found: i32 = -1
                    let mut field_index: usize = 0
                    while field_index < fields.length() {
                        if fields⁅field_index⁆.name == field_name {
                            found = field_index as i32
                        }
                        field_index = field_index + 1
                    }
                    if found < 0 {
                        return ValkyriePatternLayout {
                            ok: false,
                            message: "变体 " ++ pattern.text ++ " 不存在字段 " ++ field_name,
                            field_names: [],
                            binding_types: []
                        }
                    }
                    names = valkan_push(names, field_name)
                    types = valkan_push(types, valkyrie_substitute_type(fields⁅found as usize⁆.ty, params, args))
                    index = index + 1
                }
                return ValkyriePatternLayout { ok: true, message: "", field_names: names, binding_types: types }
            case Literal:
                return ValkyriePatternLayout { ok: true, message: "", field_names: [], binding_types: [] }
        }
    }

    micro type_is_known(self, raw_type: utf8) -> bool {
        let ty: utf8 = valkyrie_trim_type_text(raw_type)
        if ty.length() == 0 {
            return true
        }
        if valkyrie_type_is_self(ty) {
            return self._current_owner_type.length() > 0
        }
        if ty.ends_with("?") && ty.length() >= 2 {
            return self.type_is_known(valkyrie_normalize_optional(ty))
        }
        if valkyrie_is_builtin_type(ty) {
            return true
        }
        if ty.starts_with("micro(") || ty.starts_with("fn(") {
            let mut arrow: i32 = -1
            let mut arrow_scan: usize = 0
            while arrow_scan + 1 < ty.length() {
                if ty.slice(arrow_scan, 2) == "->" {
                    arrow = arrow_scan as i32
                    break
                }
                arrow_scan = arrow_scan + 1
            }
            if arrow < 0 {
                return false
            }
            let prefix_len: usize = if ty.starts_with("micro(") { 6 as usize } else { 3 as usize }
            let left_text: utf8 = ty.slice(0, arrow as usize).trim()
            if left_text.length() < prefix_len + 1 {
                return false
            }
            let params_inner: utf8 = left_text.slice(prefix_len, left_text.length() - prefix_len - 1)
            let params_list: [utf8] = valkyrie_split_type_list(params_inner)
            let mut param_index: usize = 0
            while param_index < params_list.length() {
                if !self.type_is_known(valkyrie_strip_mut_prefix(params_list⁅param_index⁆)) {
                    return false
                }
                param_index = param_index + 1
            }
            let return_text: utf8 = ty.slice(arrow as usize + 2, ty.length() - arrow as usize - 2).trim()
            return self.type_is_known(return_text)
        }
        let first_char: utf8 = ty.slice(0, 1)
        if first_char == "[" && ty.ends_with("]") && ty.length() >= 3 {
            return self.type_is_known(ty.slice(1, ty.length() - 2))
        }
        if first_char == "(" && ty.ends_with(")") && ty.length() >= 2 {
            let inner: utf8 = ty.slice(1, ty.length() - 2)
            if inner.trim().length() == 0 {
                return true
            }
            let parts: [utf8] = valkyrie_split_type_list(inner)
            let mut part_index: usize = 0
            while part_index < parts.length() {
                if !self.type_is_known(parts⁅part_index⁆.trim()) {
                    return false
                }
                part_index = part_index + 1
            }
            return true
        }
        if (first_char == "◇" || first_char == "◆") && ty.length() >= 2 {
            return self.type_is_known(ty.slice(1, ty.length() - 1))
        }
        if ty.starts_with("&") {
            let rest: utf8 = ty.slice(1, ty.length() - 1)
            if rest.starts_with("mut") && rest.length() > 3 {
                return self.type_is_known(rest.slice(3, rest.length() - 3).trim())
            }
            return self.type_is_known(rest.trim())
        }
        if valkan_string_list_contains(self._current_type_parameters, ty) {
            return true
        }
        let base: utf8 = valkyrie_type_base(ty)
        let generic_args: [utf8] = valkyrie_type_arguments(ty)
        let mut generic_index: usize = 0
        while generic_index < generic_args.length() {
            if !self.type_is_known(generic_args⁅generic_index⁆) {
                return false
            }
            generic_index = generic_index + 1
        }
        if valkyrie_is_builtin_type(base) {
            return true
        }
        return self.user_type_exists(base)
    }

    micro structure_like_type_exists(self, name: utf8) -> bool {
        let base: utf8 = valkyrie_type_last_segment(valkyrie_type_base(name))
        let mut module_index: usize = 0
        while module_index < self._modules.length() {
            let module: ValkyrieModule = self._modules⁅module_index⁆
            let mut index: usize = 0
            while index < module.structures.length() {
                if module.structures⁅index⁆.name.name == base || module.structures⁅index⁆.name.name == name {
                    return true
                }
                index = index + 1
            }
            index = 0
            while index < module.unites.length() {
                if module.unites⁅index⁆.name.name == base || module.unites⁅index⁆.name.name == name {
                    return true
                }
                index = index + 1
            }
            index = 0
            while index < module.flag_declarations.length() {
                if module.flag_declarations⁅index⁆.name.name == base || module.flag_declarations⁅index⁆.name.name == name {
                    return true
                }
                index = index + 1
            }
            module_index = module_index + 1
        }
        return false
    }

    micro trait_type_exists(self, name: utf8) -> bool {
        let base: utf8 = valkyrie_type_last_segment(valkyrie_type_base(name))
        let mut module_index: usize = 0
        while module_index < self._modules.length() {
            let module: ValkyrieModule = self._modules⁅module_index⁆
            let mut index: usize = 0
            while index < module.traits.length() {
                if module.traits⁅index⁆.name.name == base || module.traits⁅index⁆.name.name == name {
                    return true
                }
                index = index + 1
            }
            module_index = module_index + 1
        }
        return false
    }

    micro user_type_exists(self, name: utf8) -> bool {
        let base: utf8 = valkyrie_type_last_segment(valkyrie_type_base(name))
        let mut module_index: usize = 0
        while module_index < self._modules.length() {
            let module: ValkyrieModule = self._modules⁅module_index⁆
            let mut index: usize = 0
            while index < module.structures.length() {
                if module.structures⁅index⁆.name.name == base || module.structures⁅index⁆.name.name == name {
                    return true
                }
                index = index + 1
            }
            index = 0
            while index < module.unites.length() {
                if module.unites⁅index⁆.name.name == base || module.unites⁅index⁆.name.name == name {
                    return true
                }
                index = index + 1
            }
            index = 0
            while index < module.enum_declarations.length() {
                if module.enum_declarations⁅index⁆.name.name == base || module.enum_declarations⁅index⁆.name.name == name {
                    return true
                }
                index = index + 1
            }
            index = 0
            while index < module.flag_declarations.length() {
                if module.flag_declarations⁅index⁆.name.name == base || module.flag_declarations⁅index⁆.name.name == name {
                    return true
                }
                index = index + 1
            }
            index = 0
            while index < module.traits.length() {
                if module.traits⁅index⁆.name.name == base || module.traits⁅index⁆.name.name == name {
                    return true
                }
                index = index + 1
            }
            module_index = module_index + 1
        }
        return false
    }

    # 目标适配器声明的主机合同提供者：按 `host_provider(<合同符号>)` 属性匹配。
    micro find_host_provider_symbol(self, contract_symbol: utf8) -> utf8 {
        let mut module_index: usize = 0
        while module_index < self._modules.length() {
            let module: ValkyrieModule = self._modules⁅module_index⁆
            let mut function_index: usize = 0
            while function_index < module.functions.length() {
                let candidate: ValkyrieFunction = module.functions⁅function_index⁆
                let mut attr_index: usize = 0
                while attr_index < candidate.attributes.length() {
                    let attr: ValkyrieAttribute = candidate.attributes⁅attr_index⁆
                    if attr.name == "host_provider" && attr.arguments.length() > 0 && attr.arguments⁅0⁆ == contract_symbol {
                        let mut symbol_index: usize = 0
                        while symbol_index < self._symbols.length() {
                            let symbol: ValkyrieFunctionSymbol = self._symbols⁅symbol_index⁆
                            if symbol.module_index == module_index && symbol.function_index == function_index {
                                return symbol.symbol
                            }
                            symbol_index = symbol_index + 1
                        }
                    }
                    attr_index = attr_index + 1
                }
                function_index = function_index + 1
            }
            module_index = module_index + 1
        }
        return ""
    }

    # 种子语义：host_contract 注解加空函数体等同无体外部声明。
    micro host_declaration_empty_body(self, module_index: usize, decl: ValkyrieFunction) -> bool {
        if !decl.has_body || decl.body_block < 0 {
            return false
        }
        let host_module: ValkyrieModule = self._modules⁅module_index⁆
        if (decl.body_block as usize) >= host_module.blocks.length() {
            return false
        }
        let block: ValkyrieBlock = host_module.blocks⁅decl.body_block as usize⁆
        return block.statements.length() == 0 && !block.has_tail
    }

    # 调用目标解析：x86_64 算子声明映射到后端内建符号，无函数体主机合同映射到提供者。
    micro resolve_target_symbol(self, chosen: ValkyrieFunctionSymbol) -> utf8 {
        if chosen.module_index >= self._modules.length() {
            return chosen.symbol
        }
        let module: ValkyrieModule = self._modules⁅chosen.module_index⁆
        if chosen.function_index >= module.functions.length() {
            return chosen.symbol
        }
        let decl: ValkyrieFunction = module.functions⁅chosen.function_index⁆
        let mut attr_index: usize = 0
        while attr_index < decl.attributes.length() {
            let attr: ValkyrieAttribute = decl.attributes⁅attr_index⁆
            if attr.name == "x86_64_operator" && attr.arguments.length() > 0 {
                return "__x64_op." ++ attr.arguments⁅0⁆
            }
            if attr.name == "host_contract"
                && (!decl.has_body || self.host_declaration_empty_body(chosen.module_index, decl)) {
                let provider: utf8 = self.find_host_provider_symbol(chosen.symbol)
                if provider.length() > 0 {
                    return provider
                }
            }
            attr_index = attr_index + 1
        }
        return chosen.symbol
    }

    micro check_function(mut self, module_index: usize, function_index: usize) -> unit {
        let function_decl: ValkyrieFunction = self._modules⁅module_index⁆.functions⁅function_index⁆
        if !function_decl.has_body {
            return
        }
        if function_decl.name.name.starts_with("$lambda_") {
            return
        }
        if val_has_attribute(function_decl.attributes, "x86_64_operator") {
            return
        }
        self._current_module = module_index
        self._current_function = function_index
        self._current_owner_type = function_decl.owner_type
        self._current_return_type = valkyrie_trim_type_text(function_decl.return_type)
        if self._current_return_type.length() == 0 {
            let unit_type: utf8 = "unit"
            self._current_return_type = unit_type
        }
        if function_decl.owner_type.length() > 0 && valkyrie_type_is_self(self._current_return_type) {
            self._current_return_type = function_decl.owner_type
        }
        let mut type_params: [utf8] = []
        let mut tp_index: usize = 0
        while tp_index < function_decl.type_parameters.length() {
            type_params = valkan_push(type_params, function_decl.type_parameters⁅tp_index⁆)
            tp_index = tp_index + 1
        }
        let owner_params: [utf8] = valkyrie_owner_type_parameters(function_decl.owner_type)
        let mut owner_param_index: usize = 0
        while owner_param_index < owner_params.length() {
            if valkan_string_list_index(type_params, owner_params⁅owner_param_index⁆) < 0 {
                type_params = valkan_push(type_params, owner_params⁅owner_param_index⁆)
            }
            owner_param_index = owner_param_index + 1
        }
        let owner_base_name: utf8 = valkyrie_type_last_segment(valkyrie_type_base(function_decl.owner_type))
        if owner_base_name.length() > 0 {
            let mut scan_module: usize = 0
            while scan_module < self._modules.length() {
                let scan: ValkyrieModule = self._modules⁅scan_module⁆
                let mut trait_index: usize = 0
                while trait_index < scan.traits.length() {
                    let trait_decl: ValkyrieTrait = scan.traits⁅trait_index⁆
                    if trait_decl.name.name == owner_base_name {
                        let mut ai: usize = 0
                        while ai < trait_decl.assoc_names.length() {
                            if valkan_string_list_index(type_params, trait_decl.assoc_names⁅ai⁆) < 0 {
                                type_params = valkan_push(type_params, trait_decl.assoc_names⁅ai⁆)
                            }
                            ai = ai + 1
                        }
                    }
                    trait_index = trait_index + 1
                }
                let mut impl_index: usize = 0
                while impl_index < scan.trait_impls.length() {
                    let impl_item: ValkyrieTraitImpl = scan.trait_impls⁅impl_index⁆
                    if valkyrie_type_last_segment(valkyrie_type_base(impl_item.owner_type)) == owner_base_name {
                        let mut ai: usize = 0
                        while ai < impl_item.assoc_names.length() {
                            if valkan_string_list_index(type_params, impl_item.assoc_names⁅ai⁆) < 0 {
                                type_params = valkan_push(type_params, impl_item.assoc_names⁅ai⁆)
                            }
                            ai = ai + 1
                        }
                    }
                    impl_index = impl_index + 1
                }
                scan_module = scan_module + 1
            }
        }
        self._current_type_parameters = type_params
        let empty_locals: [ValkyrieLocal] = []
        self._current_locals = empty_locals
        self._current_loop_depth = 0
        self._current_has_return = false

        let mut param_index: usize = 0
        while param_index < function_decl.parameters.length() {
            let param: ValkyrieParameter = function_decl.parameters⁅param_index⁆
            let mut p_ty: utf8 = valkyrie_trim_type_text(param.ty)
            if param.is_self && p_ty.length() == 0 {
                p_ty = function_decl.owner_type
            }
            if valkyrie_type_is_self(p_ty) && function_decl.owner_type.length() > 0 {
                p_ty = function_decl.owner_type
            }
            if p_ty.length() == 0 {
                self.fail_at_with_arguments(
                    Typecheck,
                    "VAL_TYPECHECK_MISSING_PARAM_TYPE",
                    "",
                    [DiagnosticArgument { name: "param", value: param.name.name }],
                    module_index,
                    param.span
                )
                return
            }
            if !self.type_is_known(p_ty) {
                self.fail_at_with_arguments(
                    Typecheck,
                    "VAL_TYPECHECK_UNKNOWN_PARAM_TYPE",
                    "",
                    [DiagnosticArgument { name: "type", value: p_ty }],
                    module_index,
                    param.span
                )
                return
            }
            self._current_locals = valkan_push(self._current_locals, ValkyrieLocal {
                name: param.name.name,
                ty: p_ty,
                is_mutable: param.is_mutable
            })
            param_index = param_index + 1
        }
        if !self.type_is_known(self._current_return_type) {
            self.fail_at_with_arguments(
                Typecheck,
                "VAL_TYPECHECK_UNKNOWN_RETURN_TYPE",
                "",
                [DiagnosticArgument { name: "type", value: self._current_return_type }],
                module_index,
                function_decl.span
            )
            return
        }

        let body_type: utf8 = self.check_block(function_decl.body_block, self._current_return_type)
        if self._failed {
            return
        }
        let returns_unit: bool = valkyrie_type_is_unit(self._current_return_type)
        if !returns_unit && !valkyrie_type_is_unit(body_type) && body_type.length() > 0 {
            if !self.types_compatible(self._current_return_type, body_type, -1) {
                self.fail_at_with_arguments(
                    Typecheck,
                    "VAL_TYPECHECK_RETURN_MISMATCH",
                    "",
                    [
                        DiagnosticArgument { name: "expected", value: self._current_return_type },
                        DiagnosticArgument { name: "actual", value: body_type }
                    ],
                    module_index,
                    function_decl.span
                )
                return
            }
            self._current_has_return = true
        }
        if !valkyrie_type_is_unit(self._current_return_type) && !self._current_has_return {
            # 种子语义：host_contract 注解加空体等同外部声明，由 provider 在链接期绑定，豁免 return 检查。
            let is_host_declaration: bool = val_has_attribute(function_decl.attributes, "host_contract")
                && self.host_declaration_empty_body(module_index, function_decl)
            if !is_host_declaration {
                self.fail_at_with_arguments(
                    Typecheck,
                    "VAL_TYPECHECK_MISSING_RETURN",
                    "",
                    [DiagnosticArgument { name: "function", value: function_decl.name.name }],
                    module_index,
                    function_decl.span
                )
            }
        }
    }

    micro check_lambda_body(mut self, function_index: i32) -> unit {
        let module: ValkyrieModule = self._modules⁅self._current_module⁆
        if function_index < 0 || function_index as usize >= module.functions.length() {
            return
        }
        let fn_decl: ValkyrieFunction = module.functions⁅function_index as usize⁆
        let saved_locals: [ValkyrieLocal] = self._current_locals
        let saved_return_type: utf8 = self._current_return_type
        let saved_loop_depth: i32 = self._current_loop_depth
        let saved_has_return: bool = self._current_has_return
        let lambda_return: utf8 = valkyrie_trim_type_text(fn_decl.return_type)
        let unit_text: utf8 = "unit"
        let mut resolved_return: utf8 = lambda_return
        if resolved_return.length() == 0 {
            resolved_return = unit_text
        }
        self._current_return_type = resolved_return
        self._current_loop_depth = 0
        self._current_has_return = false
        let mut param_index: usize = 0
        while param_index < fn_decl.parameters.length() {
            let param: ValkyrieParameter = fn_decl.parameters⁅param_index⁆
            let p_ty: utf8 = valkyrie_trim_type_text(param.ty)
            if p_ty.length() > 0 {
                self._current_locals = valkan_push(self._current_locals, ValkyrieLocal {
                    name: param.name.name,
                    ty: p_ty,
                    is_mutable: param.is_mutable
                })
            }
            param_index = param_index + 1
        }
        let body_type: utf8 = self.check_block(fn_decl.body_block, self._current_return_type)
        let returns_unit: bool = valkyrie_type_is_unit(self._current_return_type)
        if !self._failed && !returns_unit && !valkyrie_type_is_unit(body_type) && body_type.length() > 0 {
            if !self.types_compatible(self._current_return_type, body_type, -1) {
                self.fail_at_with_arguments(
                    Typecheck,
                    "VAL_TYPECHECK_RETURN_MISMATCH",
                    "",
                    [
                        DiagnosticArgument { name: "expected", value: self._current_return_type },
                        DiagnosticArgument { name: "actual", value: body_type }
                    ],
                    self._current_module,
                    fn_decl.span
                )
            }
        }
        self._current_locals = saved_locals
        self._current_return_type = saved_return_type
        self._current_loop_depth = saved_loop_depth
        self._current_has_return = saved_has_return
    }

    micro find_local(self, name: utf8) -> i32 {
        let mut index: i32 = self._current_locals.length() as i32 - 1
        while index >= 0 {
            if self._current_locals⁅index as usize⁆.name == name {
                return index
            }
            index = index - 1
        }
        return -1
    }

    micro set_expr_type(mut self, expr_id: i32, ty: utf8) -> unit {
        if expr_id < 0 || expr_id as usize >= self._expr_types.length() {
            return
        }
        self._expr_types⁅expr_id as usize⁆ = ty
    }

    micro expr_type(self, expr_id: i32) -> utf8 {
        if expr_id < 0 || expr_id as usize >= self._expr_types.length() {
            return ""
        }
        return self._expr_types⁅expr_id as usize⁆
    }

    micro ast_expr_is_unsuffixed_integer(self, expr_id: i32) -> bool {
        if expr_id < 0 || expr_id as usize >= self._modules⁅self._current_module⁆.expressions.length() {
            return false
        }
        let expr: ValkyrieExpression = self._modules⁅self._current_module⁆.expressions⁅expr_id as usize⁆
        match expr.kind {
            case IntegerLiteral { value }:
                return !valkyrie_has_integer_suffix(value)
            case Unary { op, operand }:
                match op {
                    case Negate:
                        ()
                    else:
                        return false
                }
                if operand < 0 || operand as usize >= self._modules⁅self._current_module⁆.expressions.length() {
                    return false
                }
                let inner: ValkyrieExpression = self._modules⁅self._current_module⁆.expressions⁅operand as usize⁆
                match inner.kind {
                    case IntegerLiteral { value }:
                        return !valkyrie_has_integer_suffix(value)
                    else:
                        return false
                }
            else:
                return false
        }
    }

    micro ast_expr_is_unsuffixed_float(self, expr_id: i32) -> bool {
        if expr_id < 0 || expr_id as usize >= self._modules⁅self._current_module⁆.expressions.length() {
            return false
        }
        let expr: ValkyrieExpression = self._modules⁅self._current_module⁆.expressions⁅expr_id as usize⁆
        match expr.kind {
            case FloatLiteral { value }:
                return !value.ends_with("f32") && !value.ends_with("f64")
            else:
                return false
        }
    }

    micro normalize_common_type(self, left_id: i32, left_ty: utf8, right_id: i32, right_ty: utf8) -> utf8 {
        if left_ty == right_ty {
            return left_ty
        }
        if valkyrie_type_is_empty_array(left_ty) && right_ty.length() > 0 {
            return right_ty
        }
        if valkyrie_type_is_empty_array(right_ty) && left_ty.length() > 0 {
            return left_ty
        }
        let optional_left: utf8 = valkyrie_normalize_optional(left_ty)
        let optional_right: utf8 = valkyrie_normalize_optional(right_ty)
        if optional_left == optional_right {
            return optional_left
        }
        let mut resolved_left: utf8 = left_ty
        let mut resolved_right: utf8 = right_ty
        let mut alias_guard: i32 = 0
        while alias_guard < 8 {
            let left_alias: utf8 = self.valkyrie_alias_target(resolved_left)
            if left_alias.length() > 0 {
                resolved_left = left_alias
            }
            let right_alias: utf8 = self.valkyrie_alias_target(resolved_right)
            if right_alias.length() > 0 {
                resolved_right = right_alias
            }
            if left_alias.length() == 0 && right_alias.length() == 0 {
                break
            }
            alias_guard = alias_guard + 1
        }
        if resolved_left == resolved_right {
            return resolved_left
        }
        let left_base_norm: utf8 = valkyrie_type_last_segment(valkyrie_type_base(resolved_left))
        let right_base_norm: utf8 = valkyrie_type_last_segment(valkyrie_type_base(resolved_right))
        if left_base_norm.length() > 0 && left_base_norm == right_base_norm {
            let left_generic_args: [utf8] = valkyrie_type_arguments(resolved_left)
            let right_generic_args: [utf8] = valkyrie_type_arguments(resolved_right)
            if left_generic_args.length() == 0 || right_generic_args.length() == 0
                || left_generic_args.length() == right_generic_args.length() {
                return resolved_left
            }
        }
        if valkyrie_is_numeric_type(left_ty) && valkyrie_is_numeric_type(right_ty) {
            if valkyrie_type_is_default_integer(left_ty) && self.ast_expr_is_unsuffixed_integer(left_id) {
                self.set_expr_type(left_id, right_ty)
                return right_ty
            }
            if valkyrie_type_is_default_integer(right_ty) && self.ast_expr_is_unsuffixed_integer(right_id) {
                self.set_expr_type(right_id, left_ty)
                return left_ty
            }
            if left_ty == "f32" && right_ty == "f64" && self.ast_expr_is_unsuffixed_float(right_id) {
                self.set_expr_type(right_id, left_ty)
                return left_ty
            }
            if right_ty == "f32" && left_ty == "f64" && self.ast_expr_is_unsuffixed_float(left_id) {
                self.set_expr_type(left_id, right_ty)
                return right_ty
            }
        }
        if valkyrie_type_is_text(left_ty) && valkyrie_type_is_text(right_ty) {
            return "utf8"
        }
        return ""
    }

    micro try_constant_type(self, path: utf8) -> utf8 {
        let normalized: utf8 = path.replace("::", ".")
        let last: utf8 = valkyrie_last_segment_after_dot(normalized)
        let mut matches: i32 = 0
        let mut found_type: utf8 = ""
        let mut index: usize = 0
        while index < self._constant_names.length() {
            let name: utf8 = self._constant_names⁅index⁆
            let name_matches: bool = name == normalized
                || (valkyrie_last_separator_index(normalized) < 0 && valkyrie_last_segment_after_dot(name) == last)
            if name_matches {
                matches = matches + 1
                found_type = self._constant_types⁅index⁆
            }
            index = index + 1
        }
        if matches == 1 {
            return found_type
        }
        return ""
    }

    micro check_block(mut self, block_id: i32, tail_hint: utf8) -> utf8 {
        if block_id < 0 || block_id as usize >= self._modules⁅self._current_module⁆.blocks.length() {
            self.fail_at_with_arguments(
                Typecheck,
                "VAL_TYPECHECK_BLOCK",
                "",
                [],
                self._current_module,
                ValkyrieSpan { start: 0, stop: 0 }
            )
            return ""
        }
        let block: ValkyrieBlock = self._modules⁅self._current_module⁆.blocks⁅block_id as usize⁆
        let saved_locals: [ValkyrieLocal] = self._current_locals
        let mut index: usize = 0
        while index < block.statements.length() && !self._failed {
            self.check_statement(block.statements⁅index⁆)
            index = index + 1
        }
        if self._failed {
            self._current_locals = saved_locals
            return ""
        }
        if block.has_tail && block.tail >= 0 {
            let saved_hint: utf8 = self._expected_type_hint
            self._expected_type_hint = tail_hint
            let tail_type: utf8 = self.check_expr(block.tail)
            self._expected_type_hint = saved_hint
            self._current_locals = saved_locals
            return tail_type
        }
        self._current_locals = saved_locals
        return "unit"
    }
}
