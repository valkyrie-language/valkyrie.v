namespace template;

using std.diagnostic::{Span};

# writer 边界（合同 §9.4）：渲染 / 装配只产内存 chunk；经 writer 抽象输出时，
# 失败携带资源身份、操作身份、span 与底层 cause。核心不得直写宿主文件系统。
#
# host writer 合同为 [host_contract] 绑定槽；无 provider 的目标在链接期结构化
# 失败。cause 的 owner 是 provider，核心不解释、不映射底层错误码。

# writer 失败归因：资源身份 + 操作身份 + span + provider 底层 cause。
structure TemplateWriteFailure {
    resource: TemplateResourceId
    operation: TemplateOperationId
    span: Span
    cause: i64
}

micro template_write_failure(resource: TemplateResourceId, operation: TemplateOperationId, span: Span, cause: i64) -> TemplateWriteFailure {
    return TemplateWriteFailure {
        resource: resource,
        operation: operation,
        span: span,
        cause: cause
    }
}

# 操作身份序号：render / assemble / include / macro / filter 等操作归因。
micro template_operation_id(ordinal: i64) -> TemplateOperationId {
    return TemplateOperationId { value: ordinal }
}

# 内存 chunk：渲染段的纯内存产出形态（未经 host writer 输出时的默认载体）。
structure TemplateWriterChunk {
    text: utf8
}

micro template_writer_chunk(text: utf8) -> TemplateWriterChunk {
    return TemplateWriterChunk { text: text }
}

# 写入 handle 的不透明字节；返回写入字节数，负值为宿主错误（由 provider 映射）。
[host_contract]
micro template_host_writer_write(handle: i64, data: [u8]) -> i64

# 关闭 writer 句柄（幂等；0 成功，负值为宿主错误）。
[host_contract]
micro template_host_writer_close(handle: i64) -> i64
