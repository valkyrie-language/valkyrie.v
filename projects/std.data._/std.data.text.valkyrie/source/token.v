namespace std.data.text.valkyrie;

using std.data.text.valkyrie;

# Reserved keywords are distinct from backtick identifiers.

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
}

structure ValkyrieToken {
    kind: ValkyrieTokenKind
    text: utf8
    span: ValkyrieSpan
    line: usize
    column: usize
    # 反引号包裹的非普通标识符按运算符拼写保留，供成员查询区分语法形式。
    operator_name: bool
}

micro new_valkyrie_token(
    kind: ValkyrieTokenKind,
    text: utf8,
    start: usize,
    stop: usize,
    line: usize,
    column: usize
) -> ValkyrieToken {
    return ValkyrieToken {
        kind: kind,
        text: text,
        span: ValkyrieSpan { start: start, stop: stop },
        line: line,
        column: column,
        operator_name: false
    }
}

micro new_valkyrie_operator_token(
    kind: ValkyrieTokenKind,
    text: utf8,
    start: usize,
    stop: usize,
    line: usize,
    column: usize
) -> ValkyrieToken {
    return ValkyrieToken {
        kind: kind,
        text: text,
        span: ValkyrieSpan { start: start, stop: stop },
        line: line,
        column: column,
        operator_name: true
    }
}

micro eof_valkyrie_token(position: usize, line: usize, column: usize) -> ValkyrieToken {
    return ValkyrieToken {
        kind: EndOfFile,
        text: "",
        span: ValkyrieSpan { start: position, stop: position },
        line: line,
        column: column,
        operator_name: false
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
