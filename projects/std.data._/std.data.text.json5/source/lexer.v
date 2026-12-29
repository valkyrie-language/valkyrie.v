namespace std.data.text.json5;

using std.collection.{ArrayList};
using std.data.text.{LexScanner, TextSource, TokenStream, DataToken, token_stream, lex_scanner, new_data_token};
using std.types.{Option, Some, None};

private micro json5_is_space(ch: char) -> bool {
    return ch == ' ' || ch == '\t' || ch == '\n' || ch == '\r'
}

private micro json5_is_digit(ch: char) -> bool {
    return ch >= '0' && ch <= '9'
}

private micro json5_is_hex(ch: char) -> bool {
    return json5_is_digit(ch) || (ch >= 'a' && ch <= 'f') || (ch >= 'A' && ch <= 'F')
}

private micro json5_is_id_start(ch: char) -> bool {
    return (ch >= 'a' && ch <= 'z') || (ch >= 'A' && ch <= 'Z') || ch == '_' || ch == '$'
}

private micro json5_is_id_continue(ch: char) -> bool {
    return json5_is_id_start(ch) || json5_is_digit(ch)
}

private micro json5_is_trivia(token: DataToken<Json5TokenKind>) -> bool {
    return match token.kind {
        case Whitespace: true
        case LineComment: true
        case BlockComment: true
        else: false
    }
}

private micro json5_emit(tokens: ArrayList<DataToken<Json5TokenKind>>, kind: Json5TokenKind, start: usize, end: usize) -> unit {
    tokens.push(new_data_token::<Json5TokenKind>(kind, start, end))
}

private micro json5_lex_string(scanner: LexScanner<unit>, tokens: ArrayList<DataToken<Json5TokenKind>>, opener: char, kind: Json5TokenKind, start: usize) -> unit {
    let mut escaped: bool = false
    let mut running: bool = true
    while running {
        match scanner.peek() {
            case Some(ch):
                if escaped {
                    escaped = false
                    scanner.advance()
                }
                else if ch == '\\' {
                    escaped = true
                    scanner.advance()
                }
                else if ch == opener {
                    scanner.advance()
                    running = false
                }
                else {
                    scanner.advance()
                }
            case None:
                running = false
        }
    }
    json5_emit(tokens, kind, start, scanner.position())
}

private micro json5_lex_number(scanner: LexScanner<unit>, tokens: ArrayList<DataToken<Json5TokenKind>>, start: usize) -> unit {
    match scanner.peek() {
        case Some(ch):
            if ch == '-' {
                scanner.advance()
            }
        case None:
            ()
    }
    match scanner.peek() {
        case Some(zero) if zero == '0':
            match scanner.lookahead(1) {
                case Some(x) if x == 'x' || x == 'X':
                    scanner.advance()
                    scanner.advance()
                    scanner.scan_while(json5_is_hex)
                case _:
                    scanner.scan_while(json5_is_digit)
            }
        case Some(ch) if ch == '.':
            scanner.advance()
            scanner.scan_while(json5_is_digit)
        case _:
            scanner.scan_while(json5_is_digit)
            match scanner.peek() {
                case Some(ch) if ch == '.':
                    scanner.advance()
                    scanner.scan_while(json5_is_digit)
                case _: ()
            }
    }
    match scanner.peek() {
        case Some(ch):
            if ch == 'e' || ch == 'E' {
                scanner.advance()
                match scanner.peek() {
                    case Some(sign):
                        if sign == '+' || sign == '-' {
                            scanner.advance()
                        }
                    case None: ()
                }
                scanner.scan_while(json5_is_digit)
            }
        case None: ()
    }
    json5_emit(tokens, Number, start, scanner.position())
}

private micro json5_lex_word(scanner: LexScanner<unit>, tokens: ArrayList<DataToken<Json5TokenKind>>, start: usize) -> unit {
    let mut running: bool = true
    while running {
        match scanner.peek() {
            case Some(ch):
                if json5_is_id_continue(ch) {
                    scanner.advance()
                }
                else {
                    running = false
                }
            case None:
                running = false
        }
    }
    let raw: utf8 = scanner.slice(start, scanner.position())
    match raw {
        case "true": json5_emit(tokens, LiteralTrue, start, scanner.position())
        case "false": json5_emit(tokens, LiteralFalse, start, scanner.position())
        case "null": json5_emit(tokens, LiteralNull, start, scanner.position())
        case "Infinity": json5_emit(tokens, Infinity, start, scanner.position())
        case "NaN": json5_emit(tokens, NotANumber, start, scanner.position())
        case _: json5_emit(tokens, Identifier, start, scanner.position())
    }
}

micro lex_json5(source: TextSource) -> TokenStream<Json5TokenKind> {
    let mut scanner: LexScanner<unit> = lex_scanner(source, ())
    let mut tokens: ArrayList<DataToken<Json5TokenKind>> = ArrayList::new(0)
    let mut running: bool = true
    while running {
        match scanner.peek() {
            case Some(ch):
                let start: usize = scanner.position()
                if json5_is_space(ch) {
                    scanner.scan_while(json5_is_space)
                    json5_emit(tokens, Whitespace, start, scanner.position())
                }
                else if ch == '/' && scanner.lookahead(1) == Some('/') {
                    scanner.scan_line_comment("//")
                    json5_emit(tokens, LineComment, start, scanner.position())
                }
                else if ch == '/' && scanner.lookahead(1) == Some('*') {
                    match scanner.scan_delimited("/*", "*/") {
                        case Some(span): json5_emit(tokens, BlockComment, span.start, span.end)
                        case None:
                            scanner.advance()
                            json5_emit(tokens, Illegal, start, scanner.position())
                    }
                }
                else if ch == '{' { scanner.advance(); json5_emit(tokens, BraceOpen, start, scanner.position()) }
                else if ch == '}' { scanner.advance(); json5_emit(tokens, BraceClose, start, scanner.position()) }
                else if ch == '[' { scanner.advance(); json5_emit(tokens, BracketOpen, start, scanner.position()) }
                else if ch == ']' { scanner.advance(); json5_emit(tokens, BracketClose, start, scanner.position()) }
                else if ch == ',' { scanner.advance(); json5_emit(tokens, Comma, start, scanner.position()) }
                else if ch == ':' { scanner.advance(); json5_emit(tokens, Colon, start, scanner.position()) }
                else if ch == '"' { scanner.advance(); json5_lex_string(scanner, tokens, '"', DoubleString, start) }
                else if ch == "'" { scanner.advance(); json5_lex_string(scanner, tokens, "'", SingleString, start) }
                else if ch == '-' || json5_is_digit(ch) || ch == '.' {
                    json5_lex_number(scanner, tokens, start)
                }
                else if json5_is_id_start(ch) {
                    json5_lex_word(scanner, tokens, start)
                }
                else {
                    scanner.advance(); json5_emit(tokens, Illegal, start, scanner.position())
                }
            case None:
                running = false
        }
    }
    return token_stream(tokens.to_array(), json5_is_trivia)
}
