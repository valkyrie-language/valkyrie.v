namespace template;

# 转义上下文独立断言：HtmlText / HtmlAttribute / UrlComponent / PlainText 各按
# 安全语义实现；template_escape_html 是 HtmlText 投影。expected 为人工定义，
# 不由实现输出反推。

[test]
micro test_escape_html_text_context() -> unit {
    let quote: utf8 = std::text::encode_char_as_utf8('"')
    let escaped: utf8 = template_escape_with("<b>&" + quote, HtmlText)
    if escaped != "&lt;b&gt;&amp;&quot;" {
        panic("HtmlText escape mismatch")
    }
}

[test]
micro test_escape_html_attribute_context() -> unit {
    let quoted: utf8 = template_escape_with(std::text::encode_char_as_utf8('"'), HtmlAttribute)
    if quoted != "&quot;" {
        panic("HtmlAttribute must escape double quote")
    }
    let apostrophe: utf8 = template_escape_with(std::text::encode_char_as_utf8('\''), HtmlAttribute)
    if apostrophe != "&#x27;" {
        panic("HtmlAttribute must escape apostrophe")
    }
}

[test]
micro test_escape_url_component_context() -> unit {
    let encoded: utf8 = template_escape_with("a b/~", UrlComponent)
    if encoded != "a%20b%2F~" {
        panic("UrlComponent percent-encode mismatch")
    }
}

[test]
micro test_escape_plain_text_context_unchanged() -> unit {
    let text: utf8 = "a <b> & c"
    if template_escape_with(text, PlainText) != text {
        panic("PlainText must not alter text")
    }
}

[test]
micro test_escape_html_is_html_text_projection() -> unit {
    let quote: utf8 = std::text::encode_char_as_utf8('"')
    let text: utf8 = "<b>&" + quote
    if template_escape_html(text) != template_escape_with(text, HtmlText) {
        panic("template_escape_html must be HtmlText projection")
    }
}
