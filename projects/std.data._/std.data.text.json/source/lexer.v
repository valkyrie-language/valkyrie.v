namespace std.data.text.json;

using std.collection.{ArrayList};
using std.data.text.{LexScanner, TextSource, TokenStream, DataToken, token_stream, lex_scanner, new_data_token};
using std.diagnostic.{Span};
using std.types.{Option, Some, None};

private micro json_is_space(ch: char) -> bool {
    return ch == ' ' || ch == '\t' || ch == '\n' || ch == '\r'
}

private micro json_is_digit(ch: char) -> bool {
    return ch >= '0' && ch <= '9'
}

private micro json_is_sign(ch: char) -> bool {
    return ch == '+' || ch == '-'
}

private micro json_is_trivia(token: DataToken<JsonTokenKind>) -> bool {
    return match token.kind {
        case Whitespace: true
        else: false
    }
}

private micro json_emit(tokens: ArrayList<DataToken<JsonTokenKind>>, kind: JsonTokenKind, start: usize, end: usize) -> unit {
    tokens.push(new_data_token::<JsonTokenKind>(kind, start, end))
}

# Scan a JSON string literal including both quotes. An odd number of leading
# backslashes escapes the closing quote. Unclosed strings are emitted as an
# Illegal token at the current span; the parser reports the defect.
private micro json_lex_string(scanner: LexScanner<unit>, tokens: ArrayList<DataToken<JsonTokenKind>>, start: usize) -> unit {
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
    json_emit(tokens, String, start, scanner.position())
}

# Scan a JSON number: `-? digits (`.` digits)? (`e`/`E` sign? digits)?.
private micro json_lex_number(scanner: LexScanner<unit>, tokens: ArrayList<DataToken<JsonTokenKind>>, start: usize) -> unit {
    match scanner.peek() {
        case Some(ch):
            if ch == '-' {
                scanner.advance()
            }
        case None:
            ()
    }
    scanner.scan_while(json_is_digit)
    match scanner.peek() {
        case Some(ch):
            if ch == '.' {
                scanner.advance()
                scanner.scan_while(json_is_digit)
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
                        if json_is_sign(sign) {
                            scanner.advance()
                        }
                    case None:
                        ()
                }
                scanner.scan_while(json_is_digit)
            }
        case None:
            ()
    }
    json_emit(tokens, Number, start, scanner.position())
}

# Scan a bare word; classify against the strict JSON literals true / false / null.
private micro json_lex_word(scanner: LexScanner<unit>, tokens: ArrayList<DataToken<JsonTokenKind>>, source: TextSource, start: usize) -> unit {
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
        case "true": json_emit(tokens, LiteralTrue, start, scanner.position())
        case "false": json_emit(tokens, LiteralFalse, start, scanner.position())
        case "null": json_emit(tokens, LiteralNull, start, scanner.position())
        else: json_emit(tokens, Illegal, start, scanner.position())
    }
}

# Tokenize a strict JSON source into a retained token stream. Comments and
# trailing commas are not recognized by this variant; they reach the parser as
# Illegal tokens.
micro lex_json(source: TextSource) -> TokenStream<JsonTokenKind> {
    let mut scanner: LexScanner<unit> = lex_scanner(source, ())
    let mut tokens: ArrayList<DataToken<JsonTokenKind>> = ArrayList::new(0)
    let mut running: bool = true
    while running {
        match scanner.peek() {
            case Some(ch):
                let start: usize = scanner.position()
                if json_is_space(ch) {
                    scanner.scan_while(json_is_space)
                    json_emit(tokens, Whitespace, start, scanner.position())
                }
                else if ch == '{' {
                    scanner.advance()
                    json_emit(tokens, BraceOpen, start, scanner.position())
                }
                else if ch == '}' {
                    scanner.advance()
                    json_emit(tokens, BraceClose, start, scanner.position())
                }
                else if ch == '[' {
                    scanner.advance()
                    json_emit(tokens, BracketOpen, start, scanner.position())
                }
                else if ch == ']' {
                    scanner.advance()
                    json_emit(tokens, BracketClose, start, scanner.position())
                }
                else if ch == ',' {
                    scanner.advance()
                    json_emit(tokens, Comma, start, scanner.position())
                }
                else if ch == ':' {
                    scanner.advance()
                    json_emit(tokens, Colon, start, scanner.position())
                }
                else if ch == '"' {
                    scanner.advance()
                    json_lex_string(scanner, tokens, start)
                }
                else if ch == '-' || json_is_digit(ch) {
                    json_lex_number(scanner, tokens, start)
                }
                else if (ch >= 'a' && ch <= 'z') || (ch >= 'A' && ch <= 'Z') {
                    json_lex_word(scanner, tokens, source, start)
                }
                else {
                    scanner.advance()
                    json_emit(tokens, Illegal, start, scanner.position())
                }
            case None:
                running = false
        }
    }
    return token_stream(tokens.to_array(), json_is_trivia)
}
