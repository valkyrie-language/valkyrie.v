namespace std.data.text.von;

using std.data.text.von;

using std.collection.{ArrayList};
using std.data.text.{DataToken, LexScanner, TextSource, TokenStream, lex_scanner, token_stream};
using std.diagnostic.{new_span};
using std.types.{Option, Some, None};

# ── 词法合同 ────────────────────────────────────────────────────
# 扫描状态全部经公共 `LexScanner`；本包只定义 VON 规则谓词。
# token 形态统一为 `DataToken<VonTokenKind>`，只存 kind 与 span；词素原文按 span
# 从绑定源快照切回，字符串转义在取值段解码，不在词法层另存第二份文本表。
# 空白与 `#` 注释是 trivia，不进语法通道；流仍保留完整有序序列。

micro is_von_whitespace(ch: char) -> bool {
    return ch == ' ' || ch == '\t' || ch == '\r' || ch == '\n'
}

micro is_von_digit(ch: char) -> bool {
    return ch >= '0' && ch <= '9'
}

micro is_von_identifier_start(ch: char) -> bool {
    return (ch >= 'a' && ch <= 'z')
        || (ch >= 'A' && ch <= 'Z')
        || ch == '_'
}

micro is_von_identifier_continue(ch: char) -> bool {
    return is_von_identifier_start(ch)
        || is_von_digit(ch)
        || ch == '.'
        || ch == '-'
}

micro von_emit(mut tokens: ArrayList<DataToken<VonTokenKind>>, kind: VonTokenKind, start: usize, stop: usize) -> unit {
    tokens.push(DataToken {
        kind: kind,
        span: new_span(start, stop)
    })
}

micro von_is_trivia(token: DataToken<VonTokenKind>) -> bool {
    return false
}

# 扫描字符串字面量（含开闭引号）；缺结束引号或转义缺后续字符时报告失败。
# 词素文本不在此解码，解析段按 span 从源切回并解码转义。
micro von_lex_string(mut scanner: LexScanner<unit>, mut tokens: ArrayList<DataToken<VonTokenKind>>, start: usize) -> VonParseResult<unit> {
    match scanner.advance() {
        case Some(_):
            ()
        case None:
            return von_fail(new_von_diagnostic("字符串缺少结束引号", start, start))
    }
    let mut running: bool = true
    while running {
        match scanner.peek() {
            case Some(ch):
                if ch == '''"''' {
                    match scanner.advance() {
                        case Some(_):
                            ()
                        case None:
                            ()
                        }
                    von_emit(tokens, StringLiteral, start, scanner.position())
                    return von_fine(())
                }
                if ch == '\\' {
                    match scanner.advance() {
                        case Some(_):
                            ()
                        case None:
                            return von_fail(new_von_diagnostic("字符串转义缺少后续字符", start, scanner.position()))
                        }
                }
                match scanner.advance() {
                    case Some(_):
                        ()
                    case None:
                        ()
                    }
            case None:
                return von_fail(new_von_diagnostic("字符串缺少结束引号", start, scanner.position()))
            }
    }
    return von_fine(())
}

micro von_after_offset(position: usize) -> usize {
    return position + 1
}

micro lex_von(source: TextSource) -> VonParseResult<TokenStream<VonTokenKind>> {
    let mut tokens: ArrayList<DataToken<VonTokenKind>> = ArrayList::new(0)
    let mut scanner: LexScanner<unit> = lex_scanner(source, ())
    let mut running: bool = true

    while running {
        match scanner.peek() {
            case Some(ch):
                let start: usize = scanner.position()
                if is_von_whitespace(ch) {
                    scanner.scan_while(is_von_whitespace)
                }
                else if ch == '#' {
                    scanner.advance()
                    while !scanner.at_end() {
                        match scanner.peek() {
                            case Some(next):
                                if next == '\n' {
                                    break
                                }
                                else {
                                    scanner.advance()
                                }
                            case None:
                                ()
                        }
                    }
                }
                else if ch == '\{' {
                    scanner.advance()
                    von_emit(tokens, LeftBrace, start, scanner.position())
                }
                else if ch == '\}' {
                    scanner.advance()
                    von_emit(tokens, RightBrace, start, scanner.position())
                }
                else if ch == '[' {
                    scanner.advance()
                    von_emit(tokens, LeftBracket, start, scanner.position())
                }
                else if ch == ']' {
                    scanner.advance()
                    von_emit(tokens, RightBracket, start, scanner.position())
                }
                else if ch == ':' {
                    scanner.advance()
                    von_emit(tokens, Colon, start, scanner.position())
                }
                else if ch == ',' {
                    scanner.advance()
                    von_emit(tokens, Comma, start, scanner.position())
                }
                else if ch == '''"''' {
                    match von_lex_string(scanner, tokens, start) {
                        case Fine(_):
                            ()
                        case Fail(error):
                            return von_fail(error)
                    }
                }
                else if is_von_digit(ch) || ch == '-' {
                    scanner.advance()
                    while !scanner.at_end() {
                        match scanner.peek() {
                            case Some(next):
                                if is_von_digit(next) || next == '-' || next == '.' {
                                    scanner.advance()
                                }
                                else {
                                    break
                                }
                            case None:
                                ()
                        }
                    }
                    von_emit(tokens, NumberLiteral, start, scanner.position())
                }
                else if is_von_identifier_start(ch) {
                    scanner.advance()
                    while !scanner.at_end() {
                        match scanner.peek() {
                            case Some(next):
                                if is_von_identifier_continue(next) {
                                    scanner.advance()
                                }
                                else {
                                    break
                                }
                            case None:
                                ()
                        }
                    }
                    let spelling: utf8 = scanner.slice(start, scanner.position())
                    if spelling == "true" || spelling == "false" {
                        von_emit(tokens, BooleanLiteral, start, scanner.position())
                    }
                    else {
                        von_emit(tokens, Identifier, start, scanner.position())
                    }
                }
                else {
                    return von_fail(new_von_diagnostic("存在无法识别的 VON 字符", scanner.position(), von_after_offset(scanner.position())))
                }
            case None:
                running = false
        }
    }

    von_emit(tokens, EndOfFile, scanner.position(), scanner.position())
    return von_fine(token_stream(tokens.to_array(), von_is_trivia))
}
