namespace std.data.text.valkyrie;

using std.data.text.valkyrie;

using std.collection::{ArrayList};
using std.text::{Utf8ByteIndicator, byte_indicates};

# Valkyrie 源码诊断：自带路径、码表、消息与一基行列位置。
# 词法/语法错误在解析期产出；语义阶段复用同一结构以便归因到首个失败阶段。

structure DiagnosticArgument {
    name: utf8
    value: utf8
}

# 稳定诊断身份：owner 标明产出方，code 是机器码，arguments 为具名结构化参数；
# message 只是当前语言下的展示文本，不参与身份判定。
structure ValkyrieDiagnostic {
    owner: utf8
    path: utf8
    code: utf8
    message: utf8
    arguments: [DiagnosticArgument]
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
        owner: "std.data.text.valkyrie",
        path: "",
        code: "",
        message: "",
        arguments: [],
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
        owner: "std.data.text.valkyrie",
        path: path,
        code: code,
        message: message,
        arguments: [],
        span: ValkyrieSpan { start: start, stop: stop },
        line: line,
        column: column
    }
}

micro new_valkyrie_diagnostic_with_arguments(
    path: utf8,
    code: utf8,
    arguments: [DiagnosticArgument],
    start: usize,
    stop: usize,
    line: usize,
    column: usize
) -> ValkyrieDiagnostic {
    return ValkyrieDiagnostic {
        owner: "std.data.text.valkyrie",
        path: path,
        code: code,
        message: "",
        arguments: arguments,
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

# 行首码点下标表：一次扫描建立后，同一源文件的多次位置查询按二分定位。
micro valkyrie_line_starts(source: utf8) -> [usize] {
    let mut starts: ArrayList<usize> = ArrayList::new(16)
    starts.push(0)
    let bytes: usize = source.byte_length()
    let mut byte_index: usize = 0
    let mut scalar_index: usize = 0
    while byte_index < bytes {
        if source.byte_at(byte_index) == 10 as u8 {
            starts.push(scalar_index + 1)
        }
        let width: usize = source.char_width_at(byte_index)
        if width == 0 {
            byte_index = byte_index + 1
        }
        else {
            byte_index = byte_index + width
        }
        scalar_index = scalar_index + 1
    }
    return starts.to_array()
}

micro valkyrie_position_from_line_starts(starts: [usize], offset: usize) -> TextPosition {
    let mut low: usize = 0
    let mut high: usize = starts.length()
    while low + 1 < high {
        let mid: usize = (low + high) / 2
        if starts⁅mid⁆ <= offset {
            low = mid
        }
        else {
            high = mid
        }
    }
    return TextPosition {
        line: low + 1,
        column: offset - starts⁅low⁆ + 1
    }
}

micro format_diagnostic_arguments(arguments: [DiagnosticArgument]) -> utf8 {
    if arguments.length() == 0 {
        return ""
    }
    let mut text: utf8 = ""
    let mut index: usize = 0
    while index < arguments.length() {
        if index > 0 {
            text = text ++ ", "
        }
        text = text ++ arguments⁅index⁆.name ++ "=" ++ arguments⁅index⁆.value
        index = index + 1
    }
    return text
}

structure DiagnosticMessageEntry {
    owner: utf8
    code: utf8
    language: utf8
    template: utf8
}

micro diagnostic_identity(owner: utf8, code: utf8) -> utf8 {
    return owner ++ "/" ++ code
}

# 按 owner/code 与展示语言查找消息模板；缺翻译返回空串，由调用方回退。
micro find_diagnostic_template(entries: [DiagnosticMessageEntry], owner: utf8, code: utf8, language: utf8) -> utf8 {
    let mut index: usize = 0
    while index < entries.length() {
        let entry: DiagnosticMessageEntry = entries⁅index⁆
        if entry.owner == owner && entry.code == code && entry.language == language {
            return entry.template
        }
        index = index + 1
    }
    return ""
}

micro diagnostic_parse_slot_index(text: utf8) -> i32 {
    if text.length() == 0 {
        return -1
    }
    let bytes: [u8] = text.bytes()
    let mut value: i32 = 0
    let mut index: usize = 0
    while index < bytes.length() {
        let code: i32 = bytes⁅index⁆ as i32
        if code < 48 || code > 57 {
            return -1
        }
        value = value * 10 + (code - 48)
        index = index + 1
    }
    return value
}

# 位置槽模板：单遍扫描，参数值原样插入，不把实参中的 `{1}` 再展开。
# 未使用调用端参数、重复槽位与任意顺序均合法。
micro apply_diagnostic_template(template: utf8, arguments: [DiagnosticArgument]) -> utf8 {
    let mut out: utf8 = ""
    let length: usize = template.length()
    let mut index: usize = 0
    while index < length {
        let ch: utf8 = template.slice(index, 1)
        if ch == "\{" {
            let mut cursor: usize = index + 1
            let mut slot_text: utf8 = ""
            let mut closed: bool = false
            while cursor < length {
                let inner: utf8 = template.slice(cursor, 1)
                if inner == "\}" {
                    closed = true
                    cursor = cursor + 1
                    break
                }
                if inner == "\{" {
                    break
                }
                slot_text = slot_text ++ inner
                cursor = cursor + 1
            }
            if closed && slot_text.length() > 0 {
                let slot: i32 = diagnostic_parse_slot_index(slot_text)
                if slot >= 0 {
                    let slot_index: usize = slot as usize
                    if slot_index < arguments.length() {
                        out = out ++ arguments⁅slot_index⁆.value
                        index = cursor
                        continue
                    }
                }
            }
        }
        out = out ++ ch
        index = index + 1
    }
    return out
}

micro format_valkyrie_diagnostic_localized(
    diagnostic: ValkyrieDiagnostic,
    entries: [DiagnosticMessageEntry],
    language: utf8
) -> utf8 {
    let template: utf8 = find_diagnostic_template(entries, diagnostic.owner, diagnostic.code, language)
    let path_text: utf8 = if diagnostic.path.length() > 0 { diagnostic.path } else { "<source>" }
    let rendered: utf8 = if template.length() > 0 {
        apply_diagnostic_template(template, diagnostic.arguments)
    }
    else if diagnostic.message.length() > 0 {
        diagnostic.message
    }
    else {
        format_diagnostic_arguments(diagnostic.arguments)
    }
    let suffix: utf8 = " [" ++ diagnostic.owner ++ "/" ++ diagnostic.code ++ "]"
        ++ if diagnostic.arguments.length() > 0 && template.length() == 0 {
            " (" ++ format_diagnostic_arguments(diagnostic.arguments) ++ ")"
        }
        else {
            ""
        }
    return path_text
        ++ ":" ++ "{diagnostic.line}"
        ++ ":" ++ "{diagnostic.column}"
        ++ ": " ++ rendered
        ++ suffix
}

