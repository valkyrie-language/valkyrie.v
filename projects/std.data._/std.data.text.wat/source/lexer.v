namespace std.data.text.wat;

using std.collection.{ArrayList};
using std.data::{DataOutcome, data_outcome_of, data_outcome_partial};
using std.data.text::{
    TextSource, LexScanner, DataToken, TokenStream, token_stream, lex_scanner
};
using std.diagnostic.{Diagnostic, new_span};
using std.text.{utf8};
using std.types.{Option, Some, None};

micro wat_is_space(ch: char) -> bool {
    return ch == ' ' || ch == '\t' || ch == '\r' || ch == '\n'
}

micro wat_is_digit(ch: char) -> bool {
    return ch >= '0' && ch <= '9'
}

micro wat_is_letter(ch: char) -> bool {
    return (ch >= 'a' && ch <= 'z') || (ch >= 'A' && ch <= 'Z')
}

micro wat_is_letter_or_digit(ch: char) -> bool {
    return wat_is_letter(ch) || wat_is_digit(ch)
}

micro wat_emit(tokens: ArrayList<DataToken<WatTokenKind>>, kind: WatTokenKind, start: usize, stop: usize) -> unit {
    tokens.push(DataToken {
        kind: kind,
        span: new_span(start, stop)
    })
}

micro wat_is_trivia_token(token: DataToken<WatTokenKind>) -> bool {
    return wat_kind_is_trivia(token.kind)
}

# 词法段：`TextSource` 快照 -> `TokenStream<WatTokenKind>`。
# 空白与注释进 trivia 通道；词素原文按 span 从快照切回，不另存第二份文本表。
micro lex_wat(source: TextSource) -> DataOutcome<TokenStream<WatTokenKind>> {
    let mut tokens: ArrayList<DataToken<WatTokenKind>> = ArrayList::new(0)
    let mut diagnostics: ArrayList<Diagnostic> = ArrayList::new(0)
    let mut scanner: LexScanner<unit> = lex_scanner(source, ())

    while !scanner.at_end() {
        let start: usize = scanner.position()
        match scanner.peek() {
            case Some(ch):
                if wat_is_space(ch) {
                    scanner.scan_space(wat_is_space)
                    wat_emit(tokens, Space, start, scanner.position())
                    continue
                }

                # 行注释 `;;`。
                if ch == ';' && scanner.lookahead(1) == Some(';') {
                    match scanner.scan_line_comment(";;") {
                        case Some(span):
                            wat_emit(tokens, Comment, span.start, span.end)
                        case None:
                            ()
                    }
                    continue
                }

                # 块注释 `(; ... ;)`。
                if ch == '(' && scanner.lookahead(1) == Some(';') {
                    match scanner.scan_delimited("(;", ";)") {
                        case Some(span):
                            wat_emit(tokens, Comment, span.start, span.end)
                        case None:
                            diagnostics.push(new_wat_diagnostic("块注释缺少结束符 ;)", start, source.byte_length))
                            scanner.scan_while(wat_is_letter_or_digit)
                            wat_emit(tokens, Comment, start, scanner.position())
                    }
                    continue
                }

                if ch == '(' || ch == ')' {
                    scanner.advance()
                    wat_emit(tokens, Punctuation, start, scanner.position())
                    continue
                }

                if ch == '$' {
                    scanner.advance()
                    scanner.scan_while(wat_identifier_part)
                    wat_emit(tokens, Identifier, start, scanner.position())
                    continue
                }

                if ch == '"' {
                    scanner.advance()
                    let mut terminated: bool = false
                    while !scanner.at_end() {
                        match scanner.peek() {
                            case Some(inside):
                                if inside == '\\' {
                                    scanner.advance()
                                    scanner.advance()
                                } else if inside == '"' {
                                    scanner.advance()
                                    terminated = true
                                    break
                                } else {
                                    scanner.advance()
                                }
                            case None:
                                ()
                        }
                    }
                    if !terminated {
                        diagnostics.push(new_wat_diagnostic("字符串缺少结束引号", start, source.byte_length))
                    }
                    wat_emit(tokens, String, start, scanner.position())
                    continue
                }

                if wat_is_digit(ch) || ch == '-' {
                    scanner.advance()
                    scanner.scan_while(wat_number_part)
                    wat_emit(tokens, Number, start, scanner.position())
                    continue
                }

                if wat_is_letter(ch) || ch == '_' {
                    scanner.scan_identifier(wat_is_identifier_start, wat_identifier_part)
                    let spelling: utf8 = scanner.slice(start, scanner.position())
                    if is_wat_keyword(spelling) {
                        wat_emit(tokens, Keyword, start, scanner.position())
                    } else if is_wat_value_type(spelling) {
                        wat_emit(tokens, Identifier, start, scanner.position())
                    } else if is_wat_plain_opcode(spelling) || is_wat_dotted_opcode(spelling) {
                        wat_emit(tokens, Opcode, start, scanner.position())
                    } else {
                        wat_emit(tokens, Identifier, start, scanner.position())
                    }
                    continue
                }

                diagnostics.push(new_wat_diagnostic("存在无法识别的 WAT 字符", start, start + 1))
                scanner.advance()
            case None:
                ()
        }
    }

    let stream: TokenStream<WatTokenKind> = token_stream(tokens.to_array(), wat_is_trivia_token)
    if diagnostics.length() > 0 {
        return data_outcome_partial(stream, diagnostics.to_array())
    }
    return data_outcome_of(stream)
}

private micro wat_is_identifier_start(ch: char) -> bool {
    return wat_is_letter(ch) || ch == '_'
}

private micro wat_identifier_part(ch: char) -> bool {
    return wat_is_letter_or_digit(ch) || ch == '_' || ch == '.' || ch == '-' || ch == '>' || ch == '<'
}

private micro wat_number_part(ch: char) -> bool {
    return wat_is_digit(ch) || ch == '.' || ch == 'x' || ch == 'e' || ch == 'E'
        || ch == '+' || ch == '-' || ch == 'p' || ch == 'P'
        || (ch >= 'a' && ch <= 'f') || (ch >= 'A' && ch <= 'F')
}
