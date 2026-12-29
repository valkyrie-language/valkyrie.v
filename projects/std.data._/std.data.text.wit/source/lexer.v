namespace std.data.text.wit;

using std.collection.{ArrayList};
using std.data::{DataOutcome, data_outcome_of, data_outcome_partial};
using std.data.text::{
    TextSource, LexScanner, DataToken, new_data_token, TokenStream, token_stream,
    lex_scanner
};
using std.diagnostic.{Diagnostic, new_span};
using std.text.{utf8};
using std.types.{Option, Some, None};

micro wit_is_space(ch: char) -> bool {
    return ch == ' ' || ch == '\t' || ch == '\r' || ch == '\n'
}

micro wit_is_digit(ch: char) -> bool {
    return ch >= '0' && ch <= '9'
}

micro wit_is_letter(ch: char) -> bool {
    return (ch >= 'a' && ch <= 'z') || (ch >= 'A' && ch <= 'Z')
}

micro wit_is_identifier_part(ch: char) -> bool {
    return wit_is_letter(ch) || wit_is_digit(ch) || ch == '-' || ch == '_' || ch == '/'
}

micro wit_is_letter_or_digit(ch: char) -> bool {
    return wit_is_letter(ch) || wit_is_digit(ch)
}

micro wit_is_punctuation_char(ch: char) -> bool {
    return ch == '{' || ch == '}' || ch == '(' || ch == ')' || ch == ';'
        || ch == ',' || ch == ':' || ch == '=' || ch == '<' || ch == '>'
        || ch == '*'
}

micro wit_emit(tokens: ArrayList<DataToken<WitTokenKind>>, kind: WitTokenKind, start: usize, stop: usize) -> unit {
    tokens.push(DataToken {
        kind: kind,
        span: new_span(start, stop)
    })
}

micro wit_is_trivia_token(token: DataToken<WitTokenKind>) -> bool {
    return wit_kind_is_trivia(token.kind)
}

# 词法段：`TextSource` 快照 -> `TokenStream<WitTokenKind>`。
# 空白与注释进 trivia 通道；词素原文按 span 从快照切回，不另存第二份文本表。
micro lex_wit(source: TextSource) -> DataOutcome<TokenStream<WitTokenKind>> {
    let mut tokens: ArrayList<DataToken<WitTokenKind>> = ArrayList::new(0)
    let mut diagnostics: ArrayList<Diagnostic> = ArrayList::new(0)
    let mut scanner: LexScanner<unit> = lex_scanner(source, ())

    while !scanner.at_end() {
        let start: usize = scanner.position()
        match scanner.peek() {
            case Some(ch):
                if wit_is_space(ch) {
                    scanner.scan_space(wit_is_space)
                    wit_emit(tokens, Space, start, scanner.position())
                    continue
                }

                # 行注释 `//`。
                if ch == '/' && scanner.lookahead(1) == Some('/') {
                    match scanner.scan_line_comment("//") {
                        case Some(span):
                            wit_emit(tokens, Comment, span.start, span.end)
                        case None:
                            ()
                    }
                    continue
                }

                # 块注释 `/* ... */`。
                if ch == '/' && scanner.lookahead(1) == Some('*') {
                    match scanner.scan_delimited("/*", "*/") {
                        case Some(span):
                            wit_emit(tokens, Comment, span.start, span.end)
                        case None:
                            diagnostics.push(new_wit_diagnostic("块注释缺少结束符 */", start, source.byte_length))
                            scanner.scan_while(wit_is_letter_or_digit)
                            wit_emit(tokens, Comment, start, scanner.position())
                    }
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
                        diagnostics.push(new_wit_diagnostic("字符串缺少结束引号", start, source.byte_length))
                    }
                    wit_emit(tokens, String, start, scanner.position())
                    continue
                }

                if ch == '-' && scanner.lookahead(1) == Some('>') {
                    scanner.advance()
                    scanner.advance()
                    wit_emit(tokens, Punctuation, start, scanner.position())
                    continue
                }

                if ch == ':' && scanner.lookahead(1) == Some(':') {
                    scanner.advance()
                    scanner.advance()
                    wit_emit(tokens, Punctuation, start, scanner.position())
                    continue
                }

                if ch == '%' {
                    scanner.advance()
                    scanner.scan_while(wit_is_package_ref_part)
                    if scanner.position() == start + 1 {
                        diagnostics.push(new_wit_diagnostic("包引用缺少主体", start, scanner.position()))
                    }
                    wit_emit(tokens, PackageRef, start, scanner.position())
                    continue
                }

                if wit_is_punctuation_char(ch) {
                    scanner.advance()
                    wit_emit(tokens, Punctuation, start, scanner.position())
                    continue
                }

                if wit_is_digit(ch) {
                    scanner.scan_while(wit_is_digit)
                    scanner.scan_while(wit_is_number_part)
                    wit_emit(tokens, Number, start, scanner.position())
                    continue
                }

                if wit_is_letter(ch) || ch == '_' || ch == '-' {
                    scanner.scan_identifier(wit_is_identifier_start, wit_is_identifier_part)
                    let spelling: utf8 = scanner.slice(start, scanner.position())
                    if is_wit_keyword(spelling) {
                        wit_emit(tokens, Keyword, start, scanner.position())
                    } else if is_wit_type_name(spelling) {
                        wit_emit(tokens, TypeName, start, scanner.position())
                    } else {
                        wit_emit(tokens, Identifier, start, scanner.position())
                    }
                    continue
                }

                diagnostics.push(new_wit_diagnostic("存在无法识别的 WIT 字符", start, start + 1))
                scanner.advance()
            case None:
                ()
        }
    }

    let stream: TokenStream<WitTokenKind> = token_stream(tokens.to_array(), wit_is_trivia_token)
    if diagnostics.length() > 0 {
        return data_outcome_partial(stream, diagnostics.to_array())
    }
    return data_outcome_of(stream)
}

private micro wit_is_identifier_start(ch: char) -> bool {
    return wit_is_letter(ch) || ch == '_' || ch == '-'
}

private micro wit_is_number_part(ch: char) -> bool {
    return wit_is_digit(ch) || ch == '_'
}

private micro wit_is_package_ref_part(ch: char) -> bool {
    return wit_is_letter_or_digit(ch) || ch == '-' || ch == ':'
}
