namespace std.data.text.valkyrie;

using std.data.text.valkyrie;

# Valkyrie `.v` 词法标记。关键字保留为 Identifier，由语法层按上下文识别，
# 避免把可作字段/路径名的词锁死在词法层。

enums ValTokenKind {
    Identifier
    Integer
    Float
    Text
    Character
    Byte
    Symbol
    EndOfFile
}

structure ValToken {
    kind: ValTokenKind
    text: utf8
    span: ValkyrieSpan
    line: usize
    column: usize
}

micro val_token_kind_text(kind: ValTokenKind) -> utf8 {
    match kind {
        case Identifier: return "identifier"
        case Integer: return "integer"
        case Float: return "float"
        case Text: return "text"
        case Character: return "character"
        case Byte: return "byte"
        case Symbol: return "symbol"
        case EndOfFile: return "eof"
    }
}

micro new_val_token(
    kind: ValTokenKind,
    text: utf8,
    start: usize,
    stop: usize,
    line: usize,
    column: usize
) -> ValToken {
    return ValToken {
        kind: kind,
        text: text,
        span: ValkyrieSpan { start: start, stop: stop },
        line: line,
        column: column
    }
}

micro eof_val_token(position: usize, line: usize, column: usize) -> ValToken {
    return ValToken {
        kind: EndOfFile,
        text: "",
        span: ValkyrieSpan { start: position, stop: position },
        line: line,
        column: column
    }
}

micro val_token_kind_rank(kind: ValTokenKind) -> i32 {
    match kind {
        case Identifier:
            return 0
        case Integer:
            return 1
        case Float:
            return 2
        case Text:
            return 3
        case Character:
            return 4
        case Byte:
            return 5
        case Symbol:
            return 6
        case EndOfFile:
            return 7
    }
}

micro val_token_is(token: ValToken, kind: ValTokenKind) -> bool {
    return val_token_kind_rank(token.kind) == val_token_kind_rank(kind)
}

micro val_token_is_identifier(token: ValToken) -> bool {
    match token.kind {
        case Identifier:
            return true
        else:
            return false
    }
}

micro val_token_is_integer(token: ValToken) -> bool {
    match token.kind {
        case Integer:
            return true
        else:
            return false
    }
}

micro val_token_is_float(token: ValToken) -> bool {
    match token.kind {
        case Float:
            return true
        else:
            return false
    }
}

micro val_token_is_text(token: ValToken) -> bool {
    match token.kind {
        case Text:
            return true
        else:
            return false
    }
}

micro val_token_is_character(token: ValToken) -> bool {
    match token.kind {
        case Character:
            return true
        else:
            return false
    }
}

micro val_token_is_byte(token: ValToken) -> bool {
    match token.kind {
        case Byte:
            return true
        else:
            return false
    }
}

micro val_token_is_symbol(token: ValToken) -> bool {
    match token.kind {
        case Symbol:
            return true
        else:
            return false
    }
}

micro val_token_is_eof(token: ValToken) -> bool {
    match token.kind {
        case EndOfFile:
            return true
        else:
            return false
    }
}

micro val_token_text_is(token: ValToken, kind: ValTokenKind, text: utf8) -> bool {
    return val_token_is(token, kind) && token.text == text
}
