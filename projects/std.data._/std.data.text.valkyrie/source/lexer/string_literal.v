namespace std.data.text.valkyrie;

using std.data.text.valkyrie;

using std.text.{Utf8Builder, Utf8ByteIndicator, byte_indicates};

# 引号捕获与转义解码的唯一实现（§4.10）：
# - 词法只按等长引号串记录原始捕获，不解码、不决定 char/文本类型。
# - 前缀（`r`、`b` 或未知）与引号种类都是语法元数据，由这里统一解释。
# - 普通文本的转义集为 JSON 风格并增补 `\'`、`\{`、`\}`；相邻合法 UTF-16
#   代理对合成一个码位；未知、残缺、孤立/逆序/隔开代理项一律结构化失败。
# - 解码只进行一次：`\u007B\u007D` 得到的括号是文本值，不再触发模板解析。

structure ValkyrieQuoteCapture {
    quote_prefix: utf8
    quote: char
    quote_count: usize
    content_start: usize
    content_stop: usize
    span: ValkyrieSpan
}

micro valkyrie_source_chars(source: utf8) -> [char] {
    let mut iter: Utf8ByteIndicator = byte_indicates(source)
    let mut chars: [char] = []
    let mut running: bool = true
    while running {
        match iter.next() {
            case Some(item):
                chars = chars ++ [item.1]
            case None:
                running = false
        }
    }
    return chars
}

micro valkyrie_is_quote_char(ch: char) -> bool {
    return ch == '"' || ch == '\u0027'
}

# 开头连续同种引号的数量；两连引号是空字面量（与捕获规则一致）。
micro valkyrie_quote_run_length(chars: [char], index: usize, stop: usize, quote: char) -> usize {
    let mut count: usize = 0
    let mut cursor: usize = index
    while cursor < stop && chars⁅cursor⁆ == quote {
        count = count + 1
        cursor = cursor + 1
    }
    return count
}

# 跳过一段完整引号捕获，返回结束引号串之后的位置；未闭合返回 stop。
micro valkyrie_skip_quote_capture(chars: [char], index: usize, stop: usize) -> usize {
    let quote: char = chars⁅index⁆
    let run: usize = valkyrie_quote_run_length(chars, index, stop, quote)
    if run == 2 as usize {
        return index + 2 as usize
    }
    let mut cursor: usize = index + run
    let mut consecutive: usize = 0
    while cursor < stop {
        if chars⁅cursor⁆ == quote {
            consecutive = consecutive + 1
            cursor = cursor + 1
            if consecutive == run {
                return cursor
            }
        }
        else {
            consecutive = 0
            cursor = cursor + 1
        }
    }
    return stop
}

# 行注释：`#` 或 `⍝` 到换行符之前。
micro valkyrie_skip_line_comment(chars: [char], index: usize, stop: usize) -> usize {
    let mut cursor: usize = index
    while cursor < stop && chars⁅cursor⁆ != '\n' {
        cursor = cursor + 1
    }
    return cursor
}

# 块注释 `<# ... #>`，支持嵌套；返回 `#>` 之后的位置，未闭合返回 stop。
micro valkyrie_skip_block_comment(chars: [char], index: usize, stop: usize) -> usize {
    let mut cursor: usize = index + 2 as usize
    let mut depth: i32 = 1
    while cursor < stop && depth > 0 {
        if chars⁅cursor⁆ == '<' && cursor + 1 < stop && chars⁅cursor + 1⁆ == '#' {
            cursor = cursor + 2
            depth = depth + 1
        }
        else if chars⁅cursor⁆ == '#' && cursor + 1 < stop && chars⁅cursor + 1⁆ == '>' {
            cursor = cursor + 2
            depth = depth - 1
        }
        else {
            cursor = cursor + 1
        }
    }
    return cursor
}

micro valkyrie_parse_quote_capture(raw: utf8, base: usize) -> Option<ValkyrieQuoteCapture> {
    let chars: [char] = valkyrie_source_chars(raw)
    let length: usize = chars.length()
    let mut quote_index: usize = 0
    let mut found: bool = false
    while quote_index < length {
        if valkyrie_is_quote_char(chars⁅quote_index⁆) {
            found = true
            break
        }
        quote_index = quote_index + 1
    }
    if !found {
        return None
    }
    let quote: char = chars⁅quote_index⁆
    let run: usize = valkyrie_quote_run_length(chars, quote_index, length, quote)
    if run == 0 {
        return None
    }
    if run == 2 as usize {
        return Some(ValkyrieQuoteCapture {
            quote_prefix: valkyrie_chars_text(chars, 0, quote_index),
            quote: quote,
            quote_count: 2,
            content_start: quote_index + 2 as usize,
            content_stop: quote_index + 2 as usize,
            span: ValkyrieSpan { start: base, stop: base + length }
        })
    }
    if quote_index + run * 2 > length {
        return None
    }
    return Some(ValkyrieQuoteCapture {
        quote_prefix: valkyrie_chars_text(chars, 0, quote_index),
        quote: quote,
        quote_count: run,
        content_start: quote_index + run,
        content_stop: length - run,
        span: ValkyrieSpan { start: base, stop: base + length }
    })
}

micro valkyrie_chars_text(chars: [char], start: usize, stop: usize) -> utf8 {
    let mut builder: Utf8Builder = Utf8Builder::new(stop - start)
    let mut index: usize = start
    while index < stop && index < chars.length() {
        builder.append(chars⁅index⁆)
        index = index + 1
    }
    return builder.build()
}

micro valkyrie_hex_digit_value(ch: char) -> i32 {
    if ch >= '0' && ch <= '9' {
        return (ch as u32) as i32 - 48
    }
    if ch >= 'a' && ch <= 'f' {
        return (ch as u32) as i32 - 97 + 10
    }
    if ch >= 'A' && ch <= 'F' {
        return (ch as u32) as i32 - 65 + 10
    }
    return -1
}

# 读取恰好四位十六进制；失败返回 -1。
micro valkyrie_parse_four_hex(chars: [char], index: usize, stop: usize) -> i32 {
    if index + 4 as usize > stop {
        return -1
    }
    let mut value: i32 = 0
    let mut offset: usize = 0
    while offset < 4 as usize {
        let digit: i32 = valkyrie_hex_digit_value(chars⁅index + offset⁆)
        if digit < 0 {
            return -1
        }
        value = value * 16 + digit
        offset = offset + 1
    }
    return value
}

micro valkyrie_decode_error(code: utf8, message: utf8, start: usize, stop: usize) -> ValkyrieParseResult<utf8> {
    return Fail(new_valkyrie_diagnostic("", code, message, start, stop, 1, 1))
}

micro valkyrie_decode_cooked_chars(chars: [char], start: usize, stop: usize, base: usize) -> ValkyrieParseResult<utf8> {
    let mut builder: Utf8Builder = Utf8Builder::new(stop - start + 4 as usize)
    let mut index: usize = start
    while index < stop {
        let ch: char = chars⁅index⁆
        if ch != '\\' {
            builder.append(ch)
            index = index + 1
            continue
        }
        if index + 1 >= stop {
            return valkyrie_decode_error("valkyrie.parse.lex_string_escape", "escape is missing a following character", base + index, base + stop)
        }
        let esc: char = chars⁅index + 1⁆
        let mut handled: bool = true
        if esc == 'n' {
            builder.append('\n' as char)
        }
        else if esc == 'r' {
            builder.append('\r' as char)
        }
        else if esc == 't' {
            builder.append('\t' as char)
        }
        else if esc == 'b' {
            builder.append('\u0008' as char)
        }
        else if esc == 'f' {
            builder.append('\u000C' as char)
        }
        else if esc == '/' {
            builder.append('/' as char)
        }
        else if esc == '\\' {
            builder.append('\\' as char)
        }
        else if esc == '\u0027' {
            builder.append('\u0027' as char)
        }
        else if esc == '"' {
            builder.append('"' as char)
        }
        else if esc == '\{' {
            builder.append('\{' as char)
        }
        else if esc == '\}' {
            builder.append('\}' as char)
        }
        else if esc == 'u' {
            let digits_start: usize = index + 2 as usize
            let value: i32 = valkyrie_parse_four_hex(chars, digits_start, stop)
            if value < 0 {
                let mut end: usize = digits_start
                while end < stop && end < digits_start + 4 as usize && valkyrie_hex_digit_value(chars⁅end⁆) >= 0 {
                    end = end + 1
                }
                return valkyrie_decode_error("valkyrie.parse.lex_invalid_unicode_escape", "invalid unicode escape: exactly four hexadecimal digits are required", base + index, base + end)
            }
            let digits_end: usize = digits_start + 4 as usize
            if value >= 0xD800 && value <= 0xDBFF {
                if digits_end + 6 as usize > stop || chars⁅digits_end⁆ != '\\' || chars⁅digits_end + 1⁆ != 'u' {
                    return valkyrie_decode_error("valkyrie.parse.lex_unicode_surrogate", "isolated high surrogate escape requires an adjacent low surrogate", base + index, base + digits_end)
                }
                let low: i32 = valkyrie_parse_four_hex(chars, digits_end + 2 as usize, stop)
                if low < 0 || low < 0xDC00 || low > 0xDFFF {
                    return valkyrie_decode_error("valkyrie.parse.lex_unicode_surrogate", "high surrogate escape must be followed by a low surrogate", base + index, base + digits_end + 6 as usize)
                }
                let scalar: u32 = (0x10000 as u32)
                    + (((value - 0xD800) as u32) << 10)
                    + ((low - 0xDC00) as u32)
                builder.append(scalar as char)
                index = digits_end + 6 as usize
                continue
            }
            if value >= 0xDC00 && value <= 0xDFFF {
                return valkyrie_decode_error("valkyrie.parse.lex_unicode_surrogate", "isolated low surrogate escape is not a Unicode scalar", base + index, base + digits_end)
            }
            builder.append((value as u32) as char)
            index = digits_end
            continue
        }
        else {
            handled = false
        }
        if !handled {
            return valkyrie_decode_error("valkyrie.parse.lex_unknown_escape", "unknown escape sequence", base + index, base + index + 2 as usize)
        }
        index = index + 2 as usize
    }
    return Fine(builder.build())
}

micro valkyrie_decode_cooked_text(raw: utf8, base: usize) -> ValkyrieParseResult<utf8> {
    let chars: [char] = valkyrie_source_chars(raw)
    return valkyrie_decode_cooked_chars(chars, 0, chars.length(), base)
}

# 字节字面量解码：`\n \t \r \0 \\ \' \" \xNN`，必须恰好一个字节。
micro valkyrie_decode_byte_text(raw: utf8, base: usize) -> ValkyrieParseResult<utf8> {
    let chars: [char] = valkyrie_source_chars(raw)
    let stop: usize = chars.length()
    let mut builder: Utf8Builder = Utf8Builder::new(4)
    let mut count: usize = 0
    let mut index: usize = 0
    while index < stop {
        let ch: char = chars⁅index⁆
        if ch != '\\' {
            if (ch as u32) > 0x7F as u32 {
                return valkyrie_decode_error("valkyrie.parse.lex_byte_literal", "byte literal content must be ASCII", base + index, base + index + 1)
            }
            builder.append(ch)
            count = count + 1
            index = index + 1
            continue
        }
        if index + 1 >= stop {
            return valkyrie_decode_error("valkyrie.parse.lex_character_escape", "byte escape is missing a following character", base + index, base + stop)
        }
        let esc: char = chars⁅index + 1⁆
        if esc == 'n' {
            builder.append('\n' as char)
            count = count + 1
            index = index + 2
        }
        else if esc == 't' {
            builder.append('\t' as char)
            count = count + 1
            index = index + 2
        }
        else if esc == 'r' {
            builder.append('\r' as char)
            count = count + 1
            index = index + 2
        }
        else if esc == '0' {
            builder.append('\u0000' as char)
            count = count + 1
            index = index + 2
        }
        else if esc == '\\' {
            builder.append('\\' as char)
            count = count + 1
            index = index + 2
        }
        else if esc == '\u0027' {
            builder.append('\u0027' as char)
            count = count + 1
            index = index + 2
        }
        else if esc == '"' {
            builder.append('"' as char)
            count = count + 1
            index = index + 2
        }
        else if esc == 'x' {
            let digits_start: usize = index + 2 as usize
            if digits_start + 2 as usize > stop
                || valkyrie_hex_digit_value(chars⁅digits_start⁆) < 0
                || valkyrie_hex_digit_value(chars⁅digits_start + 1⁆) < 0 {
                return valkyrie_decode_error("valkyrie.parse.lex_unknown_escape", "byte hex escape requires exactly two hexadecimal digits", base + index, base + index + 2 as usize)
            }
            let byte_value: i32 = valkyrie_hex_digit_value(chars⁅digits_start⁆) * 16 + valkyrie_hex_digit_value(chars⁅digits_start + 1⁆)
            builder.append((byte_value as u32) as char)
            count = count + 1
            index = digits_start + 2 as usize
        }
        else {
            return valkyrie_decode_error("valkyrie.parse.lex_unknown_escape", "unknown byte escape sequence", base + index, base + index + 2 as usize)
        }
    }
    if count != 1 {
        return valkyrie_decode_error("valkyrie.parse.lex_byte_literal", "byte literal must encode exactly one byte", base, base + stop)
    }
    return Fine(builder.build())
}

# 属性参数等常量文本消费者：按统一引号捕获规则解出文本值。
# 原样前缀不转义；普通文本解码；字节/未知前缀结构化失败。
micro valkyrie_decode_quoted_token(raw: utf8, base: usize) -> ValkyrieParseResult<utf8> {
    match valkyrie_parse_quote_capture(raw, base) {
        case Some(capture):
            let chars: [char] = valkyrie_source_chars(raw)
            let content: utf8 = valkyrie_chars_text(chars, capture.content_start, capture.content_stop)
            if capture.quote_prefix == "r" {
                return Fine(content)
            }
            if capture.quote_prefix == "b" {
                return valkyrie_decode_error("valkyrie.parse.lex_string_escape", "byte literal is not text", capture.span.start, capture.span.stop)
            }
            if capture.quote_prefix.length() > 0 {
                return valkyrie_decode_error("valkyrie.parse.lex_unknown_prefix", "unknown quote prefix", base, base + capture.content_start)
            }
            return valkyrie_decode_cooked_text(content, base + capture.content_start)
        case None:
            return valkyrie_decode_error("valkyrie.parse.lex_string_terminator", "incomplete quoted capture", base, base + raw.length())
    }
}
