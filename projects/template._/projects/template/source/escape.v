namespace template;

# 转义上下文（合同 §9.4）：上下文是结构类型（枚举），不得以 bool / 数字参数
# 选择上下文，也不得把其它上下文静默当 HTML 或反之。
#
# `template_escape_with` 是唯一转义实现入口；`template_escape_html` 保留为
# `HtmlText` 投影，旧行为不变。

enums TemplateEscapeContext {
    HtmlText
    HtmlAttribute
    UrlComponent
    PlainText
}

# 唯一转义实现入口：按上下文分派，各上下文独立语义。
micro template_escape_with(text: utf8, context: TemplateEscapeContext) -> utf8 {
    match context {
        case HtmlText:
            return template_escape_html_entities(text)
        case HtmlAttribute:
            return template_escape_html_attribute(text)
        case UrlComponent:
            return template_escape_url_component(text)
        case PlainText:
            return text
    }
}

# 旧入口保留：HtmlText 投影，行为与既有 HTML 转义一致。
micro template_escape_html(text: utf8) -> utf8 {
    return template_escape_with(text, HtmlText)
}

# HTML 文本上下文：`&` `<` `>` `"` `'` 实体转义（无损）。
micro template_escape_html_entities(text: utf8) -> utf8 {
    let mut output: utf8 = ""
    let length: usize = text.length()
    let mut index: usize = 0
    while index < length {
        let c: char = text⁅index⁆
        if c == '&' {
            output = output + "&amp;"
        }
        else if c == '<' {
            output = output + "&lt;"
        }
        else if c == '>' {
            output = output + "&gt;"
        }
        else if c == '"' {
            output = output + "&quot;"
        }
        else if c == '\'' {
            output = output + "&#x27;"
        }
        else {
            output = output + text.slice(index, 1)
        }
        index = index + 1
    }
    return output
}

# HTML 属性上下文：除实体转义外，引号等危险字符必须转义，属性值不突破引号边界。
# 实体映射与 HtmlText 同源；属性上下文独立分支，不静默复用文本上下文以外的语义。
micro template_escape_html_attribute(text: utf8) -> utf8 {
    return template_escape_html_entities(text)
}

# URL 组件上下文：百分号编码。未保留字符（A-Z a-z 0-9 `-` `_` `.` `~`）原样保留，
# 其余 UTF-8 字节按 `%XX` 大写十六进制编码。
micro template_escape_url_component(text: utf8) -> utf8 {
    let bytes: [u8] = text.bytes()
    let mut output: utf8 = ""
    let mut index: usize = 0
    while index < bytes.length() {
        let byte: u8 = bytes⁅index⁆
        if template_url_unreserved(byte) {
            output = output + std::text::encode_char_as_utf8(byte as char)
        }
        else {
            output = output + "%" + template_hex_byte(byte)
        }
        index = index + 1
    }
    return output
}

# 未保留字节：RFC 3986 unreserved 集合。
micro template_url_unreserved(byte: u8) -> bool {
    let code: i64 = byte as i64
    if code >= 65 && code <= 90 {
        return true
    }
    if code >= 97 && code <= 122 {
        return true
    }
    if code >= 48 && code <= 57 {
        return true
    }
    return code == 45 || code == 95 || code == 46 || code == 126
}

micro template_hex_nibble(nibble: i64) -> char {
    let mut code: u32 = 0
    if nibble < 10 {
        code = (nibble + 48) as u32
    }
    else {
        code = (nibble + 55) as u32
    }
    return code as char
}

micro template_hex_byte(byte: u8) -> utf8 {
    let value: i64 = byte as i64
    let high: i64 = value / 16
    let low: i64 = value % 16
    return std::text::encode_char_as_utf8(template_hex_nibble(high))
        + std::text::encode_char_as_utf8(template_hex_nibble(low))
}
