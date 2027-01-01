namespace std.data.text.valkyrie;

using std.data.text.valkyrie;

using std.types.{Option};
using std.text::{Utf8View, Utf8Text, TextSpan};

# 词法类别 `K` 只描述叶子的词法事实，与结构类别 `ValkyrieSyntaxKind` 分离。
# 关键字不再各自占用顶层词类：`Keyword` 是统一类别，具体关键字由载荷
# `ValkyrieKeyword` 携带。宏定界符与内部词素均保留为真实符号与词法单元。

enums ValkyrieTokenKind {
    Identifier
    Integer
    Float
    Text
    Character
    Byte
    Symbol
    EndOfFile
    Keyword
    Whitespace
    LineComment
    BlockComment
    Invalid
}

# 带载荷的关键字身份。保留字按规定位置解释；上下文词仍以 Identifier 进入，
# 由语法规则在对应位置判定。
enums ValkyrieKeyword {
    Raise
}

# Token 只保存源身份与区间，不复制词素：`valkyrie_token_text` 按需从源切片。
# `span` 是标量（UTF-8 码点）区间；字节区间被缓存，避免切片前重扫源前缀。
# 反引号名整体 span 保留反引号，文本字节区间覆盖去定界名；两种形式均可查询。
structure ValkyrieToken {
    kind: ValkyrieTokenKind
    source: utf8
    span: ValkyrieSpan
    byte_start: usize
    byte_stop: usize
    text_byte_start: usize
    text_byte_stop: usize
    line: usize
    column: usize
    # 反引号包裹的非普通标识符按运算符拼写保留，供成员查询区分语法形式。
    operator_name: bool
    backtick: bool
    # 仅当 kind == Keyword 时为 Some；载荷区分具体关键字身份。
    keyword: Option<ValkyrieKeyword>
}

micro new_valkyrie_token(
    kind: ValkyrieTokenKind,
    source: utf8,
    start: usize,
    stop: usize,
    byte_start: usize,
    byte_stop: usize,
    line: usize,
    column: usize
) -> ValkyrieToken {
    return ValkyrieToken {
        kind: kind,
        source: source,
        span: ValkyrieSpan { start: start, stop: stop },
        byte_start: byte_start,
        byte_stop: byte_stop,
        text_byte_start: byte_start,
        text_byte_stop: byte_stop,
        line: line,
        column: column,
        operator_name: false,
        backtick: false,
        keyword: None
    }
}

micro new_valkyrie_keyword_token(
    keyword: ValkyrieKeyword,
    source: utf8,
    start: usize,
    stop: usize,
    byte_start: usize,
    byte_stop: usize,
    line: usize,
    column: usize
) -> ValkyrieToken {
    return ValkyrieToken {
        kind: Keyword,
        source: source,
        span: ValkyrieSpan { start: start, stop: stop },
        byte_start: byte_start,
        byte_stop: byte_stop,
        text_byte_start: byte_start,
        text_byte_stop: byte_stop,
        line: line,
        column: column,
        operator_name: false,
        backtick: false,
        keyword: Some(keyword)
    }
}

micro new_valkyrie_backtick_token(
    kind: ValkyrieTokenKind,
    source: utf8,
    start: usize,
    stop: usize,
    byte_start: usize,
    byte_stop: usize,
    line: usize,
    column: usize,
    operator_name: bool
) -> ValkyrieToken {
    return ValkyrieToken {
        kind: kind,
        source: source,
        span: ValkyrieSpan { start: start, stop: stop },
        byte_start: byte_start,
        byte_stop: byte_stop,
        text_byte_start: byte_start + 1,
        text_byte_stop: byte_stop - 1,
        line: line,
        column: column,
        operator_name: operator_name,
        backtick: true,
        keyword: None
    }
}

micro eof_valkyrie_token(source: utf8, position: usize, byte_position: usize, line: usize, column: usize) -> ValkyrieToken {
    return ValkyrieToken {
        kind: EndOfFile,
        source: source,
        span: ValkyrieSpan { start: position, stop: position },
        byte_start: byte_position,
        byte_stop: byte_position,
        text_byte_start: byte_position,
        text_byte_stop: byte_position,
        line: line,
        column: column,
        operator_name: false,
        backtick: false,
        keyword: None
    }
}

micro valkyrie_token_text(token: ValkyrieToken) -> utf8 {
    if token.text_byte_stop <= token.text_byte_start {
        return ""
    }
    let alias_byte: u8 = valkyrie_token_spelling_alias_byte(token)
    if alias_byte == 58_u8 { return "::" }
    if alias_byte == 38_u8 { return "&&" }
    if alias_byte == 124_u8 { return "||" }
    let view: Utf8View = Utf8View::new(token.source, TextSpan {
        offset: token.text_byte_start,
        length: token.text_byte_stop - token.text_byte_start
    })
    return Utf8Text::from_bytes_unchecked(view.to_bytes())
}

# Each alias normalizes to two copies of an ASCII byte. Zero denotes a
# source spelling, so an ordinary lexeme does not construct an empty text.
private micro valkyrie_token_spelling_alias_byte(token: ValkyrieToken) -> u8 {
    if token.text_byte_stop - token.text_byte_start == 3 as usize {
        let first: char = token.source.character_at_byte(token.text_byte_start)
        if first == '⸬' {
            return 58_u8
        }
        if first == '∧' {
            return 38_u8
        }
        if first == '∨' {
            return 124_u8
        }
    }
    return 0_u8
}

# Lookahead only needs equality; compare the original byte range without
# constructing a view or an owned copy of the lexeme.
micro valkyrie_token_has_spelling(token: ValkyrieToken, expected: utf8) -> bool {
    let start: usize = token.text_byte_start
    let stop: usize = token.text_byte_stop
    let length: usize = expected.byte_length()
    if stop <= start { return length == 0 }
    let alias_byte: u8 = valkyrie_token_spelling_alias_byte(token)
    if alias_byte != 0_u8 {
        return length == 2 && expected.byte_at(0) == alias_byte && expected.byte_at(1) == alias_byte
    }
    if stop - start != length { return false }
    let mut index: usize = 0
    while index < length {
        if token.source.byte_at(start + index) != expected.byte_at(index) { return false }
        index = index + 1
    }
    return true
}

# Full source spelling, including backtick delimiters and quote prefixes.
micro valkyrie_token_raw_text(token: ValkyrieToken) -> utf8 {
    if token.byte_stop <= token.byte_start {
        return ""
    }
    let view: Utf8View = Utf8View::new(token.source, TextSpan {
        offset: token.byte_start,
        length: token.byte_stop - token.byte_start
    })
    return Utf8Text::from_bytes_unchecked(view.to_bytes())
}

# trivia 仅含空白与注释；宏片段是正式语法单元，不进入 trivia 通道。
micro valkyrie_token_is_trivia(token: ValkyrieToken) -> bool {
    match token.kind {
        case Whitespace:
            return true
        case LineComment:
            return true
        case BlockComment:
            return true
        else:
            return false
    }
}

micro valkyrie_token_is_invalid(token: ValkyrieToken) -> bool {
    match token.kind {
        case Invalid:
            return true
        else:
            return false
    }
}

# `raise` 是带载荷的关键字，不再是独立顶层词类。
micro valkyrie_token_is_raise_keyword(token: ValkyrieToken) -> bool {
    match token.kind {
        case Keyword:
            match token.keyword {
                case Some(keyword):
                    match keyword {
                        case Raise:
                            return true
                        else:
                            return false
                    }
                else:
                    return false
            }
        else:
            return false
    }
}

micro valkyrie_token_is_keyword(token: ValkyrieToken) -> bool {
    match token.kind {
        case Keyword:
            return true
        else:
            return false
    }
}

micro valkyrie_token_is_identifier(token: ValkyrieToken) -> bool {
    match token.kind {
        case Identifier:
            return true
        else:
            return false
    }
}

micro valkyrie_token_is_integer(token: ValkyrieToken) -> bool {
    match token.kind {
        case Integer:
            return true
        else:
            return false
    }
}

micro valkyrie_token_is_float(token: ValkyrieToken) -> bool {
    match token.kind {
        case Float:
            return true
        else:
            return false
    }
}

micro valkyrie_token_is_text(token: ValkyrieToken) -> bool {
    match token.kind {
        case Text:
            return true
        else:
            return false
    }
}

micro valkyrie_token_is_character(token: ValkyrieToken) -> bool {
    match token.kind {
        case Character:
            return true
        else:
            return false
    }
}

micro valkyrie_token_is_byte(token: ValkyrieToken) -> bool {
    match token.kind {
        case Byte:
            return true
        else:
            return false
    }
}

micro valkyrie_token_is_symbol(token: ValkyrieToken) -> bool {
    match token.kind {
        case Symbol:
            return true
        else:
            return false
    }
}

micro valkyrie_token_is_eof(token: ValkyrieToken) -> bool {
    match token.kind {
        case EndOfFile:
            return true
        else:
            return false
    }
}
