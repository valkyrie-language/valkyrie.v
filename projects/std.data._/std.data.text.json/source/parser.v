namespace std.data.text.json;

using std.collection.{ArrayList};
using std.data.{DataOutcome, data_outcome_of, data_outcome_partial, data_outcome_failed};
using std.data.text.{TextSource, TokenStreamCursor, DataToken, token_stream_cursor};
using std.diagnostic.{Diagnostic, Span, new_span};
using std.text.{Utf8Builder};
using std.types.{Option, Some, None};

private micro json_source_slice(source: TextSource, span: Span) -> utf8 {
    let length: usize = span.end - span.start
    if length <= 0 {
        return ""
    }
    return source.text.byte_slice(span.start, length)
}

# Decode the quoted JSON string literal into its decoded content. Common escapes
# are mapped to their control/quote/backslash forms; `\uXXXX` decodes the
# hexadecimal scalar. Strict JSON only recognizes the listed escapes.
private micro json_decode_string(raw: utf8) -> utf8 {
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
                case 0x62: builder.append(0x08 as char); i = i + 2
                case 0x66: builder.append(0x0C as char); i = i + 2
                case 0x22: builder.append('"'); i = i + 2
                case 0x2F: builder.append('/'); i = i + 2
                case 0x5C: builder.append('\\'); i = i + 2
                case 0x75:
                    let scalar: u32 = json_decode_unicode_escape(inner, i + 2)
                    builder.append(scalar as char)
                    i = i + 6
                else:
                    builder.append(inner.byte_at(i) as char)
                    i = i + 1
            }
        }
        else {
            # 非转义段按原始 UTF-8 字节整段追加，禁止逐字节当字符重新编码。
            let run_start: usize = i
            i = i + 1
            while i < inner.byte_length() && inner.byte_at(i) != 0x5C {
                i = i + 1
            }
            builder.append(inner.byte_slice(run_start, i - run_start))
        }
    }
    return builder.build()
}

private micro json_decode_unicode_escape(inner: utf8, start: usize) -> u32 {
    let mut value: u32 = 0
    let mut digit: usize = 0
    while digit < 4 && start + digit < inner.byte_length() {
        let byte: u8 = inner.byte_at(start + digit)
        let hex: u32 = json_hex_digit(byte)
        value = value * 16 + hex
        digit = digit + 1
    }
    return value
}

private micro json_hex_digit(byte: u8) -> u32 {
    if byte >= 0x30 && byte <= 0x39 {
        return (byte - 0x30) as u32
    }
    if byte >= 0x61 && byte <= 0x66 {
        return (byte - 0x61 + 10) as u32
    }
    if byte >= 0x41 && byte <= 0x46 {
        return (byte - 0x41 + 10) as u32
    }
    return 0
}

private micro json_record(diagnostics: ArrayList<Diagnostic>, message: utf8, span: Span) -> unit {
    diagnostics.push(json_diagnostic(JsonDefect { detail: message }, span))
}

private micro json_next(cursor: TokenStreamCursor<JsonTokenKind>) -> Option<DataToken<JsonTokenKind>> {
    return cursor.next_significant()
}

# 已取出首 token 后按类别构造值；不再次推进游标。
# 调用方必须先用 `json_next` 取到 token，再把它交给本函数。
private micro json_parse_value_from(
    token: DataToken<JsonTokenKind>,
    cursor: TokenStreamCursor<JsonTokenKind>,
    source: TextSource,
    diagnostics: ArrayList<Diagnostic>
) -> Option<JsonValue> {
    let raw: utf8 = json_source_slice(source, token.span)
    match token.kind {
        case BraceOpen:
            return json_parse_object(cursor, source, diagnostics)
        case BracketOpen:
            return json_parse_array(cursor, source, diagnostics)
        case String:
            return Some(JsonString { raw: raw, decoded: json_decode_string(raw), span: token.span })
        case Number:
            return Some(JsonNumber { raw: raw, span: token.span })
        case LiteralTrue:
            return Some(JsonBoolean { value: true, span: token.span })
        case LiteralFalse:
            return Some(JsonBoolean { value: false, span: token.span })
        case LiteralNull:
            return Some(JsonNull)
        else:
            json_record(diagnostics, "unexpected token in JSON value", token.span)
            return None
    }
}

# Parse a JSON value. The retained raw spelling and source span survive on the
# model; comments and trailing commas are not accepted by this variant.
private micro json_parse_value(cursor: TokenStreamCursor<JsonTokenKind>, source: TextSource, diagnostics: ArrayList<Diagnostic>) -> Option<JsonValue> {
    match json_next(cursor) {
        case Some(token):
            return json_parse_value_from(token, cursor, source, diagnostics)
        case None:
            json_record(diagnostics, "unexpected end of JSON input", new_span(0, 0))
            return None
    }
}

private micro json_parse_object(cursor: TokenStreamCursor<JsonTokenKind>, source: TextSource, diagnostics: ArrayList<Diagnostic>) -> Option<JsonValue> {
    let mut members: ArrayList<JsonMember> = ArrayList::new(0)
    let start: Span = new_span(0, 0)
    match json_next(cursor) {
        case Some(close) if close.kind == BraceClose:
            return Some(JsonObject { members: members.to_array(), span: close.span })
        case Some(first_key):
            match json_parse_member(cursor, source, diagnostics, first_key) {
                case Some(member):
                    members.push(member)
                case None:
                    return None
            }
        case None:
            json_record(diagnostics, "unclosed JSON object", start)
            return None
    }
    let mut running: bool = true
    while running {
        match json_next(cursor) {
            case Some(comma) if comma.kind == Comma:
                # Strict JSON: a trailing comma before `}` is a defect.
                match json_next(cursor) {
                    case Some(close) if close.kind == BraceClose:
                        json_record(diagnostics, "trailing comma in JSON object", close.span)
                        running = false
                    case Some(key):
                        match json_parse_member(cursor, source, diagnostics, key) {
                            case Some(member): members.push(member)
                            case None: return None
                        }
                    case None:
                        json_record(diagnostics, "unclosed JSON object", new_span(0, 0))
                        running = false
                }
            case Some(close) if close.kind == BraceClose:
                running = false
            case Some(token):
                json_record(diagnostics, "expected object member or closing brace", token.span)
                return None
            case None:
                json_record(diagnostics, "unclosed JSON object", new_span(0, 0))
                running = false
        }
    }
    return Some(JsonObject { members: members.to_array(), span: start })
}

private micro json_parse_member(cursor: TokenStreamCursor<JsonTokenKind>, source: TextSource, diagnostics: ArrayList<Diagnostic>, key_token: DataToken<JsonTokenKind>) -> Option<JsonMember> {
    if key_token.kind != String {
        json_record(diagnostics, "object key must be a JSON string", key_token.span)
        return None
    }
    let key_raw: utf8 = json_source_slice(source, key_token.span)
    match json_next(cursor) {
        case Some(colon) if colon.kind == Colon:
            ()
        case Some(token):
            json_record(diagnostics, "expected colon after JSON object key", token.span)
            return None
        case None:
            json_record(diagnostics, "unclosed JSON object member", key_token.span)
            return None
    }
    match json_parse_value(cursor, source, diagnostics) {
        case Some(value):
            return Some(JsonMember {
                key: json_decode_string(key_raw),
                key_raw: key_raw,
                key_span: key_token.span,
                value: value,
                value_span: json_value_span(value)
            })
        case None:
            return None
    }
}

private micro json_parse_array(cursor: TokenStreamCursor<JsonTokenKind>, source: TextSource, diagnostics: ArrayList<Diagnostic>) -> Option<JsonValue> {
    let mut members: ArrayList<JsonValue> = ArrayList::new(0)
    let start: Span = new_span(0, 0)
    match json_next(cursor) {
        case Some(close) if close.kind == BracketClose:
            return Some(JsonArray { members: members.to_array(), span: close.span })
        case Some(first):
            # 首元素 token 已由 `json_next` 取出，直接按该 token 构值，不得再推进游标。
            match json_parse_value_from(first, cursor, source, diagnostics) {
                case Some(value): members.push(value)
                case None: return None
            }
        case None:
            json_record(diagnostics, "unclosed JSON array", start)
            return None
    }
    let mut running: bool = true
    while running {
        match json_next(cursor) {
            case Some(comma) if comma.kind == Comma:
                match json_next(cursor) {
                    case Some(close) if close.kind == BracketClose:
                        json_record(diagnostics, "trailing comma in JSON array", close.span)
                        running = false
                    case Some(_):
                        match json_parse_value(cursor, source, diagnostics) {
                            case Some(value): members.push(value)
                            case None: return None
                        }
                    case None:
                        json_record(diagnostics, "unclosed JSON array", new_span(0, 0))
                        running = false
                }
            case Some(close) if close.kind == BracketClose:
                running = false
            case Some(token):
                json_record(diagnostics, "expected array element or closing bracket", token.span)
                return None
            case None:
                json_record(diagnostics, "unclosed JSON array", new_span(0, 0))
                running = false
        }
    }
    return Some(JsonArray { members: members.to_array(), span: start })
}

# Parse a strict JSON source into the retained value model.
micro parse_json(source: TextSource) -> DataOutcome<JsonValue> {
    let stream = lex_json(source)
    let cursor: TokenStreamCursor<JsonTokenKind> = token_stream_cursor(stream)
    let mut diagnostics: ArrayList<Diagnostic> = ArrayList::new(0)
    match json_parse_value(cursor, source, diagnostics) {
        case Some(value):
            # 根值之后不得残留任何有效 token。
            match json_next(cursor) {
                case Some(token):
                    json_record(diagnostics, "unexpected trailing content after JSON value", token.span)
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
