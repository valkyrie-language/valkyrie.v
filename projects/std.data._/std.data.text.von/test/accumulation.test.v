namespace std.data.text.von;

using std.data.{new_data_source_identity};
using std.data.text.{TextSource, token_stream_length, token_stream_token_at, text_source_new, text_source_for_label};
using std.types.{Option, Some, None};

# 累积合同回归：词法/解析器曾以裸 `push` 丢弃累积更新，产出仅含 EOF 的
# token 流与空对象/空数组。本套件钉死 token 数量与字段/元素保真。

[test]
micro test_von_lex_emits_all_tokens() -> unit {
    let source: TextSource = text_source_new(new_data_source_identity(72, "von.test"), 0, "{a:1}")
    match lex_von(source) {
        case Fine(stream):
            if token_stream_length(stream) != 6 {
                panic("词法必须产出全部标记与 EOF，不得只剩 EOF")
            }
            let first = token_stream_token_at(stream, 0)
            let last = token_stream_token_at(stream, 5)
            if first.is_none() || first.unwrap().kind != LeftBrace {
                panic("首 token 必须是左大括号")
            }
            if last.is_none() || last.unwrap().kind != EndOfFile {
                panic("末 token 必须是 EOF")
            }
        case Fail(error):
            panic("合法 VON 词法不应失败")
    }
}

[test]
micro test_von_parse_object_keeps_fields() -> unit {
    match parse_von(text_source_for_label("von.test:object", 0, "{a:1}")) {
        case Fine(value):
            match value {
                case Object(fields):
                    if fields.length() != 1 {
                        panic("对象字段必须完整保留")
                    }
                    if fields[0].name != "a" {
                        panic("字段名不符")
                    }
                else:
                    panic("必须以对象解析")
            }
        case Fail(error):
            panic("合法 VON 对象不应失败")
    }
}

[test]
micro test_von_parse_array_keeps_items() -> unit {
    match parse_von(text_source_for_label("von.test:array", 0, "[1, 2, 3]")) {
        case Fine(value):
            match value {
                case Array(items):
                    if items.length() != 3 {
                        panic("数组元素必须完整保留")
                    }
                else:
                    panic("必须以数组解析")
            }
        case Fail(error):
            panic("合法 VON 数组不应失败")
    }
}
