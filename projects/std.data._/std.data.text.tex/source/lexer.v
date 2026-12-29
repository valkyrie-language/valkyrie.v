namespace std.data.text.tex;

using std.collection::{ArrayList, HashMap};
using std.data::{DataOutcome, data_outcome_of, data_outcome_partial};
using std.data.text::{DataToken, LexScanner, TextSource, TokenStream, lex_scanner, token_stream};
using std.diagnostic::{Diagnostic, new_span};
using std.types::{Option, Some, None};

# 词法段：`TextSource` 快照 -> `TokenStream<TexTokenKind>`。每字符恰好属于一个 token
# （无损）；`Space` 为 trivia。扫描经公共 `LexScanner`；词素原文按 span 从快照切回，
# 不另存第二份文本表。非子集字符产 `Illegal` token 并登记诊断。
# 本包面向非 V 格式消费者，不引用任何 Valkyrie 词类/包。

micro tex_is_letter(ch: char) -> bool {
    return (ch >= 'A' && ch <= 'Z') || (ch >= 'a' && ch <= 'z')
}

micro tex_is_digit(ch: char) -> bool {
    return ch >= '0' && ch <= '9'
}

micro tex_is_operator(ch: char) -> bool {
    return ch == '+' || ch == '-' || ch == '*' || ch == '/' || ch == '='
        || ch == '(' || ch == ')' || ch == '[' || ch == ']' || ch == '<' || ch == '>'
        || ch == ',' || ch == ';' || ch == ':' || ch == '!' || ch == '?' || ch == '|'
        || ch == '.' || ch == '\u0027'
}

# 结构命令名 -> token 类：表驱动（数据而非控制流）；未收录者归 `Command`。
micro tex_command_table() -> HashMap<utf8, TexTokenKind> {
    let mut table: HashMap<utf8, TexTokenKind> = HashMap::new(8)
    table.insert("frac", FracCommand)
    table.insert("sqrt", SqrtCommand)
    table.insert("begin", BeginCommand)
    table.insert("end", EndCommand)
    table.insert("sum", SumCommand)
    table.insert("left", LeftCommand)
    table.insert("right", RightCommand)
    return table
}

micro tex_is_trivia(token: DataToken<TexTokenKind>) -> bool {
    match token.kind {
        case Space:
            return true
        else:
            return false
    }
}

micro tex_emit(tokens: ArrayList<DataToken<TexTokenKind>>, kind: TexTokenKind, start: usize, stop: usize) -> unit {
    tokens.push(DataToken {
        kind: kind,
        span: new_span(start, stop)
    })
}

micro tex_command_kind(source: TextSource, start: usize, end: usize) -> TexTokenKind {
    let name: utf8 = source.text.byte_slice(start, end - start)
    return tex_command_table().get(name).unwrap_or(Command)
}

micro tex_lex(source: TextSource) -> DataOutcome<TokenStream<TexTokenKind>> {
    let mut tokens: ArrayList<DataToken<TexTokenKind>> = ArrayList::new(0)
    let mut diagnostics: ArrayList<Diagnostic> = ArrayList::new(0)
    let mut scanner: LexScanner<unit> = lex_scanner(source, ())
    let mut running: bool = true

    while running {
        match scanner.peek() {
            case Some(ch):
                let start: usize = scanner.position()
                if ch == ' ' || ch == '\t' || ch == '\n' || ch == '\r' {
                    while scanner.peek() == Some(' ') || scanner.peek() == Some('\t') || scanner.peek() == Some('\n') || scanner.peek() == Some('\r') {
                        scanner.advance()
                    }
                    tex_emit(tokens, Space, start, scanner.position())
                }
                else if ch == '\{' {
                    scanner.advance()
                    tex_emit(tokens, OpenBrace, start, scanner.position())
                }
                else if ch == '\}' {
                    scanner.advance()
                    tex_emit(tokens, CloseBrace, start, scanner.position())
                }
                else if ch == '^' {
                    scanner.advance()
                    tex_emit(tokens, Sup, start, scanner.position())
                }
                else if ch == '_' {
                    scanner.advance()
                    tex_emit(tokens, Sub, start, scanner.position())
                }
                else if ch == '\\' {
                    scanner.advance()
                    match scanner.peek() {
                        case Some(next):
                            if tex_is_letter(next) {
                                let mut name_start: usize = scanner.position()
                                while match scanner.peek() { case Some(p): tex_is_letter(p); case None: false } {
                                    scanner.advance()
                                }
                                let kind: TexTokenKind = tex_command_kind(source, name_start, scanner.position())
                                tex_emit(tokens, kind, start, scanner.position())
                            }
                            else if next == '\\' {
                                scanner.advance()
                                tex_emit(tokens, DoubleBackslash, start, scanner.position())
                            }
                            else:
                                tex_emit(tokens, Symbol, start, scanner.position())
                        case None:
                            tex_emit(tokens, Symbol, start, scanner.position())
                    }
                }
                else if ch == '&' {
                    scanner.advance()
                    tex_emit(tokens, Ampersand, start, scanner.position())
                }
                else if tex_is_letter(ch) || tex_is_digit(ch) || tex_is_operator(ch) {
                    scanner.advance()
                    tex_emit(tokens, Symbol, start, scanner.position())
                }
                else:
                    scanner.advance()
                    tex_emit(tokens, Illegal, start, scanner.position())
                    diagnostics.push(tex_diagnostic(LexIllegalCodePoint, new_span(start, scanner.position())))
            case None:
                running = false
        }
    }

    if diagnostics.length() > 0 {
        return data_outcome_partial(token_stream(tokens.to_array(), tex_is_trivia), diagnostics.to_array())
    }
    return data_outcome_of(token_stream(tokens.to_array(), tex_is_trivia))
}
