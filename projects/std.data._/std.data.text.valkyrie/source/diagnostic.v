namespace std.data.text.valkyrie;

using std.text::{Utf8ByteIndicator, byte_indicates};

# Valkyrie 源码诊断：自带路径、码表、消息与一基行列位置。
# 词法/语法错误在解析期产出；语义阶段复用同一结构以便归因到首个失败阶段。

structure ValkyrieDiagnostic {
    path: utf8
    code: utf8
    message: utf8
    span: ValkyrieSpan
    line: usize
    column: usize
}

[tag(ValkyrieParseResultKind)]
unite ValkyrieParseResult<T> {
    [tag(0)]
    [constructor]
    Fine { value: T }
    [tag(1)]
    [constructor]
    Fail { diagnostic: ValkyrieDiagnostic }
}

micro empty_valkyrie_diagnostic() -> ValkyrieDiagnostic {
    return ValkyrieDiagnostic {
        path: "",
        code: "",
        message: "",
        span: ValkyrieSpan { start: 0, stop: 0 },
        line: 1,
        column: 1
    }
}

micro new_valkyrie_diagnostic(
    path: utf8,
    code: utf8,
    message: utf8,
    start: usize,
    stop: usize,
    line: usize,
    column: usize
) -> ValkyrieDiagnostic {
    return ValkyrieDiagnostic {
        path: path,
        code: code,
        message: message,
        span: ValkyrieSpan { start: start, stop: stop },
        line: line,
        column: column
    }
}

micro valkyrie_diagnostic_with_path(diagnostic: ValkyrieDiagnostic, path: utf8) -> ValkyrieDiagnostic {
    if diagnostic.path.length() > 0 {
        return diagnostic
    }
    let mut out: ValkyrieDiagnostic = diagnostic
    out.path = path
    return out
}

# 以码点口径把源内偏移换算为一基行列；供语义阶段对 AST span 归因。
micro valkyrie_position_at(source: utf8, offset: usize) -> TextPosition {
    let mut iter: Utf8ByteIndicator = byte_indicates(source)
    let mut line: usize = 1
    let mut column: usize = 1
    let mut consumed: usize = 0
    while consumed < offset {
        match iter.next() {
            case Some(item):
                let ch: char = item.1
                if ch == '\n' {
                    line = line + 1
                    column = 1
                }
                else {
                    column = column + 1
                }
                consumed = consumed + 1
            case None:
                return TextPosition { line: line, column: column }
        }
    }
    return TextPosition { line: line, column: column }
}

micro format_valkyrie_diagnostic(diagnostic: ValkyrieDiagnostic) -> utf8 {
    let path_text: utf8 = if diagnostic.path.length() > 0 { diagnostic.path } else { "<source>" }
    return path_text
        ++ ":" ++ "{diagnostic.line}"
        ++ ":" ++ "{diagnostic.column}"
        ++ ": " ++ diagnostic.message
        ++ " [" ++ diagnostic.code ++ "]"
}
