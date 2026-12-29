namespace std.data.text.markdown;

using std.collection.{ArrayList};
using std.data::{DataOutcome, data_outcome_partial, data_outcome_of};
using std.data.text.{DataToken, LexScanner, TextSource, TokenStream, lex_scanner, token_stream};
using std.diagnostic::{Diagnostic, new_span};
using std.types.{Option, Some, None};

# Markdown 词法分析：`TextSource` 快照 -> `TokenStream<MarkdownTokenKind>`。
# 只认词法：同类连续字符合并为一个 token，每个字符恰好属于一个 token（无损）。
# 未闭合配对、结构语义一律留给 parser；本层不做任何语义判断。
#
# 错误容许：非法码位产出 `Illegal` token（span 保留原字节）并继续扫描，
# 同时登记 `markdown.lex.illegal_code_point`（Warning）诊断；
# 不停在第一个非法单元，也不静默吞掉它。
# 扫描经公共 `LexScanner` 游标；词素原文按 span 从快照切回，不另存第二份文本表。

micro is_space_char(ch: char) -> bool {
    return ch == ' ' || ch == '\t'
}

micro is_run_marker_char(ch: char) -> bool {
    return match ch {
        case '#': true
        case '`': true
        case '~': true
        case '*': true
        case '_': true
        case '=': true
        else: false
    }
}

micro run_marker_kind(ch: char) -> MarkdownTokenKind {
    return match ch {
        case '#': Hash
        case '`': Backtick
        case '~': Tilde
        case '*': Asterisk
        case '_': Underscore
        else: Equals
    }
}

micro is_punctuation_char(ch: char) -> bool {
    return match ch {
        case '[': true
        case ']': true
        case '(': true
        case ')': true
        case '<': true
        case '>': true
        case '-': true
        case '+': true
        case '|': true
        case ':': true
        else: false
    }
}

micro punctuation_kind(ch: char) -> MarkdownTokenKind {
    return match ch {
        case '[': BracketOpen
        case ']': BracketClose
        case '(': ParenOpen
        case ')': ParenClose
        case '<': AngleOpen
        case '>': AngleClose
        case '-': Minus
        case '+': Plus
        case '|': Pipe
        else: Colon
    }
}

micro is_text_char(ch: char) -> bool {
    # 控制字符不是文本：用字符序直接比较，不把码位转成数值。
    if ch < ' ' {
        return false
    }
    if is_space_char(ch) {
        return false
    }
    if is_run_marker_char(ch) {
        return false
    }
    if is_punctuation_char(ch) {
        return false
    }
    return true
}

micro markdown_is_trivia(token: DataToken<MarkdownTokenKind>) -> bool {
    return false
}

micro markdown_emit(tokens: ArrayList<DataToken<MarkdownTokenKind>>, kind: MarkdownTokenKind, start: usize, stop: usize) -> unit {
    tokens.push(DataToken {
        kind: kind,
        span: new_span(start, stop)
    })
}

# 顺序扫描主循环：游标预读当前码点，按 run 向前并吞；`\r\n` 合并为一个 Newline。
micro markdown_lex(source: TextSource) -> DataOutcome<TokenStream<MarkdownTokenKind>> {
    let mut tokens: ArrayList<DataToken<MarkdownTokenKind>> = ArrayList::new(0)
    let mut diagnostics: ArrayList<Diagnostic> = ArrayList::new(0)
    let mut scanner: LexScanner<unit> = lex_scanner(source, ())
    let mut running: bool = true

    while running {
        match scanner.peek() {
            case Some(ch):
                let start: usize = scanner.position()
                if ch == '\r' || ch == '\n' {
                    match scanner.advance() {
                        case Some(first):
                            if first == '\r' {
                                match scanner.peek() {
                                    case Some(next):
                                        if next == '\n' {
                                            scanner.advance()
                                        }
                                    case None:
                                        ()
                                }
                            }
                        case None:
                            ()
                    }
                    markdown_emit(tokens, Newline, start, scanner.position())
                }
                else if is_space_char(ch) {
                    scanner.scan_while(is_space_char)
                    markdown_emit(tokens, Whitespace, start, scanner.position())
                }
                else if is_run_marker_char(ch) {
                    let marker: MarkdownTokenKind = run_marker_kind(ch)
                    let mut running_run: bool = true
                    while running_run {
                        match scanner.peek() {
                            case Some(next):
                                if next == ch {
                                    scanner.advance()
                                }
                                else:
                                    running_run = false
                            case None:
                                running_run = false
                        }
                    }
                    markdown_emit(tokens, marker, start, scanner.position())
                }
                else if is_punctuation_char(ch) {
                    scanner.advance()
                    markdown_emit(tokens, punctuation_kind(ch), start, scanner.position())
                }
                else if ch < ' ' {
                    scanner.advance()
                    markdown_emit(tokens, Illegal, start, scanner.position())
                    diagnostics.push(markdown_diagnostic(LexIllegalCodePoint, new_span(start, scanner.position())))
                }
                else {
                    scanner.scan_while(is_text_char)
                    markdown_emit(tokens, Text, start, scanner.position())
                }
            case None:
                running = false
        }
    }

    if diagnostics.length() > 0 {
        return data_outcome_partial(token_stream(tokens.to_array(), markdown_is_trivia), diagnostics.to_array())
    }
    return data_outcome_of(token_stream(tokens.to_array(), markdown_is_trivia))
}
