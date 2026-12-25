namespace template;

using std.diagnostic::{Diagnostic, diagnostic_code};
using std.data::{DataOutcome, data_outcome_diagnostics, data_outcome_value_or};
using std.data.text.template::{TemplateDocument, TemplateExpression, TemplateNode};

# T01 变量三态分离：缺失 / 显式 null / 空串（§9.4 TemplateResolved；§9.6.1 伪字符串符号）。
#
# 独立 expected 来自合同：
#   - 缺失：present=false，value=NullValue；strict_undefined 开启产 `template.render.undefined_variable`；
#   - 显式 null：present=true，value=NullValue；
#   - 空串：present=true，value=TextValue("")；
# 不得用 NullValue 兼作缺失。本轮盲改：未构建、未装载，运行证据 blocked。

[test]
micro test_contract_t01_resolved_missing_null_empty() -> unit {
    let context: TemplateValue = template_object([
        template_field("name", template_text("world")),
        template_field("opt", template_null()),
        template_field("blank", template_text(""))
    ])

    let present: TemplateResolved = template_object_get_resolved(context, "name")
    if !template_resolved_is_present(present) {
        panic("present text must resolve present")
    }

    let explicit_null: TemplateResolved = template_object_get_resolved(context, "opt")
    if !template_resolved_is_present(explicit_null) {
        panic("explicit null must resolve present")
    }
    if !template_values_equal(explicit_null.value, template_null()) {
        panic("explicit null value must be NullValue")
    }

    let empty: TemplateResolved = template_object_get_resolved(context, "blank")
    if !template_resolved_is_present(empty) {
        panic("empty string must resolve present")
    }
    if !template_values_equal(empty.value, template_text("")) {
        panic("empty string value must be TextValue(\"\")")
    }

    let missing: TemplateResolved = template_object_get_resolved(context, "absent")
    if !template_resolved_is_missing(missing) {
        panic("absent field must resolve missing")
    }
}

[test]
micro test_contract_t01_strict_undefined() -> unit {
    let expressions: [TemplateExpression] = [identifier("absent")]
    let body: [TemplateNode] = [interpolation(0)]

    let strict: TemplateRenderSettings = TemplateRenderSettings { strict_undefined: true, max_depth: 64 }
    let strict_outcome: DataOutcome<utf8> = template_render(
        TemplateDocument { body: body, expressions: expressions }, template_object([]), strict)
    let diagnostics: [Diagnostic] = data_outcome_diagnostics(strict_outcome)
    if diagnostics.length() == 0 {
        panic("strict undefined must register a diagnostic")
    }
    if diagnostic_code(diagnostics⁅0⁆.unwrap()) != "template.render.undefined_variable" {
        panic("undefined_variable diagnostic code expected")
    }

    let loose_outcome: DataOutcome<utf8> = template_render(
        TemplateDocument { body: body, expressions: expressions }, template_object([]), template_default_render_settings())
    if data_outcome_diagnostics(loose_outcome).length() != 0 {
        panic("loose missing must not register a diagnostic")
    }
    if data_outcome_value_or(loose_outcome, "") != "" {
        panic("loose missing identifier renders empty string")
    }
}
