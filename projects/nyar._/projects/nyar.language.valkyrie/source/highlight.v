namespace nyar.language.valkyrie;

using nyar.language.valkyrie;

using std.collection::{ArrayList};
using std.types::{Option, Some, None};
using std.data.text.valkyrie;
using std.text::{Utf8ByteIndicator, byte_indicates, Utf8Builder};

# 基础语法高亮：只扫描源码文本，不启动类型检查或 LSP。
# 区间使用码点偏移（半开区间 [start, stop)），供编辑器按 UTF-16 坐标再换算。

structure HighlightToken {
    start: usize
    stop: usize
    kind: utf8
}

micro highlight_is_identifier_start(ch: char) -> bool {
    return (ch >= 'a' && ch <= 'z') || (ch >= 'A' && ch <= 'Z') || ch == '_'
}

micro highlight_is_identifier_continue(ch: char) -> bool {
    return highlight_is_identifier_start(ch) || (ch >= '0' && ch <= '9')
}

micro highlight_is_digit(ch: char) -> bool {
    return ch >= '0' && ch <= '9'
}

micro highlight_is_keyword(text: utf8) -> bool {
    if text == "namespace" || text == "using" || text == "micro" || text == "mezzo" || text == "macro" {
        return true
    }
    if text == "structure" || text == "class" || text == "unite" || text == "union" || text == "enums" || text == "eidos" {
        return true
    }
    if text == "imply" || text == "trait" || text == "type" || text == "let" || text == "mut" {
        return true
    }
    if text == "if" || text == "else" || text == "match" || text == "case" || text == "while" || text == "loop" {
        return true
    }
    if text == "return" || text == "break" || text == "continue" || text == "private" || text == "public" || text == "internal" {
        return true
    }
    if text == "true" || text == "false" || text == "null" || text == "unit" || text == "as" || text == "in" {
        return true
    }
    return false
}

micro highlight_source_chars(source: utf8) -> [char] {
    let mut iter: Utf8ByteIndicator = byte_indicates(source)
    let mut chars: ArrayList<char> = ArrayList::new(0)
    let mut running: bool = true
    while running {
        match iter.next() {
            case Some(item):
                chars.push(item.1)
            case None:
                running = false
        }
    }
    return chars.to_array()
}

micro highlight_chars_text(chars: [char], start: usize, stop: usize) -> utf8 {
    let mut builder: Utf8Builder = Utf8Builder::new(stop - start + 1)
    let mut index: usize = start
    while index < stop && index < chars.length() {
        builder.append(chars⁅index⁆)
        index = index + 1
    }
    return builder.build()
}

micro highlight_list_contains(items: [utf8], value: utf8) -> bool {
    let mut index: usize = 0
    while index < items.length() {
        if items⁅index⁆ == value {
            return true
        }
        index = index + 1
    }
    return false
}

micro valkyrie_highlight_tokens(source: utf8) -> [HighlightToken] {
    return valkyrie_semantic_highlight_tokens(source, [], [])
}

# 语义高亮：在基础扫描之上，用已知符号名与类型名区分函数/类型标识符。
# 只消费调用方给出的名字集合，不触发完整类型检查。
micro valkyrie_semantic_highlight_tokens(
    source: utf8,
    symbols: [utf8],
    types: [utf8]
) -> [HighlightToken] {
    let chars: [char] = highlight_source_chars(source)
    let length: usize = chars.length()
    let mut tokens: ArrayList<HighlightToken> = ArrayList::new(length / 4 + 1)
    let mut index: usize = 0
    while index < length {
        let ch: char = chars⁅index⁆
        if ch == ' ' || ch == '\t' || ch == '\r' || ch == '\n' {
            index = index + 1
            continue
        }
        # 行注释 `#`（排除块注释 `#>`）
        if ch == '#' && !(index + 1 < length && chars⁅index + 1⁆ == '>') {
            let start: usize = index
            while index < length && chars⁅index⁆ != '\n' {
                index = index + 1
            }
            tokens.push(HighlightToken { start: start, stop: index, kind: "comment" })
            continue
        }
        if ch == '#' && index + 1 < length && chars⁅index + 1⁆ == '>' {
            let start: usize = index
            index = index + 2
            let mut closed: bool = false
            while index + 1 < length {
                if chars⁅index⁆ == '#' && chars⁅index + 1⁆ == '>' {
                    index = index + 2
                    closed = true
                    break
                }
                index = index + 1
            }
            if !closed {
                index = length
            }
            tokens.push(HighlightToken { start: start, stop: index, kind: "comment" })
            continue
        }
        if ch == '"' || ch == '\u0027' {
            let start: usize = index
            index = valkyrie_skip_quote_capture(chars, index, length)
            if index <= start {
                index = length
            }
            tokens.push(HighlightToken { start: start, stop: index, kind: "string" })
            continue
        }
        if highlight_is_identifier_start(ch) {
            let start: usize = index
            index = index + 1
            while index < length && highlight_is_identifier_continue(chars⁅index⁆) {
                index = index + 1
            }
            if index < length && (chars⁅index⁆ == '"' || chars⁅index⁆ == '\u0027') {
                index = valkyrie_skip_quote_capture(chars, index, length)
                tokens.push(HighlightToken { start: start, stop: index, kind: "string" })
                continue
            }
            let text: utf8 = highlight_chars_text(chars, start, index)
            let mut kind: utf8 = "identifier"
            if highlight_is_keyword(text) {
                kind = "keyword"
            }
            else if highlight_list_contains(types, text) {
                kind = "type"
            }
            else if highlight_list_contains(symbols, text) {
                kind = "function"
            }
            tokens.push(HighlightToken { start: start, stop: index, kind: kind })
            continue
        }
        if highlight_is_digit(ch) {
            let start: usize = index
            index = index + 1
            while index < length && (highlight_is_identifier_continue(chars⁅index⁆) || chars⁅index⁆ == '.') {
                index = index + 1
            }
            tokens.push(HighlightToken { start: start, stop: index, kind: "number" })
            continue
        }
        let start: usize = index
        index = index + 1
        tokens.push(HighlightToken { start: start, stop: index, kind: "symbol" })
    }
    return tokens.to_array()
}

micro valkyrie_highlight_kind_at(tokens: [HighlightToken], offset: usize) -> utf8 {
    let mut index: usize = 0
    while index < tokens.length() {
        let token: HighlightToken = tokens⁅index⁆
        if offset >= token.start && offset < token.stop {
            return token.kind
        }
        index = index + 1
    }
    return ""
}
