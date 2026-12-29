namespace std.data.text.von;

using std.diagnostic::{Diagnostic, new_span};
using std.types::{Option, Some, None};

# 诊断类型收敛到 `std.diagnostic::Diagnostic`（统一合同，不再各自定义）。
# 局部 span 已删除：位置一律走 `std.diagnostic::Span`，绑定在不可变源快照上。

[tag(VonParseResultKind)]
unite VonParseResult<T> {
    [tag(0)]
    [constructor]
    Fine { value: T }
    [tag(1)]
    [constructor]
    Fail { error: Diagnostic }
}

micro von_fine<T>(value: T) -> VonParseResult<T> {
    let parsed: VonParseResult<T> = Fine { value: value }
    return parsed
}

micro von_fail<T>(error: Diagnostic) -> VonParseResult<T> {
    let parsed: VonParseResult<T> = Fail { error: error }
    return parsed
}

micro new_von_diagnostic(message: utf8, start: usize, stop: usize) -> Diagnostic {
    return von_diagnostic(VonDefect { detail: message }, new_span(start, stop))
}

micro von_parse_take_fail<T>(parsed: VonParseResult<T>) -> Option<Diagnostic> {
    match parsed {
        case Fail(error):
            return Some(error)
        else:
            return None
    }
}

micro von_parse_take_fine<T>(parsed: VonParseResult<T>) -> Option<T> {
    match parsed {
        case Fine(value):
            return Some(value)
        else:
            return None
    }
}
