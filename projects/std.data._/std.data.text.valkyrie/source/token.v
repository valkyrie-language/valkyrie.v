namespace std.data.text.valkyrie;

using std.data.text.valkyrie;

using std.text::{Utf8View, Utf8Text, TextSpan};

# Reserved keywords are distinct from backtick identifiers.
# Trivia and illegal units are first-class kinds: the lexer covers the whole
# source and never drops trivia or stops at the first illegal unit.

enums ValkyrieTokenKind {
    Identifier
    Integer
    Float
    Text
    Character
    Byte
    Symbol
    EndOfFile
    RAISE_KEYWORD
    Whitespace
    LineComment
    BlockComment
    TemplateFragment
    Invalid
}

# Token stores only source identity and ranges. Lexeme bytes are never copied
# into the token: `valkyrie_token_text` slices the immutable source on demand.
# `span` is the scalar (UTF-8 code point) range used by the language front end;
# byte offsets are cached so slicing does not rescan the source prefix.
# For backtick names the full span retains the raw backticks while the text
# byte range covers the dequoted name; both forms remain queryable.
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
        backtick: false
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
        backtick: true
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
        backtick: false
    }
}

micro valkyrie_token_text(token: ValkyrieToken) -> utf8 {
    if token.text_byte_stop <= token.text_byte_start {
        return ""
    }
    if token.text_byte_stop - token.text_byte_start == 3 as usize {
        let first: char = token.source.character_at_byte(token.text_byte_start)
        if first == '⸬' {
            return "::"
        }
        if first == '∧' {
            return "&&"
        }
        if first == '∨' {
            return "||"
        }
    }
    let view: Utf8View = Utf8View::new(token.source, TextSpan {
        offset: token.text_byte_start,
        length: token.text_byte_stop - token.text_byte_start
    })
    return Utf8Text::from_bytes_unchecked(view.to_bytes())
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

micro valkyrie_token_is_trivia(token: ValkyrieToken) -> bool {
    match token.kind {
        case Whitespace:
            return true
        case LineComment:
            return true
        case BlockComment:
            return true
        case TemplateFragment:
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

micro valkyrie_token_is_raise_keyword(token: ValkyrieToken) -> bool {
    match token.kind {
        case RAISE_KEYWORD:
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