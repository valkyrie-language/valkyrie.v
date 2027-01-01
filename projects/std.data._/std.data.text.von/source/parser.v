namespace std.data.text.von;

using std.data.text.von;

using std.collection.{ArrayList};
using std.data.text.{TextSource, TokenStream, TokenStreamCursor, DataToken, token_stream_cursor};
using std.diagnostic.{Diagnostic, Span, new_span};
using std.text.{Utf8Builder};
using std.types.{Option, Some, None};

# 词法 token 区间是 UTF-8 半开区间 [start, end)。EOF 等零宽位置用于诊断时
# 统一收束到非空区间，避免调用方拿到零宽或倒置范围。
private micro von_token_stop(token: DataToken<VonTokenKind>) -> usize {
    if token.span.end > token.span.start {
        return token.span.end
    }
    return token.span.start + 1
}

private micro von_value_diagnostic(message: utf8, start: usize, stop: usize) -> Diagnostic {
    let mut resolved_stop: usize = stop
    if resolved_stop <= start {
        resolved_stop = start + 1
    }
    return new_von_diagnostic(message, start, resolved_stop)
}

micro von_source_slice(source: TextSource, token: DataToken<VonTokenKind>) -> utf8 {
    let length: usize = token.span.end - token.span.start
    if length <= 0 {
        return ""
    }
    return source.text.byte_slice(token.span.start, length)
}

private micro von_hex_digit(byte: u8) -> i32 {
    if byte >= 0x30 && byte <= 0x39 {
        return (byte - 0x30) as i32
    }
    if byte >= 0x41 && byte <= 0x46 {
        return (byte - 0x41 + 10) as i32
    }
    if byte >= 0x61 && byte <= 0x66 {
        return (byte - 0x61 + 10) as i32
    }
    return -1
}

private micro von_hex4(text: utf8, start: usize) -> i32 {
    let b0: i32 = von_hex_digit(text.byte_at(start))
    let b1: i32 = von_hex_digit(text.byte_at(start + 1))
    let b2: i32 = von_hex_digit(text.byte_at(start + 2))
    let b3: i32 = von_hex_digit(text.byte_at(start + 3))
    if b0 < 0 || b1 < 0 || b2 < 0 || b3 < 0 {
        return -1
    }
    return ((b0 * 16 + b1) * 16 + b2) * 16 + b3
}

# 解码引号内字符串：非转义段按完整 UTF-8 码点读取并经公共编码内核写回；
# 支持 JSON/VON 标准单字符转义与 `\uXXXX`（含 UTF-16 代理对合成）。
# 非法转义、截断十六进制或落单代理项返回带字节区间的结构化诊断。
private micro von_decode_string(raw: utf8, source_start: usize) -> VonParseResult<utf8> {
    let length: usize = raw.byte_length()
    if length < 2 {
        return von_fail(von_value_diagnostic("字符串字面量缺少引号", source_start, source_start + 1))
    }
    let inner: utf8 = raw.byte_slice(1, length - 2)
    let inner_length: usize = inner.byte_length()
    let mut builder: Utf8Builder = Utf8Builder::new(inner_length)
    let mut i: usize = 0
    while i < inner_length {
        let byte: u8 = inner.byte_at(i)
        if byte != 0x5C {
            let width: usize = inner.char_width_at(i)
            builder.append(inner.character_at_byte(i))
            i = i + width
        }
        else {
            if i + 1 >= inner_length {
                return von_fail(von_value_diagnostic("字符串转义缺少后续字符", source_start + 1 + i, source_start + 2 + i))
            }
            let esc: u8 = inner.byte_at(i + 1)
            if esc == 0x75 {
                if i + 6 > inner_length {
                    return von_fail(von_value_diagnostic("\\u 转义不足四位十六进制", source_start + 1 + i, source_start + 2 + i))
                }
                let first: i32 = von_hex4(inner, i + 2)
                if first < 0 {
                    return von_fail(von_value_diagnostic("\\u 转义含非十六进制字符", source_start + 1 + i, source_start + 3 + i))
                }
                let mut code: u32 = first as u32
                let mut consumed: usize = 6
                if code >= 0xD800 && code <= 0xDBFF {
                    if i + 12 > inner_length || inner.byte_at(i + 6) != 0x5C || inner.byte_at(i + 7) != 0x75 {
                        return von_fail(von_value_diagnostic("高代理项后缺少低代理项 \\u 转义", source_start + 1 + i, source_start + 7 + i))
                    }
                    let second: i32 = von_hex4(inner, i + 8)
                    if second < 0 || second < 0xDC00 || second > 0xDFFF {
                        return von_fail(von_value_diagnostic("低代理项码位非法", source_start + 7 + i, source_start + 13 + i))
                    }
                    code = 0x10000 + ((code - 0xD800) << 10) + (second as u32 - 0xDC00)
                    consumed = 12
                }
                else if code >= 0xDC00 && code <= 0xDFFF {
                    return von_fail(von_value_diagnostic("存在落单低代理项", source_start + 1 + i, source_start + 7 + i))
                }
                builder.append(code as char)
                i = i + consumed
            }
            else {
                match esc {
                    case 0x62: builder.append(0x08 as char); i = i + 2
                    case 0x66: builder.append(0x0C as char); i = i + 2
                    case 0x6E: builder.append('\n' as char); i = i + 2
                    case 0x72: builder.append('\r' as char); i = i + 2
                    case 0x74: builder.append('\t' as char); i = i + 2
                    case 0x22: builder.append('"' as char); i = i + 2
                    case 0x5C: builder.append('\\' as char); i = i + 2
                    case 0x2F: builder.append('/' as char); i = i + 2
                    else:
                        return von_fail(von_value_diagnostic("不支持的字符串转义序列", source_start + 1 + i, source_start + 3 + i))
                }
            }
        }
    }
    return von_fine(builder.build())
}

micro von_next(mut cursor: TokenStreamCursor<VonTokenKind>) -> Option<DataToken<VonTokenKind>> {
    return cursor.next_significant()
}

# 解析一个已经被调用方消费的 token，杜绝调用点先 next 探查再让值解析器重复 next。
private micro von_token_value(token: DataToken<VonTokenKind>, mut cursor: TokenStreamCursor<VonTokenKind>, source: TextSource) -> VonParseResult<VonValue> {
    match token.kind {
        case StringLiteral:
            match von_decode_string(von_source_slice(source, token), token.span.start) {
                case Fine(decoded):
                    return von_fine(von_text(decoded))
                case Fail(error):
                    return von_fail(error)
            }
        case NumberLiteral:
            return von_fine(von_number(von_source_slice(source, token)))
        case BooleanLiteral:
            return von_fine(von_flag(von_source_slice(source, token) == "true"))
        case Identifier:
            return von_fine(von_name(von_source_slice(source, token)))
        case LeftBrace:
            return von_parse_object(cursor, source)
        case LeftBracket:
            return von_parse_array(cursor, source)
        else:
            return von_fail(von_value_diagnostic("当前位置不能解析为 VON 值", token.span.start, von_token_stop(token)))
    }
}

private micro von_parse_value(mut cursor: TokenStreamCursor<VonTokenKind>, source: TextSource) -> VonParseResult<VonValue> {
    match von_next(cursor) {
        case Some(token):
            return von_token_value(token, cursor, source)
        case None:
            let eof: usize = source.byte_length
            return von_fail(von_value_diagnostic("当前位置不能解析为 VON 值", eof, eof + 1))
    }
}

private micro von_parse_field_name(source: TextSource, token: DataToken<VonTokenKind>) -> VonParseResult<utf8> {
    match token.kind {
        case Identifier:
            return von_fine(von_source_slice(source, token))
        case StringLiteral:
            return von_decode_string(von_source_slice(source, token), token.span.start)
        else:
            return von_fail(von_value_diagnostic("对象字段名必须是标识符或字符串", token.span.start, von_token_stop(token)))
    }
}

# 消费冒号与字段值并压入 fields；失败返回诊断，不在局部丢弃错误后继续。
private micro von_parse_object_member(mut cursor: TokenStreamCursor<VonTokenKind>, source: TextSource, key_token: DataToken<VonTokenKind>, mut fields: ArrayList<VonField>) -> Option<Diagnostic> {
    match von_parse_field_name(source, key_token) {
        case Fine(key):
            if key.length() == 0 {
                return Some(von_value_diagnostic("对象字段名不能为空", key_token.span.start, von_token_stop(key_token)))
            }
            match von_next(cursor) {
                case Some(colon) if von_kind_is_colon(colon.kind):
                    ()
                case Some(token):
                    return Some(von_value_diagnostic("对象字段名后缺少冒号", token.span.start, von_token_stop(token)))
                case None:
                    return Some(von_value_diagnostic("对象字段名后缺少冒号", key_token.span.start, von_token_stop(key_token)))
            }
            match von_parse_value(cursor, source) {
                case Fine(parsed):
                    fields.push(new_von_field(key, parsed))
                    return None
                case Fail(error):
                    return Some(error)
            }
        case Fail(error):
            return Some(error)
    }
}

private micro von_parse_object(mut cursor: TokenStreamCursor<VonTokenKind>, source: TextSource) -> VonParseResult<VonValue> {
    let mut fields: ArrayList<VonField> = ArrayList::new(0)
    match von_next(cursor) {
        case Some(close) if von_kind_is_right_brace(close.kind):
            return von_fine(von_object(fields.to_array()))
        case Some(key_token):
            let first_error: Option<Diagnostic> = von_parse_object_member(cursor, source, key_token, fields)
            match first_error {
                case Some(error):
                    return von_fail(error)
                case None:
                    ()
            }
        case None:
            return von_fail(new_von_diagnostic("对象缺少结束大括号", source.byte_length, source.byte_length + 1))
    }
    let mut running: bool = true
    while running {
        match von_next(cursor) {
            case Some(comma) if von_kind_is_comma(comma.kind):
                match von_next(cursor) {
                    # VON 允许尾逗号（仓库真实 legion.von 与 locale 文件大量使用）；
                    # 但不允许孤立逗号 {,} 或连续逗号，后者进入字段名分支报错。
                    case Some(close) if von_kind_is_right_brace(close.kind):
                        running = false
                    case Some(key_token):
                        let error: Option<Diagnostic> = von_parse_object_member(cursor, source, key_token, fields)
                        match error {
                            case Some(diagnostic):
                                return von_fail(diagnostic)
                            case None:
                                ()
                        }
                    case None:
                        return von_fail(new_von_diagnostic("对象缺少结束大括号", source.byte_length, source.byte_length + 1))
                }
            case Some(close) if von_kind_is_right_brace(close.kind):
                running = false
            case Some(token):
                return von_fail(von_value_diagnostic("对象字段后缺少逗号或结束大括号", token.span.start, von_token_stop(token)))
            case None:
                return von_fail(new_von_diagnostic("对象缺少结束大括号", source.byte_length, source.byte_length + 1))
        }
    }
    return von_fine(von_object(fields.to_array()))
}

private micro von_parse_array(mut cursor: TokenStreamCursor<VonTokenKind>, source: TextSource) -> VonParseResult<VonValue> {
    let mut items: ArrayList<VonValue> = ArrayList::new(0)
    match von_next(cursor) {
        case Some(close) if von_kind_is_right_bracket(close.kind):
            return von_fine(von_array(items.to_array()))
        case Some(first):
            match von_token_value(first, cursor, source) {
                case Fine(parsed):
                    items.push(parsed)
                case Fail(error):
                    return von_fail(error)
            }
        case None:
            return von_fail(new_von_diagnostic("数组缺少结束方括号", source.byte_length, source.byte_length + 1))
    }
    let mut running: bool = true
    while running {
        match von_next(cursor) {
            case Some(comma) if von_kind_is_comma(comma.kind):
                match von_next(cursor) {
                    case Some(close) if von_kind_is_right_bracket(close.kind):
                        running = false
                    case Some(next_token):
                        match von_token_value(next_token, cursor, source) {
                            case Fine(parsed):
                                items.push(parsed)
                            case Fail(error):
                                return von_fail(error)
                        }
                    case None:
                        return von_fail(new_von_diagnostic("数组缺少结束方括号", source.byte_length, source.byte_length + 1))
                }
            case Some(close) if von_kind_is_right_bracket(close.kind):
                running = false
            case Some(token):
                return von_fail(von_value_diagnostic("数组元素后缺少逗号或结束方括号", token.span.start, von_token_stop(token)))
            case None:
                return von_fail(new_von_diagnostic("数组缺少结束方括号", source.byte_length, source.byte_length + 1))
        }
    }
    return von_fine(von_array(items.to_array()))
}

micro parse_von_tokens(stream: TokenStream<VonTokenKind>, source: TextSource) -> VonParseResult<VonValue> {
    let mut cursor: TokenStreamCursor<VonTokenKind> = token_stream_cursor(stream)
    match von_parse_value(cursor, source) {
        case Fine(parsed):
            match von_next(cursor) {
                case Some(tail) if !von_kind_is_end_of_file(tail.kind):
                    return von_fail(von_value_diagnostic("VON 文档尾部存在多余内容", tail.span.start, von_token_stop(tail)))
                else:
                    return von_fine(parsed)
            }
        case Fail(error):
            return von_fail(error)
    }
}

micro parse_von(snapshot: TextSource) -> VonParseResult<VonValue> {
    match lex_von(snapshot) {
        case Fine(stream):
            return parse_von_tokens(stream, snapshot)
        case Fail(error):
            return von_fail(error)
    }
}