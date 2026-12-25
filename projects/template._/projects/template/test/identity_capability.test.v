namespace template;

using std.diagnostic::{Diagnostic, new_span};

# 合同身份、实体 newtype、资源能力面、诊断记录与 writer 失败归因独立断言。
# expected 为人工定义，不由实现输出反推。

[test]
micro test_contract_identity_frozen_facts() -> unit {
    let identity: TemplateContractIdentity = template_contract_identity()
    if identity.namespace != "/v0/template" {
        panic("contract namespace mismatch")
    }
    if identity.contract_revision != 1 {
        panic("contract revision mismatch")
    }
    if identity.serialization_version != 1 {
        panic("serialization version mismatch")
    }
    if template_contract_namespace() != "/v0/template" {
        panic("contract namespace accessor mismatch")
    }
    if template_contract_revision() != 1 {
        panic("contract revision accessor mismatch")
    }
    if template_serialization_version() != 1 {
        panic("serialization version accessor mismatch")
    }
}

[test]
micro test_entity_newtype_ids() -> unit {
    let resource: TemplateResourceId = TemplateResourceId { value: 7 }
    if resource.value != 7 {
        panic("resource id value mismatch")
    }
    let symbol: TemplateSymbolId = TemplateSymbolId { value: 11 }
    if symbol.value != 11 {
        panic("symbol id value mismatch")
    }
    let operation: TemplateOperationId = TemplateOperationId { value: 3 }
    if operation.value != 3 {
        panic("operation id value mismatch")
    }
}

[test]
micro test_resource_capabilities_projections() -> unit {
    let full: TemplateResourceCapabilities = template_resource_capabilities_full()
    if !template_resource_can_read(full) || !template_resource_can_list(full) || !template_resource_can_stat(full) {
        panic("full capabilities must expose all abilities")
    }
    let none: TemplateResourceCapabilities = template_resource_capabilities_none()
    if template_resource_can_read(none) || template_resource_can_list(none) || template_resource_can_stat(none) {
        panic("no-capability declaration must fail closed")
    }
    let partial: TemplateResourceCapabilities = template_resource_capabilities(true, false, true)
    if !template_resource_can_read(partial) || template_resource_can_list(partial) || !template_resource_can_stat(partial) {
        panic("partial capability projection mismatch")
    }
}

[test]
micro test_diagnostic_record_carries_resource_and_diagnostic() -> unit {
    let diagnostic: Diagnostic = template_diagnostic(RenderUndefinedVariable, new_span(0, 0))
    let record: TemplateDiagnosticRecord = template_diagnostic_record(TemplateResourceId { value: 4 }, diagnostic)
    if record.resource.value != 4 {
        panic("diagnostic record resource identity mismatch")
    }
    if record.diagnostic.code != "template.render.undefined_variable" {
        panic("diagnostic record diagnostic code mismatch")
    }
}

[test]
micro test_write_failure_carries_attribution() -> unit {
    let failure: TemplateWriteFailure = template_write_failure(
        TemplateResourceId { value: 4 },
        template_operation_id(3),
        new_span(5, 9),
        42
    )
    if failure.resource.value != 4 {
        panic("write failure resource mismatch")
    }
    if failure.operation.value != 3 {
        panic("write failure operation mismatch")
    }
    if failure.span.start != 5 || failure.span.end != 9 {
        panic("write failure span mismatch")
    }
    if failure.cause != 42 {
        panic("write failure cause mismatch")
    }
}
