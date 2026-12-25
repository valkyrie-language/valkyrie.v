namespace template;

using std.data::{DataOutcome, data_outcome_diagnostics, data_outcome_value_or};
using std.data.text.template::{TemplateDocument, TemplateExpression, TemplateNode};

# T02 转义上下文：HtmlText / HtmlAttribute / UrlComponent / PlainText 与 safe text
# （§9.4 TemplateEscapeContext / template_escape_with；§9.6.1）。
#
# 独立 expected 来自合同：
#   - 上下文是结构类型（枚举），不得以 bool/数字参数选择；
#   - HtmlText 转义 `& < >`；HtmlAttribute 额外转义引号；UrlComponent 百分号编码；
#     PlainText 原样；SafeTextValue 插值不再二次转义。
# 本轮盲改：未构建、未装载，运行证据 blocked。

[test]
micro test_contract_t02_escape_contexts() -> unit {
    if template_escape_with("<a>&", HtmlText) != "&lt;a&gt;&amp;" {
        panic("HtmlText escape mismatch")
    }
    if template_escape_with("\"x\"", HtmlAttribute) != "&quot;x&quot;" {
        panic("HtmlAttribute quote escape mismatch")
    }
    if template_escape_with("a b", UrlComponent) != "a%20b" {
        panic("UrlComponent percent-encoding mismatch")
    }
    if template_escape_with("~a-z_0.", UrlComponent) != "~a-z_0." {
        panic("UrlComponent unreserved must pass through")
    }
    if template_escape_with("<b>", PlainText) != "<b>" {
        panic("PlainText must render raw")
    }
    # HtmlText 投影与旧入口一致。
    if template_escape_html("<b>") != template_escape_with("<b>", HtmlText) {
        panic("HtmlText projection mismatch")
    }
}

[test]
micro test_contract_t02_safe_text_skips_escape() -> unit {
    let context: TemplateValue = template_object([
        template_field("raw", template_safe_text("<b>&"))
    ])
    let expressions: [TemplateExpression] = [identifier("raw")]
    let body: [TemplateNode] = [interpolation(0)]
    let outcome: DataOutcome<utf8> = template_render(
        TemplateDocument { body: body, expressions: expressions }, context, template_default_render_settings())
    if data_outcome_diagnostics(outcome).length() != 0 {
        panic("safe text render must not register diagnostics")
    }
    if data_outcome_value_or(outcome, "") != "<b>&" {
        panic("SafeTextValue must skip re-escaping")
    }
}
