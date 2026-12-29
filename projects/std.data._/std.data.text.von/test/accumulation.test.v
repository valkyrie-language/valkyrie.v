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
                case Sequence(items):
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

private micro expect_von_rejected(text: utf8, label: utf8) -> unit {
    match parse_von(text_source_for_label(label, 0, text)) {
        case Fine(value):
            panic("非法 VON 输入不应解析成功")
        case Fail(error):
            if error.span.end <= error.span.start {
                panic("VON 失败诊断必须给出非空半开区间")
            }
    }
}

[test]
micro test_von_single_string_array_not_swallowed() -> unit {
    match parse_von(text_source_for_label("von.test:single-string", 0, "members: [\"app\"]")) {
        case Fine(value):
            match value {
                case Object(fields):
                    if fields.length() != 1 || fields[0].name != "members" {
                        panic("members 字段必须保留")
                    }
                    match fields[0].value {
                        case Sequence(items):
                            if items.length() != 1 {
                                panic("单元素字符串数组必须恰有一个元素，不得被吞成右括号")
                            }
                            match items[0] {
                                case Text(text):
                                    if text != "app" {
                                        panic("数组首元素必须是 app")
                                    }
                                else:
                                    panic("数组首元素必须是字符串 Text")
                            }
                        else:
                            panic("members 值必须是数组")
                    }
                else:
                    panic("根值必须是对象")
            }
        case Fail(error):
            panic("合法 members 数组不应失败")
    }
}

[test]
micro test_von_utf8_and_unicode_escape_strings() -> unit {
    let source_text: utf8 = "{ \"中文名😀\": \"值🚀\", ascii: \"\\u4E2D\\u6587\\uD83D\\uDE00\" }"
    match parse_von(text_source_for_label("von.test:utf8", 0, source_text)) {
        case Fine(value):
            match value {
                case Object(fields):
                    if fields.length() != 2 || fields[0].name != "中文名😀" {
                        panic("中文与 emoji 字段名必须按 UTF-8 码点保真")
                    }
                    match fields[0].value {
                        case Text(text):
                            if text != "值🚀" {
                                panic("非 ASCII 字符串值必须保真")
                            }
                        else:
                            panic("字段 0 必须是文本值")
                    }
                    match fields[1].value {
                        case Text(text):
                            if text != "中文😀" {
                                panic("\\uXXXX 与代理对转义必须合成目标 Unicode 文本")
                            }
                        else:
                            panic("字段 1 必须是文本值")
                    }
                else:
                    panic("UTF-8 用例根值必须是对象")
            }
        case Fail(error):
            panic("UTF-8 与 Unicode 转义合法输入不应失败")
    }
}

[test]
micro test_von_array_objects_and_trailing_comma() -> unit {
    match parse_von(text_source_for_label("von.test:build", 0, "build: [{kind: \"bin\"}, {kind: \"lib\"},], tail: [1,], ")) {
        case Fine(value):
            match value {
                case Object(fields):
                    if fields.length() != 2 {
                        panic("数组尾部逗号后对象字段必须继续解析")
                    }
                    match fields[0].value {
                        case Sequence(items):
                            if items.length() != 2 {
                                panic("build 数组两个对象元素必须全部保留")
                            }
                        else:
                            panic("build 必须是数组")
                    }
                else:
                    panic("根值必须是对象")
            }
        case Fail(error):
            panic("VON 尾逗号是真实 manifest 既有语法，不应失败")
    }
}

[test]
micro test_von_illegal_commas_missing_closers_and_trailing_text() -> unit {
    expect_von_rejected("[,1]", "von.test:leading-comma")
    expect_von_rejected("[1,,2]", "von.test:double-comma")
    expect_von_rejected("[1 2]", "von.test:missing-comma")
    expect_von_rejected("{,a: 1}", "von.test:object-leading-comma")
    expect_von_rejected("{\"a\" 1}", "von.test:missing-colon")
    expect_von_rejected("[1, 2", "von.test:missing-bracket")
    expect_von_rejected("{a: 1", "von.test:missing-brace")
    expect_von_rejected("[1] trailing", "von.test:trailing-content")
    expect_von_rejected("\"unterminated", "von.test:unterminated-string")
    expect_von_rejected("\"bad\\qescape\"", "von.test:bad-escape")
}
