namespace std.data.text.valkyrie;

# Valkyrie `.v` 词法标记。关键字保留为 Identifier，由语法层按上下文识别，
# 避免把可作字段/路径名的词锁死在词法层。
# kind 取稳定小写标记串：identifier / integer / float / text / character / symbol / eof。

structure ValToken {
    kind: utf8
    text: utf8
    span: ValkyrieSpan
    line: usize
    column: usize
}

micro new_val_token(
    kind: utf8,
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
        kind: "eof",
        text: "",
        span: ValkyrieSpan { start: position, stop: position },
        line: line,
        column: column
    }
}

micro val_token_is(token: ValToken, kind: utf8) -> bool {
    return token.kind == kind
}

micro val_token_text_is(token: ValToken, kind: utf8, text: utf8) -> bool {
    return token.kind == kind && token.text == text
}
