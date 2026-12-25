namespace template;

using std.diagnostic::{Diagnostic, Span, new_span, diagnostic_code};

# T03 诊断资源身份 + span（§9.4 TemplateDiagnosticRecord / TemplateResourceId；§9.6.6）。
#
# 独立 expected 来自合同：
#   - 诊断记录外层携带 TemplateResourceId，内层为 std.diagnostic.Diagnostic
#     （code / severity / message / span）；
#   - 资源身份与 span 必须随诊断保留，不得由下游按路径文本猜测。
# 本轮盲改：未构建、未装载，运行证据 blocked。

[test]
micro test_contract_t03_diagnostic_record_identity() -> unit {
    let span: Span = new_span(3, 9)
    let diagnostic: Diagnostic = template_diagnostic(RenderUndefinedVariable, span)
    let resource: TemplateResourceId = TemplateResourceId { value: 12 }
    let record: TemplateDiagnosticRecord = template_diagnostic_record(resource, diagnostic)

    if record.resource.value != 12 {
        panic("resource identity must be preserved on the record")
    }
    if diagnostic_code(record.diagnostic) != "template.render.undefined_variable" {
        panic("diagnostic code must be preserved")
    }
    if record.diagnostic.span.start != 3 || record.diagnostic.span.end != 9 {
        panic("diagnostic span must be preserved")
    }
    if record.diagnostic.message.length() == 0 {
        panic("diagnostic message must not be empty")
    }
}
