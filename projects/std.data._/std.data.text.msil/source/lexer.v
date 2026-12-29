namespace std.data.text.msil;

using std.collection.{ArrayList};
using std.data::{DataOutcome, data_outcome_of, data_outcome_partial};
using std.data.text::{
    TextSource, LexScanner, DataToken, TokenStream, token_stream, lex_scanner
};
using std.diagnostic.{Diagnostic, new_span};
using std.text::{utf8};
using std.types.{Option, Some, None};

micro msil_is_space(ch: char) -> bool {
    return ch == ' ' || ch == '\t' || ch == '\r' || ch == '\n'
}

micro msil_is_digit(ch: char) -> bool {
    return ch >= '0' && ch <= '9'
}

micro msil_is_letter(ch: char) -> bool {
    return (ch >= 'a' && ch <= 'z') || (ch >= 'A' && ch <= 'Z')
}

micro msil_is_letter_or_digit(ch: char) -> bool {
    return msil_is_letter(ch) || msil_is_digit(ch)
}

micro msil_is_punctuation_char(ch: char) -> bool {
    return ch == '{' || ch == '}' || ch == '(' || ch == ')' || ch == ';' || ch == ':'
        || ch == ',' || ch == '[' || ch == ']' || ch == '='
}

micro msil_emit(tokens: ArrayList<DataToken<MsilTokenKind>>, kind: MsilTokenKind, start: usize, stop: usize) -> unit {
    tokens.push(DataToken {
        kind: kind,
        span: new_span(start, stop)
    })
}

micro msil_is_trivia_token(token: DataToken<MsilTokenKind>) -> bool {
    return msil_kind_is_trivia(token.kind)
}

# 词法段：`TextSource` 快照 -> `TokenStream<MsilTokenKind>`。
# 空白与注释进 trivia 通道；词素原文按 span 从快照切回，不另存第二份文本表。
micro lex_msil(source: TextSource) -> DataOutcome<TokenStream<MsilTokenKind>> {
    let mut tokens: ArrayList<DataToken<MsilTokenKind>> = ArrayList::new(0)
    let mut diagnostics: ArrayList<Diagnostic> = ArrayList::new(0)
    let mut scanner: LexScanner<unit> = lex_scanner(source, ())

    while !scanner.at_end() {
        let start: usize = scanner.position()
        match scanner.peek() {
            case Some(ch):
                if msil_is_space(ch) {
                    scanner.scan_space(msil_is_space)
                    msil_emit(tokens, Space, start, scanner.position())
                    continue
                }

                # 行注释 `//`。
                if ch == '/' && scanner.lookahead(1) == Some('/') {
                    match scanner.scan_line_comment("//") {
                        case Some(span):
                            msil_emit(tokens, Comment, span.start, span.end)
                        case None:
                            ()
                    }
                    continue
                }

                # 块注释 `/* ... */`。
                if ch == '/' && scanner.lookahead(1) == Some('*') {
                    match scanner.scan_delimited("/*", "*/") {
                        case Some(span):
                            msil_emit(tokens, Comment, span.start, span.end)
                        case None:
                            diagnostics.push(new_msil_diagnostic("块注释缺少结束符 */", start, source.byte_length))
                            scanner.scan_while(msil_is_letter_or_digit)
                            msil_emit(tokens, Comment, start, scanner.position())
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
                        diagnostics.push(new_msil_diagnostic("字符串缺少结束引号", start, source.byte_length))
                    }
                    msil_emit(tokens, String, start, scanner.position())
                    continue
                }

                if ch == '.' {
                    scanner.advance()
                    scanner.scan_while(msil_directive_part)
                    let spelling: utf8 = scanner.slice(start, scanner.position())
                    if is_msil_directive(spelling) {
                        msil_emit(tokens, Directive, start, scanner.position())
                    } else {
                        msil_emit(tokens, Opcode, start, scanner.position())
                    }
                    continue
                }

                if msil_is_punctuation_char(ch) {
                    scanner.advance()
                    msil_emit(tokens, Punctuation, start, scanner.position())
                    continue
                }

                if msil_is_digit(ch) || ch == '-' {
                    scanner.advance()
                    scanner.scan_while(msil_number_part)
                    msil_emit(tokens, Number, start, scanner.position())
                    continue
                }

                if msil_identifier_start(ch) {
                    scanner.scan_identifier(msil_identifier_start, msil_identifier_part)
                    let spelling: utf8 = scanner.slice(start, scanner.position())
                    if spelling.byte_length() >= 4 && spelling.byte_at(0) == 'I' as u8 && spelling.byte_at(1) == 'L' as u8 && spelling.byte_at(2) == '_' as u8 {
                        msil_emit(tokens, IllLabel, start, scanner.position())
                    } else if is_msil_type_ref(spelling) {
                        msil_emit(tokens, TypeReference, start, scanner.position())
                    } else if is_msil_modifier_text(spelling) {
                        msil_emit(tokens, Identifier, start, scanner.position())
                    } else if is_msil_opcode(spelling) {
                        msil_emit(tokens, Opcode, start, scanner.position())
                    } else if is_msil_keyword(spelling) {
                        msil_emit(tokens, Keyword, start, scanner.position())
                    } else {
                        msil_emit(tokens, Identifier, start, scanner.position())
                    }
                    continue
                }

                diagnostics.push(new_msil_diagnostic("存在无法识别的 MSIL 字符", start, start + 1))
                scanner.advance()
            case None:
                ()
        }
    }

    let stream: TokenStream<MsilTokenKind> = token_stream(tokens.to_array(), msil_is_trivia_token)
    if diagnostics.length() > 0 {
        return data_outcome_partial(stream, diagnostics.to_array())
    }
    return data_outcome_of(stream)
}

private micro msil_directive_part(ch: char) -> bool {
    return msil_is_letter_or_digit(ch) || ch == '.' || ch == '_'
}

private micro msil_number_part(ch: char) -> bool {
    return msil_is_digit(ch) || ch == 'x' || ch == '-'
        || (ch >= 'a' && ch <= 'f') || (ch >= 'A' && ch <= 'F')
}

private micro msil_identifier_start(ch: char) -> bool {
    return msil_is_letter(ch) || ch == '_' || ch == '$' || ch == '<' || ch == '>'
}

private micro msil_identifier_part(ch: char) -> bool {
    return msil_is_letter_or_digit(ch) || ch == '_' || ch == '$' || ch == '<'
        || ch == '>' || ch == '.' || ch == '`'
}
