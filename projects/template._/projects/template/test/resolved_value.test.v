namespace template;

using std.diagnostic::{Diagnostic, diagnostic_code};
using std.data::{DataOutcome, data_outcome_diagnostics, data_outcome_value_or};
using std.data.text.template::{Identifier, InterpolationNode, TemplateDocument, TemplateExpression, TemplateNode};

# 三态分离独立断言：缺失（present=false）、显式 null（present=true, NullValue）、
# 空串（present=true, TextValue("")）互不混淆；strict_undefined 只在缺失时报
# undefined_variable。expected 为人工定义。

micro resolved_render(body: [TemplateNode], expressions: [TemplateExpression], context: TemplateValue, strict: bool) -> DataOutcome<utf8> {
    let document: TemplateDocument = TemplateDocument { body: body, expressions: expressions }
    let settings: TemplateRenderSettings = TemplateRenderSettings { strict_undefined: strict, max_depth: 64 }
    return template_render(document, context, settings)
}

[test]
micro test_resolved_separates_missing_null_empty() -> unit {
    let context: TemplateValue = template_object([
        template_field("explicit_null", template_null()),
        template_field("empty", template_text(""))
    ])

    let null_resolved: TemplateResolved = template_object_get_resolved(context, "explicit_null")
    if !null_resolved.present {
        panic("explicit null must be present")
    }
    match null_resolved.value {
        case NullValue:
            ()
        else:
            panic("explicit null value must be NullValue")
    }

    let empty_resolved: TemplateResolved = template_object_get_resolved(context, "empty")
    if !empty_resolved.present {
        panic("empty string must be present")
    }
    if template_stringify(empty_resolved.value) != "" {
        panic("empty string value mismatch")
    }

    let missing_resolved: TemplateResolved = template_object_get_resolved(context, "missing")
    if missing_resolved.present {
        panic("missing field must be absent")
    }
}

[test]
micro test_strict_undefined_reports_only_missing() -> unit {
    let expressions: [TemplateExpression] = [Identifier { name: "missing" }]
    let body: [TemplateNode] = [InterpolationNode { expression: 0 }]
    let outcome: DataOutcome<utf8> = resolved_render(body, expressions, template_object([]), true)
    let diagnostics: [Diagnostic] = data_outcome_diagnostics(outcome)
    if diagnostics.length() == 0 {
        panic("strict missing variable must register undefined_variable")
    }
    if diagnostic_code(diagnostics⁅0⁆.unwrap()) != "template.render.undefined_variable" {
        panic("undefined_variable diagnostic expected")
    }
}

[test]
micro test_explicit_null_not_undefined() -> unit {
    let context: TemplateValue = template_object([template_field("n", template_null())])
    let expressions: [TemplateExpression] = [Identifier { name: "n" }]
    let body: [TemplateNode] = [InterpolationNode { expression: 0 }]
    let outcome: DataOutcome<utf8> = resolved_render(body, expressions, context, false)
    let diagnostics: [Diagnostic] = data_outcome_diagnostics(outcome)
    if diagnostics.length() != 0 {
        panic("explicit null must not register undefined_variable")
    }
    if data_outcome_value_or(outcome, "") != "" {
        panic("explicit null renders as empty string")
    }
}

[test]
micro test_empty_string_not_undefined() -> unit {
    let context: TemplateValue = template_object([template_field("e", template_text(""))])
    let expressions: [TemplateExpression] = [Identifier { name: "e" }]
    let body: [TemplateNode] = [InterpolationNode { expression: 0 }]
    let outcome: DataOutcome<utf8> = resolved_render(body, expressions, context, false)
    let diagnostics: [Diagnostic] = data_outcome_diagnostics(outcome)
    if diagnostics.length() != 0 {
        panic("empty string must not register undefined_variable")
    }
    if data_outcome_value_or(outcome, "") != "" {
        panic("empty string renders as empty string")
    }
}

[test]
micro test_non_strict_missing_renders_empty() -> unit {
    let expressions: [TemplateExpression] = [Identifier { name: "missing" }]
    let body: [TemplateNode] = [InterpolationNode { expression: 0 }]
    let outcome: DataOutcome<utf8> = resolved_render(body, expressions, template_object([]), false)
    let diagnostics: [Diagnostic] = data_outcome_diagnostics(outcome)
    if diagnostics.length() != 0 {
        panic("non-strict missing must not register diagnostics")
    }
    if data_outcome_value_or(outcome, "") != "" {
        panic("non-strict missing renders as empty string")
    }
}
