namespace std.data.text.jsonc;

using std.collection.{ArrayList};
using std.data.{DataOutcome, data_outcome_of, data_outcome_partial, data_outcome_failed};
using std.data.text.{TextSource, TokenStreamCursor, DataToken, token_stream_cursor};
using std.data.text.json.{JsonValue, JsonMember, JsonNull, JsonObject, JsonArray, JsonString, JsonNumber, JsonBoolean, json_value_span};
using std.diagnostic.{Diagnostic, Span, new_span};
using std.text.{Utf8Builder};
using std.types.{Option, Some, None};

private micro jsonc_slice(source: TextSource, span: Span) -> utf8 {
    let length: usize = span.end - span.start
    if length <= 0 {
        return ""
    }
    return source.text.byte_slice(span.start, length)
}

private micro jsonc_decode(raw: utf8) -> utf8 {
    let length: usize = raw.byte_length()
    if length < 2 {
        return ""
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

private micro jsonc_record(diagnostics: ArrayList<Diagnostic>, message: utf8, span: Span) -> unit {
    diagnostics.push(Diagnostic {
        code: "std.data.text.jsonc.defect",
        severity: std.diagnostic.Error,
        message: message,
        span: span,
        related: new_span(0, 0)
    })
}

private micro jsonc_next(cursor: TokenStreamCursor<JsoncTokenKind>) -> Option<DataToken<JsoncTokenKind>> {
    return cursor.next_significant()
}

private micro jsonc_parse_value_from(token: DataToken<JsoncTokenKind>, cursor: TokenStreamCursor<JsoncTokenKind>, source: TextSource, diagnostics: ArrayList<Diagnostic>) -> Option<JsonValue> {
    let raw: utf8 = jsonc_slice(source, token.span)
    match token.kind {
        case BraceOpen: return jsonc_parse_object(cursor, source, diagnostics)
        case BracketOpen: return jsonc_parse_array(cursor, source, diagnostics)
        case String: return Some(JsonString { raw: raw, decoded: jsonc_decode(raw), span: token.span })
        case Number: return Some(JsonNumber { raw: raw, span: token.span })
        case LiteralTrue: return Some(JsonBoolean { value: true, span: token.span })
        case LiteralFalse: return Some(JsonBoolean { value: false, span: token.span })
        case LiteralNull: return Some(JsonNull)
        else:
            jsonc_record(diagnostics, "unexpected token in JSONC value", token.span)
            return None
    }
}

private micro jsonc_parse_value(cursor: TokenStreamCursor<JsoncTokenKind>, source: TextSource, diagnostics: ArrayList<Diagnostic>) -> Option<JsonValue> {
    match jsonc_next(cursor) {
        case Some(token):
            return jsonc_parse_value_from(token, cursor, source, diagnostics)
        case None:
            jsonc_record(diagnostics, "unexpected end of JSONC input", new_span(0, 0))
            return None
    }
}

private micro jsonc_parse_object(cursor: TokenStreamCursor<JsoncTokenKind>, source: TextSource, diagnostics: ArrayList<Diagnostic>) -> Option<JsonValue> {
    let mut members: ArrayList<JsonMember> = ArrayList::new(0)
    let span: Span = new_span(0, 0)
    match jsonc_next(cursor) {
        case Some(close) if close.kind == BraceClose:
            return Some(JsonObject { members: members.to_array(), span: close.span })
        case Some(first):
            match jsonc_parse_member(cursor, source, diagnostics, first) {
                case Some(member): members.push(member)
                case None: return None
            }
        case None:
            jsonc_record(diagnostics, "unclosed JSONC object", span)
            return None
    }
    let mut running: bool = true
    while running {
        match jsonc_next(cursor) {
            case Some(comma) if comma.kind == Comma:
                match jsonc_next(cursor) {
                    case Some(close) if close.kind == BraceClose: running = false
                    case Some(key):
                        match jsonc_parse_member(cursor, source, diagnostics, key) {
                            case Some(member): members.push(member)
                            case None: return None
                        }
                    case None: running = false
                }
            case Some(close) if close.kind == BraceClose: running = false
            case Some(token):
                jsonc_record(diagnostics, "expected object member or closing brace", token.span)
                return None
            case None: running = false
        }
    }
    return Some(JsonObject { members: members.to_array(), span: span })
}

private micro jsonc_parse_member(cursor: TokenStreamCursor<JsoncTokenKind>, source: TextSource, diagnostics: ArrayList<Diagnostic>, key_token: DataToken<JsoncTokenKind>) -> Option<JsonMember> {
    if key_token.kind != String {
        jsonc_record(diagnostics, "JSONC object key must be a double-quoted string", key_token.span)
        return None
    }
    let key_raw: utf8 = jsonc_slice(source, key_token.span)
    match jsonc_next(cursor) {
        case Some(colon) if colon.kind == Colon: ()
        case Some(token):
            jsonc_record(diagnostics, "expected colon after JSONC object key", token.span)
            return None
        case None: return None
    }
    match jsonc_parse_value(cursor, source, diagnostics) {
        case Some(value):
            return Some(JsonMember {
                key: jsonc_decode(key_raw),
                key_raw: key_raw,
                key_span: key_token.span,
                value: value,
                value_span: json_value_span(value)
            })
        case None: return None
    }
}

private micro jsonc_parse_array(cursor: TokenStreamCursor<JsoncTokenKind>, source: TextSource, diagnostics: ArrayList<Diagnostic>) -> Option<JsonValue> {
    let mut members: ArrayList<JsonValue> = ArrayList::new(0)
    let span: Span = new_span(0, 0)
    match jsonc_next(cursor) {
        case Some(close) if close.kind == BracketClose:
            return Some(JsonArray { members: members.to_array(), span: close.span })
        case Some(first):
            match jsonc_parse_value_from(first, cursor, source, diagnostics) {
                case Some(value): members.push(value)
                case None: return None
            }
        case None:
            jsonc_record(diagnostics, "unclosed JSONC array", span)
            return None
    }
    let mut running: bool = true
    while running {
        match jsonc_next(cursor) {
            case Some(comma) if comma.kind == Comma:
                match jsonc_next(cursor) {
                    case Some(close) if close.kind == BracketClose: running = false
                    case Some(_):
                        match jsonc_parse_value(cursor, source, diagnostics) {
                            case Some(value): members.push(value)
                            case None: return None
                        }
                    case None: running = false
                }
            case Some(close) if close.kind == BracketClose: running = false
            case Some(token):
                jsonc_record(diagnostics, "expected array element or closing bracket", token.span)
                return None
            case None: running = false
        }
    }
    return Some(JsonArray { members: members.to_array(), span: span })
}

micro parse_jsonc(source: TextSource) -> DataOutcome<JsonValue> {
    let stream = lex_jsonc(source)
    let cursor: TokenStreamCursor<JsoncTokenKind> = token_stream_cursor(stream)
    let mut diagnostics: ArrayList<Diagnostic> = ArrayList::new(0)
    match jsonc_parse_value(cursor, source, diagnostics) {
        case Some(value):
            match jsonc_next(cursor) {
                case Some(token):
                    jsonc_record(diagnostics, "unexpected trailing content after JSONC value", token.span)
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
