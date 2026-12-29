namespace std.data.text.jsonc;

using std.collection.{ArrayList};
using std.data.text.{LexScanner, TextSource, TokenStream, DataToken, token_stream, lex_scanner, new_data_token};
using std.types.{Option, Some, None};

private micro jsonc_is_space(ch: char) -> bool {
    return ch == ' ' || ch == '\t' || ch == '\n' || ch == '\r'
}

private micro jsonc_is_digit(ch: char) -> bool {
    return ch >= '0' && ch <= '9'
}

private micro jsonc_is_trivia(token: DataToken<JsoncTokenKind>) -> bool {
    return match token.kind {
        case Whitespace: true
        case LineComment: true
        case BlockComment: true
        else: false
    }
}

private micro jsonc_emit(tokens: ArrayList<DataToken<JsoncTokenKind>>, kind: JsoncTokenKind, start: usize, end: usize) -> unit {
    tokens.push(new_data_token::<JsoncTokenKind>(kind, start, end))
}

private micro jsonc_lex_string(scanner: LexScanner<unit>, tokens: ArrayList<DataToken<JsoncTokenKind>>, start: usize) -> unit {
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
                else if ch == '"' {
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
    jsonc_emit(tokens, String, start, scanner.position())
}

private micro jsonc_lex_number(scanner: LexScanner<unit>, tokens: ArrayList<DataToken<JsoncTokenKind>>, start: usize) -> unit {
    match scanner.peek() {
        case Some(ch):
            if ch == '-' {
                scanner.advance()
            }
        case None:
            ()
    }
    scanner.scan_while(jsonc_is_digit)
    match scanner.peek() {
        case Some(ch):
            if ch == '.' {
                scanner.advance()
                scanner.scan_while(jsonc_is_digit)
            }
        case None:
            ()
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
                    case None:
                        ()
                }
                scanner.scan_while(jsonc_is_digit)
            }
        case None:
            ()
    }
    jsonc_emit(tokens, Number, start, scanner.position())
}

private micro jsonc_lex_word(scanner: LexScanner<unit>, tokens: ArrayList<DataToken<JsoncTokenKind>>, start: usize) -> unit {
    let mut running: bool = true
    while running {
        match scanner.peek() {
            case Some(ch):
                if (ch >= 'a' && ch <= 'z') || (ch >= 'A' && ch <= 'Z') {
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
        case "true": jsonc_emit(tokens, LiteralTrue, start, scanner.position())
        case "false": jsonc_emit(tokens, LiteralFalse, start, scanner.position())
        case "null": jsonc_emit(tokens, LiteralNull, start, scanner.position())
        else: jsonc_emit(tokens, Illegal, start, scanner.position())
    }
}

# JSONC tokenization: strict JSON tokens plus line/block comments as trivia.
micro lex_jsonc(source: TextSource) -> TokenStream<JsoncTokenKind> {
    let mut scanner: LexScanner<unit> = lex_scanner(source, ())
    let mut tokens: ArrayList<DataToken<JsoncTokenKind>> = ArrayList::new(0)
    let mut running: bool = true
    while running {
        match scanner.peek() {
            case Some(ch):
                let start: usize = scanner.position()
                if jsonc_is_space(ch) {
                    scanner.scan_while(jsonc_is_space)
                    jsonc_emit(tokens, Whitespace, start, scanner.position())
                }
                else if ch == '/' && scanner.lookahead(1) == Some('/') {
                    scanner.scan_line_comment("//")
                    jsonc_emit(tokens, LineComment, start, scanner.position())
                }
                else if ch == '/' && scanner.lookahead(1) == Some('*') {
                    match scanner.scan_delimited("/*", "*/") {
                        case Some(span): jsonc_emit(tokens, BlockComment, span.start, span.end)
                        case None:
                            scanner.advance()
                            jsonc_emit(tokens, Illegal, start, scanner.position())
                    }
                }
                else if ch == '{' {
                    scanner.advance(); jsonc_emit(tokens, BraceOpen, start, scanner.position())
                }
                else if ch == '}' {
                    scanner.advance(); jsonc_emit(tokens, BraceClose, start, scanner.position())
                }
                else if ch == '[' {
                    scanner.advance(); jsonc_emit(tokens, BracketOpen, start, scanner.position())
                }
                else if ch == ']' {
                    scanner.advance(); jsonc_emit(tokens, BracketClose, start, scanner.position())
                }
                else if ch == ',' {
                    scanner.advance(); jsonc_emit(tokens, Comma, start, scanner.position())
                }
                else if ch == ':' {
                    scanner.advance(); jsonc_emit(tokens, Colon, start, scanner.position())
                }
                else if ch == '"' {
                    scanner.advance(); jsonc_lex_string(scanner, tokens, start)
                }
                else if ch == '-' || jsonc_is_digit(ch) {
                    jsonc_lex_number(scanner, tokens, start)
                }
                else if (ch >= 'a' && ch <= 'z') || (ch >= 'A' && ch <= 'Z') {
                    jsonc_lex_word(scanner, tokens, start)
                }
                else {
                    scanner.advance(); jsonc_emit(tokens, Illegal, start, scanner.position())
                }
            case None:
                running = false
        }
    }
    return token_stream(tokens.to_array(), jsonc_is_trivia)
}
