namespace std.data.text.von;

using std.collection.{ArrayList};
using std.data.text.{TextSource, TokenStream, TokenStreamCursor, DataToken, token_stream_cursor};
using std.diagnostic.{Diagnostic, Span, new_span};
using std.text.{Utf8Builder};
using std.types.{Option, Some, None};

structure VonParsedValue {
    value: VonValue
    next_index: usize
}

micro von_source_slice(source: TextSource, token: DataToken<VonTokenKind>) -> utf8 {
    let length: usize = token.span.end - token.span.start
    if length <= 0 {
        return ""
    }
    return source.text.byte_slice(token.span.start, length)
}

# 解码引号内字符串字面量；常见转义映射到控制/引号/反斜杠形态。
micro von_decode_string(raw: utf8) -> utf8 {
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
                case 0x72: builder.append('\r'); i = i + 2
                case 0x74: builder.append('\t'); i = i + 2
                case 0x22: builder.append('"'); i = i + 2
                case 0x5C: builder.append('\\'); i = i + 2
                else:
                    builder.append(inner.byte_at(i) as char)
                    i = i + 1
            }
        }
        else {
            builder.append(inner.byte_at(i) as char)
            i = i + 1
        }
    }
    return builder.build()
}

micro von_next(cursor: TokenStreamCursor<VonTokenKind>) -> Option<DataToken<VonTokenKind>> {
    return cursor.next_significant()
}

private micro von_parse_value(cursor: TokenStreamCursor<VonTokenKind>, source: TextSource) -> VonParseResult<VonValue> {
    match von_next(cursor) {
        case Some(token):
            match token.kind {
                case StringLiteral:
                    return Fine(Text(von_decode_string(von_source_slice(source, token))))
                case NumberLiteral:
                    return Fine(Number(von_source_slice(source, token)))
                case BooleanLiteral:
                    return Fine(Flag(von_source_slice(source, token) == "true"))
                case Identifier:
                    return Fine(Name(von_source_slice(source, token)))
                case LeftBrace:
                    return von_parse_object(cursor, source)
                case LeftBracket:
                    return von_parse_array(cursor, source)
                else:
                    return Fail(new_von_diagnostic("当前位置不能解析为 VON 值", token.span.start, token.span.stop))
            }
        case None:
            return Fail(new_von_diagnostic("当前位置不能解析为 VON 值", 0, 0))
    }
}

private micro von_parse_object(cursor: TokenStreamCursor<VonTokenKind>, source: TextSource) -> VonParseResult<VonValue> {
    let mut fields: ArrayList<VonField> = ArrayList::new(0)
    match von_next(cursor) {
        case Some(close) if close.kind == RightBrace:
            return Fine(Object(fields.to_array()))
        case Some(key_token):
            let key: utf8 = von_parse_field_name(source, key_token)
            if key.length() == 0 {
                return Fail(new_von_diagnostic("对象字段名必须是标识符或字符串", key_token.span.start, key_token.span.stop))
            }
            match von_next(cursor) {
                case Some(colon) if colon.kind == Colon:
                    ()
                case Some(token):
                    return Fail(new_von_diagnostic("对象字段名后缺少冒号", token.span.start, token.span.stop))
                case None:
                    return Fail(new_von_diagnostic("对象字段名后缺少冒号", key_token.span.start, key_token.span.stop))
            }
            match von_parse_value(cursor, source) {
                case Fine(parsed):
                    fields.push(new_von_field(key, parsed))
                case Fail(error):
                    return Fail(error)
            }
        case None:
            return Fail(new_von_diagnostic("对象缺少结束大括号", 0, 0))
    }
    let mut running: bool = true
    while running {
        match von_next(cursor) {
            case Some(comma) if comma.kind == Comma:
                match von_next(cursor) {
                    case Some(close) if close.kind == RightBrace:
                        running = false
                    case Some(key_token):
                        let key: utf8 = von_parse_field_name(source, key_token)
                        if key.length() == 0 {
                            return Fail(new_von_diagnostic("对象字段名必须是标识符或字符串", key_token.span.start, key_token.span.stop))
                        }
                        match von_next(cursor) {
                            case Some(colon) if colon.kind == Colon:
                                ()
                            case Some(token):
                                return Fail(new_von_diagnostic("对象字段名后缺少冒号", token.span.start, token.span.stop))
                            case None:
                                return Fail(new_von_diagnostic("对象字段名后缺少冒号", key_token.span.start, key_token.span.stop))
                        }
                        match von_parse_value(cursor, source) {
                            case Fine(parsed):
                                fields.push(new_von_field(key, parsed))
                            case Fail(error):
                                return Fail(error)
                        }
                    case None:
                        return Fail(new_von_diagnostic("对象缺少结束大括号", 0, 0))
                }
            case Some(close) if close.kind == RightBrace:
                running = false
            case Some(token):
                return Fail(new_von_diagnostic("对象字段后缺少逗号或结束大括号", token.span.start, token.span.stop))
            case None:
                return Fail(new_von_diagnostic("对象缺少结束大括号", 0, 0))
        }
    }
    return Fine(Object(fields.to_array()))
}

private micro von_parse_array(cursor: TokenStreamCursor<VonTokenKind>, source: TextSource) -> VonParseResult<VonValue> {
    let mut items: ArrayList<VonValue> = ArrayList::new(0)
    match von_next(cursor) {
        case Some(close) if close.kind == RightBracket:
            return Fine(Array(items.to_array()))
        case Some(_):
            match von_parse_value(cursor, source) {
                case Fine(parsed):
                    items.push(parsed)
                case Fail(error):
                    return Fail(error)
            }
        case None:
            return Fail(new_von_diagnostic("数组缺少结束方括号", 0, 0))
    }
    let mut running: bool = true
    while running {
        match von_next(cursor) {
            case Some(comma) if comma.kind == Comma:
                match von_next(cursor) {
                    case Some(close) if close.kind == RightBracket:
                        running = false
                    case Some(_):
                        match von_parse_value(cursor, source) {
                            case Fine(parsed):
                                items.push(parsed)
                            case Fail(error):
                                return Fail(error)
                        }
                    case None:
                        return Fail(new_von_diagnostic("数组缺少结束方括号", 0, 0))
                }
            case Some(close) if close.kind == RightBracket:
                running = false
            case Some(token):
                return Fail(new_von_diagnostic("数组元素后缺少逗号或结束方括号", token.span.start, token.span.stop))
            case None:
                return Fail(new_von_diagnostic("数组缺少结束方括号", 0, 0))
        }
    }
    return Fine(Array(items.to_array()))
}

micro von_parse_field_name(source: TextSource, token: DataToken<VonTokenKind>) -> utf8 {
    match token.kind {
        case Identifier:
            return von_source_slice(source, token)
        case StringLiteral:
            return von_decode_string(von_source_slice(source, token))
        else:
            return ""
    }
}

micro parse_von_tokens(stream: TokenStream<VonTokenKind>, source: TextSource) -> VonParseResult<VonValue> {
    let cursor: TokenStreamCursor<VonTokenKind> = token_stream_cursor(stream)
    match von_parse_value(cursor, source) {
        case Fine(parsed):
            match von_next(cursor) {
                case Some(tail) if tail.kind != EndOfFile:
                    return Fail(new_von_diagnostic("VON 文档尾部存在多余内容", tail.span.start, tail.span.stop))
                else:
                    return Fine(parsed)
            }
        case Fail(error):
            return Fail(error)
    }
}

micro parse_von(snapshot: TextSource) -> VonParseResult<VonValue> {
    match lex_von(snapshot) {
        case Fine(stream):
            return parse_von_tokens(stream, snapshot)
        case Fail(error):
            return Fail(error)
    }
}
