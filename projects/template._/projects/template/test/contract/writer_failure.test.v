namespace template;

using std.diagnostic::{Span, new_span};

# T05 writer 失败归因（§9.4 TemplateWriteFailure / TemplateOperationId；§9.6.3）。
#
# 独立 expected 来自合同：
#   - 渲染/装配只产内存 chunk；经 writer 抽象输出时，失败携带
#     TemplateResourceId + TemplateOperationId + Span + provider 底层 cause；
#   - cause 的 owner 是 provider，核心不解释、不映射底层错误码；
#   - host writer 为 [host_contract] 绑定槽；无 provider 目标在链接期结构化失败。
# 本轮盲改：未构建、未装载，运行证据 blocked；本测试不调用 host writer 槽。

[test]
micro test_contract_t05_write_failure_fields_preserved() -> unit {
    let resource: TemplateResourceId = TemplateResourceId { value: 4 }
    let operation: TemplateOperationId = template_operation_id(7)
    let span: Span = new_span(2, 10)
    let failure: TemplateWriteFailure = template_write_failure(resource, operation, span, 42)

    if failure.resource.value != 4 {
        panic("failure resource identity must be preserved")
    }
    if failure.operation.value != 7 {
        panic("failure operation identity must be preserved")
    }
    if failure.span.start != 2 || failure.span.end != 10 {
        panic("failure span must be preserved")
    }
    if failure.cause != 42 {
        panic("failure cause must be preserved verbatim")
    }
}

[test]
micro test_contract_t05_in_memory_chunk_is_default_carrier() -> unit {
    let chunk: TemplateWriterChunk = template_writer_chunk("rendered")
    if chunk.text != "rendered" {
        panic("in-memory chunk must carry the rendered text")
    }
}
