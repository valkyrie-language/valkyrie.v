namespace std.data.text.json5;

using std.collection.{ArrayList};
using std.data.{DataOutcome, data_outcome_of, data_outcome_partial, data_outcome_failed};
using std.data.text.{TextSource, TokenStreamCursor, DataToken, token_stream_cursor};
using std.data.text.json.{JsonValue, JsonMember, JsonNull, JsonObject, JsonArray, JsonString, JsonNumber, JsonBoolean, json_value_span};
using std.diagnostic.{Diagnostic, Span, new_span};
using std.text.{Utf8Builder};
using std.types.{Option, Some, None};

private micro json5_slice(source: TextSource, span: Span) -> utf8 {
    let length: usize = span.end - span.start
    if length <= 0 {
        return ""
    }
    return source.text.byte_slice(span.start, length)
}

private micro json5_decode(raw: utf8) -> utf8 {
    let length: usize = raw.byte_length()
    if length < 2 {
        return raw
    }
    let inner: utf8 = raw.byte_slice(1, length - 2)
    let mut builder: Utf8Builder = Utf8Builder::new(inner.byte_length())
    let mut i: usize = 0
    while i < inner.byte_length() {
        if inner.byte_at(i) == 0x5C && i + 1 < inner.byte_length() {
            let esc: u8 = inner.byte_at(i + 1)
            match esc {
                case 0x6E: builder.append('\n'); i = i + 2
                case 0x74: builder.append('\t'); i = i + 2
                case 0x72: builder.append('\r'); i = i + 2
                case 0x22: builder.append('"'); i = i + 2
                case 0x27: builder.append("'"); i = i + 2
                case 0x2F: builder.append('/'); i = i + 2
                case 0x5C: builder.append('\\'); i = i + 2
                else:
                    builder.append(inner.byte_at(i) as char); i = i + 1
            }
        }
        else {
            builder.append(inner.byte_at(i) as char)
            i = i + 1
        }
    }
    return builder.build()
}

private micro json5_record(diagnostics: ArrayList<Diagnostic>, message: utf8, span: Span) -> unit {
    diagnostics.push(Diagnostic {
        code: "std.data.text.json5.defect",
        severity: std.diagnostic.Error,
        message: message,
        span: span,
        related: new_span(0, 0)
    })
}

private micro json5_next(cursor: TokenStreamCursor<Json5TokenKind>) -> Option<DataToken<Json5TokenKind>> {
    return cursor.next_significant()
}

private micro json5_is_string(kind: Json5TokenKind) -> bool {
    return match kind {
        case DoubleString: true
        case SingleString: true
        else: false
    }
}

private micro json5_parse_value_from(token: DataToken<Json5TokenKind>, cursor: TokenStreamCursor<Json5TokenKind>, source: TextSource, diagnostics: ArrayList<Diagnostic>) -> Option<JsonValue> {
    let raw: utf8 = json5_slice(source, token.span)
    match token.kind {
        case BraceOpen: return json5_parse_object(cursor, source, diagnostics)
        case BracketOpen: return json5_parse_array(cursor, source, diagnostics)
        case DoubleString: return Some(JsonString { raw: raw, decoded: json5_decode(raw), span: token.span })
        case SingleString: return Some(JsonString { raw: raw, decoded: json5_decode(raw), span: token.span })
        case Number: return Some(JsonNumber { raw: raw, span: token.span })
        case Infinity: return Some(JsonNumber { raw: raw, span: token.span })
        case NotANumber: return Some(JsonNumber { raw: raw, span: token.span })
        case LiteralTrue: return Some(JsonBoolean { value: true, span: token.span })
        case LiteralFalse: return Some(JsonBoolean { value: false, span: token.span })
        case LiteralNull: return Some(JsonNull)
        case Identifier:
            json5_record(diagnostics, "bare identifier is not a JSON5 value", token.span)
            return None
        else:
            json5_record(diagnostics, "unexpected token in JSON5 value", token.span)
            return None
    }
}

private micro json5_parse_value(cursor: TokenStreamCursor<Json5TokenKind>, source: TextSource, diagnostics: ArrayList<Diagnostic>) -> Option<JsonValue> {
    match json5_next(cursor) {
        case Some(token):
            return json5_parse_value_from(token, cursor, source, diagnostics)
        case None:
            json5_record(diagnostics, "unexpected end of JSON5 input", new_span(0, 0))
            return None
    }
}

private micro json5_parse_object(cursor: TokenStreamCursor<Json5TokenKind>, source: TextSource, diagnostics: ArrayList<Diagnostic>) -> Option<JsonValue> {
    let mut members: ArrayList<JsonMember> = ArrayList::new(0)
    let span: Span = new_span(0, 0)
    match json5_next(cursor) {
        case Some(close) if close.kind == BraceClose:
            return Some(JsonObject { members: members.to_array(), span: close.span })
        case Some(first):
            match json5_parse_member(cursor, source, diagnostics, first) {
                case Some(member): members.push(member)
                case None: return None
            }
        case None:
            json5_record(diagnostics, "unclosed JSON5 object", span)
            return None
    }
    let mut running: bool = true
    while running {
        match json5_next(cursor) {
            case Some(comma) if comma.kind == Comma:
                match json5_next(cursor) {
                    case Some(close) if close.kind == BraceClose: running = false
                    case Some(key):
                        match json5_parse_member(cursor, source, diagnostics, key) {
                            case Some(member): members.push(member)
                            case None: return None
                        }
                    case None: running = false
                }
            case Some(close) if close.kind == BraceClose: running = false
            case Some(token):
                json5_record(diagnostics, "expected object member or closing brace", token.span)
                return None
            case None: running = false
        }
    }
    return Some(JsonObject { members: members.to_array(), span: span })
}

private micro json5_parse_member(cursor: TokenStreamCursor<Json5TokenKind>, source: TextSource, diagnostics: ArrayList<Diagnostic>, key_token: DataToken<Json5TokenKind>) -> Option<JsonMember> {
    let key_raw: utf8 = json5_slice(source, key_token.span)
    let key: utf8 = match key_token.kind {
        case DoubleString: json5_decode(key_raw)
        case SingleString: json5_decode(key_raw)
        case Identifier: key_raw
        else:
            json5_record(diagnostics, "JSON5 object key must be a string or identifier", key_token.span)
            return None
    }
    match json5_next(cursor) {
        case Some(colon) if colon.kind == Colon: ()
        case Some(token):
            json5_record(diagnostics, "expected colon after JSON5 object key", token.span)
            return None
        case None: return None
    }
    match json5_parse_value(cursor, source, diagnostics) {
        case Some(value):
            return Some(JsonMember {
                key: key,
                key_raw: key_raw,
                key_span: key_token.span,
                value: value,
                value_span: json_value_span(value)
            })
        case None: return None
    }
}

private micro json5_parse_array(cursor: TokenStreamCursor<Json5TokenKind>, source: TextSource, diagnostics: ArrayList<Diagnostic>) -> Option<JsonValue> {
    let mut members: ArrayList<JsonValue> = ArrayList::new(0)
    let span: Span = new_span(0, 0)
    match json5_next(cursor) {
        case Some(close) if close.kind == BracketClose:
            return Some(JsonArray { members: members.to_array(), span: close.span })
        case Some(first):
            match json5_parse_value_from(first, cursor, source, diagnostics) {
                case Some(value): members.push(value)
                case None: return None
            }
        case None:
            json5_record(diagnostics, "unclosed JSON5 array", span)
            return None
    }
    let mut running: bool = true
    while running {
        match json5_next(cursor) {
            case Some(comma) if comma.kind == Comma:
                match json5_next(cursor) {
                    case Some(close) if close.kind == BracketClose: running = false
                    case Some(_):
                        match json5_parse_value(cursor, source, diagnostics) {
                            case Some(value): members.push(value)
                            case None: return None
                        }
                    case None: running = false
                }
            case Some(close) if close.kind == BracketClose: running = false
            case Some(token):
                json5_record(diagnostics, "expected array element or closing bracket", token.span)
                return None
            case None: running = false
        }
    }
    return Some(JsonArray { members: members.to_array(), span: span })
}

micro parse_json5(source: TextSource) -> DataOutcome<JsonValue> {
    let stream = lex_json5(source)
    let cursor: TokenStreamCursor<Json5TokenKind> = token_stream_cursor(stream)
    let mut diagnostics: ArrayList<Diagnostic> = ArrayList::new(0)
    match json5_parse_value(cursor, source, diagnostics) {
        case Some(value):
            match json5_next(cursor) {
                case Some(token):
                    json5_record(diagnostics, "unexpected trailing content after JSON5 value", token.span)
                case None:
                    ()
            }
            if diagnostics.length() > 0 {
                return data_outcome_partial(value, diagnostics.to_array())
            }
            return data_outcome_of(value)
        case None:
            return data_outcome_failed::<JsonValue>(diagnostics.to_array())
    }
}
