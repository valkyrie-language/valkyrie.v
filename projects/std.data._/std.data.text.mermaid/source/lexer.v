namespace std.data.text.mermaid;

using std.collection.{ArrayList};
using std.data::{DataOutcome, data_outcome_partial, data_outcome_of};
using std.data.text.{DataToken, LexScanner, TextSource, TokenStream, lex_scanner, token_stream};
using std.diagnostic.{Diagnostic, new_span};
using std.types.{Option, Some, None};

# 词法段：`TextSource` 快照 -> `TokenStream<MermaidTokenKind>`。`\r\n` 合并为单个 `Newline`。
# `-` 系：`-->` 为 `Arrow`，`->>` 为 `SeqArrow`；`<-->` 为 `BiArrow`；
# 其余 `-`/`>`/`<` 形态产 `Illegal` 并登记诊断后继续。
# 扫描经公共 `LexScanner`；词素原文按 span 从快照切回，不另存第二份文本表。

micro mermaid_is_text_char(ch: char) -> bool {
    if ch == ' ' || ch == '\t' || ch == '\n' || ch == '\r' {
        return false
    }
    if ch == '-' || ch == '>' || ch == '<' || ch == '|' || ch == '[' || ch == ']' || ch == ':' || ch == '%' || ch == '(' || ch == ')' || ch == '\{' || ch == '\}' {
        return false
    }
    return true
}

micro mermaid_is_trivia(token: DataToken<MermaidTokenKind>) -> bool {
    return false
}

micro mermaid_emit(tokens: ArrayList<DataToken<MermaidTokenKind>>, kind: MermaidTokenKind, start: usize, stop: usize) -> unit {
    tokens.push(DataToken {
        kind: kind,
        span: new_span(start, stop)
    })
}

micro mermaid_lex(source: TextSource) -> DataOutcome<TokenStream<MermaidTokenKind>> {
    let mut tokens: ArrayList<DataToken<MermaidTokenKind>> = ArrayList::new(0)
    let mut diagnostics: ArrayList<Diagnostic> = ArrayList::new(0)
    let mut scanner: LexScanner<unit> = lex_scanner(source, ())
    let mut running: bool = true

    while running {
        match scanner.peek() {
            case Some(ch):
                let start: usize = scanner.position()
                if ch == '\n' || ch == '\r' {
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
                    mermaid_emit(tokens, Newline, start, scanner.position())
                }
                else if ch == ' ' || ch == '\t' {
                    while scanner.peek() == Some(' ') || scanner.peek() == Some('\t') {
                        scanner.advance()
                    }
                    mermaid_emit(tokens, Space, start, scanner.position())
                }
                else if ch == '<' {
                    scanner.advance()
                    let mut saw_dash: bool = false
                    match scanner.peek() {
                        case Some(a):
                            if a == '-' {
                                saw_dash = true
                                scanner.advance()
                            }
                        case None:
                            ()
                    }
                    if saw_dash {
                        match scanner.peek() {
                            case Some(b):
                                if b == '-' {
                                    scanner.advance()
                                    match scanner.peek() {
                                        case Some(c):
                                            if c == '-' {
                                                scanner.advance()
                                                match scanner.peek() {
                                                    case Some(d):
                                                        if d == '>' {
                                                            scanner.advance()
                                                            mermaid_emit(tokens, BiArrow, start, scanner.position())
                                                        }
                                                        else:
                                                            mermaid_emit(tokens, Illegal, start, scanner.position())
                                                            diagnostics.push(mermaid_diagnostic(LexMalformedArrowMissingHead, new_span(start, scanner.position())))
                                                    case None:
                                                        mermaid_emit(tokens, Illegal, start, scanner.position())
                                                        diagnostics.push(mermaid_diagnostic(LexMalformedArrowMissingHead, new_span(start, scanner.position())))
                                                }
                                            }
                                            else:
                                                mermaid_emit(tokens, Illegal, start, scanner.position())
                                                diagnostics.push(mermaid_diagnostic(LexMalformedArrowMissingBody, new_span(start, scanner.position())))
                                        case None:
                                            mermaid_emit(tokens, Illegal, start, scanner.position())
                                            diagnostics.push(mermaid_diagnostic(LexMalformedArrowMissingBody, new_span(start, scanner.position())))
                                    }
                                }
                                else:
                                    mermaid_emit(tokens, Illegal, start, scanner.position())
                                    diagnostics.push(mermaid_diagnostic(LexLoneAngleBracket, new_span(start, scanner.position())))
                            case None:
                                mermaid_emit(tokens, Illegal, start, scanner.position())
                                diagnostics.push(mermaid_diagnostic(LexLoneAngleBracket, new_span(start, scanner.position())))
                        }
                    }
                }
                else if ch == '-' {
                    scanner.advance()
                    match scanner.peek() {
                        case Some(a):
                            if a == '-' {
                                scanner.advance()
                                match scanner.peek() {
                                    case Some(b):
                                        if b == '>' {
                                            scanner.advance()
                                            mermaid_emit(tokens, Arrow, start, scanner.position())
                                        }
                                        else:
                                            mermaid_emit(tokens, Illegal, start, scanner.position())
                                            diagnostics.push(mermaid_diagnostic(LexMalformedArrowDashRunWithoutHead, new_span(start, scanner.position())))
                                    case None:
                                        mermaid_emit(tokens, Illegal, start, scanner.position())
                                        diagnostics.push(mermaid_diagnostic(LexMalformedArrowDashRunWithoutHead, new_span(start, scanner.position())))
                                }
                            }
                            else if a == '>' {
                                scanner.advance()
                                match scanner.peek() {
                                    case Some(b):
                                        if b == '>' {
                                            scanner.advance()
                                            mermaid_emit(tokens, SeqArrow, start, scanner.position())
                                        }
                                        else:
                                            mermaid_emit(tokens, Illegal, start, scanner.position())
                                            diagnostics.push(mermaid_diagnostic(LexMalformedArrowSequenceWithoutSecondHead, new_span(start, scanner.position())))
                                    case None:
                                        mermaid_emit(tokens, Illegal, start, scanner.position())
                                        diagnostics.push(mermaid_diagnostic(LexMalformedArrowSequenceWithoutSecondHead, new_span(start, scanner.position())))
                                }
                            }
                            else:
                                mermaid_emit(tokens, Illegal, start, scanner.position())
                                diagnostics.push(mermaid_diagnostic(LexLoneDashOutsideArrow, new_span(start, scanner.position())))
                        case None:
                            mermaid_emit(tokens, Illegal, start, scanner.position())
                            diagnostics.push(mermaid_diagnostic(LexLoneDashOutsideArrow, new_span(start, scanner.position())))
                    }
                }
                else if ch == '>' {
                    scanner.advance()
                    mermaid_emit(tokens, Illegal, start, scanner.position())
                    diagnostics.push(mermaid_diagnostic(LexLoneArrowHead, new_span(start, scanner.position())))
                }
                else if ch == '|' {
                    scanner.advance()
                    mermaid_emit(tokens, Pipe, start, scanner.position())
                }
                else if ch == '[' {
                    scanner.advance()
                    mermaid_emit(tokens, LBracket, start, scanner.position())
                }
                else if ch == ']' {
                    scanner.advance()
                    mermaid_emit(tokens, RBracket, start, scanner.position())
                }
                else if ch == '(' {
                    scanner.advance()
                    mermaid_emit(tokens, LParen, start, scanner.position())
                }
                else if ch == ')' {
                    scanner.advance()
                    mermaid_emit(tokens, RParen, start, scanner.position())
                }
                else if ch == '\{' {
                    scanner.advance()
                    mermaid_emit(tokens, LBrace, start, scanner.position())
                }
                else if ch == '\}' {
                    scanner.advance()
                    mermaid_emit(tokens, RBrace, start, scanner.position())
                }
                else if ch == ':' {
                    scanner.advance()
                    mermaid_emit(tokens, Colon, start, scanner.position())
                }
                else if ch == '%' {
                    scanner.advance()
                    mermaid_emit(tokens, Percent, start, scanner.position())
                }
                else {
                    let mut running_text: bool = true
                    while running_text {
                        match scanner.peek() {
                            case Some(next):
                                if mermaid_is_text_char(next) {
                                    scanner.advance()
                                }
                                else:
                                    running_text = false
                            case None:
                                running_text = false
                        }
                    }
                    mermaid_emit(tokens, Text, start, scanner.position())
                }
            case None:
                running = false
        }
    }

    if diagnostics.length() > 0 {
        return data_outcome_partial(token_stream(tokens.to_array(), mermaid_is_trivia), diagnostics.to_array())
    }
    return data_outcome_of(token_stream(tokens.to_array(), mermaid_is_trivia))
}
