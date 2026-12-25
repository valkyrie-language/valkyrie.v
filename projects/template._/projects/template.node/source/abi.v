namespace template.node;

using template.node;
using template;
using std.diagnostic::{Diagnostic, Severity, Span, span_is_well_formed};

# ──────────────────────────────────────────────────────────────────────────
# 绑定边界类型：句柄、取消令牌、结构化错误与诊断投影。
#
# 本文件只承载绑定面身份与投影，不复制核心诊断码表；核心诊断事实只经
# `node_template_diagnostic_from_core` 从 Diagnostic 投影。
# ──────────────────────────────────────────────────────────────────────────

# ── 句柄 ──────────────────────────────────────────────────────────────────

# 宿主会话句柄身份。value 是绑定面本地槽位号，不是核心资源身份；
# 核心 TemplateResourceId / TemplateSymbolId 由 template 核心拥有，不进本类型。
structure NodeHandleId {
    value: i64
}

enums NodeSlotStatus {
    Live
    Released
}

structure NodeHandleSlot {
    id: i64
    status: NodeSlotStatus
}

structure NodeHandleTable {
    slots: [NodeHandleSlot]
    next_id: i64
}

structure NodeHandleAlloc {
    table: NodeHandleTable
    handle: i64
}

micro node_handle_table_new() -> NodeHandleTable {
    return NodeHandleTable { slots: [], next_id: 1 }
}

micro node_handle_table_find(table: NodeHandleTable, handle: i64) -> usize? {
    let mut index: usize = 0
    while index < table.slots.length() {
        if table.slots⁅index⁆.id == handle {
            return index
        }
        index = index + 1
    }
    return null
}

micro node_slot_status_is_live(status: NodeSlotStatus) -> bool {
    match status {
        case Live: true
        case Released: false
    }
}

micro node_handle_table_allocate(table: NodeHandleTable) -> Result<NodeHandleAlloc, NodeBindingFault> {
    let handle: i64 = table.next_id
    let entry: NodeHandleSlot = NodeHandleSlot { id: handle, status: Live }
    let next_table: NodeHandleTable = NodeHandleTable { slots: push(table.slots, entry), next_id: table.next_id + 1 }
    return Fine(NodeHandleAlloc { table: next_table, handle: handle })
}

micro node_handle_table_release(table: NodeHandleTable, handle: i64) -> Result<NodeHandleTable, NodeBindingFault> {
    let found: usize? = node_handle_table_find(table, handle)
    match found {
        case Some(index):
            if !node_slot_status_is_live(table.slots⁅index⁆.status) {
                return Fail(AlreadyReleased { handle: handle })
            }
            let mut released: NodeHandleSlot = table.slots⁅index⁆
            released.status = Released
            let mut slots: [NodeHandleSlot] = []
            let mut cursor: usize = 0
            while cursor < table.slots.length() {
                if cursor == index {
                    slots = push(slots, released)
                } else {
                    slots = push(slots, table.slots⁅cursor⁆)
                }
                cursor = cursor + 1
            }
            return Fine(NodeHandleTable { slots: slots, next_id: table.next_id })
        case None:
            return Fail(InvalidHandle { handle: handle })
    }
}

micro node_handle_table_status(table: NodeHandleTable, handle: i64) -> Result<NodeSlotStatus, NodeBindingFault> {
    let found: usize? = node_handle_table_find(table, handle)
    match found {
        case Some(index):
            return Fine(table.slots⁅index⁆.status)
        case None:
            return Fail(InvalidHandle { handle: handle })
    }
}

# ── 取消令牌 ──────────────────────────────────────────────────────────────

structure NodeCancelToken {
    value: i64
}

enums NodeCancelState {
    Active
    Cancelled
}

micro node_cancel_is_cancelled(state: NodeCancelState) -> bool {
    match state {
        case Active: false
        case Cancelled: true
    }
}

# ── 绑定层错误 ─────────────────────────────────────────────────────────────

enums NodeErrorOrigin {
    Core
    Host
    Adapter
    Binding
}

# 绑定面导出身份：枚举即导出名集合；故障投影携带枚举，不用名字串做身份。
enums NodeExportId {
    ContractNamespace
    ContractStatus
    ContractRevision
    SerializationVersion
    RegistryHasFilter
    RegistryHasFunction
    RegistryHasTest
    RenderStatus
    AssembleStatus
    CancelStateIsCancelled
}

# 合同身份探测失败字段：命名空间 / 修订号 / 序列化版本号。
enums NodeContractField {
    Namespace
    Revision
    SerializationVersion
}

unite NodeBindingFault {
    [constructor]
    AlreadyReleased {
        handle: i64
    }
    [constructor]
    InvalidHandle {
        handle: i64
    }
    [constructor]
    Cancelled {
        token: i64
    }
    [constructor]
    ExportMissing {
        export: NodeExportId
    }
    [constructor]
    CapabilityMissing {
        flag: i64
    }
    [constructor]
    ContractStatusInvalid {
        field: NodeContractField
    }
    [constructor]
    DiagnosticFault {
        code: utf8
    }
}

# 边界错误形态：扁平标量字段。core_code 仅在 has_core_code = true 时有效；
# 资源身份进 identity，操作身份进 operation；缺席位由核心记录 / 失败包装的
# 存在性标志决定，绑定层不补默认值、不靠下游猜。
structure NodeError {
    core_code: i64
    has_core_code: bool
    cause: i64
    identity: i64
    has_identity: bool
    operation: i64
    has_operation: bool
    span_start: i64
    span_end: i64
    has_span: bool
    origin: NodeErrorOrigin
}

micro node_error_binding() -> NodeError {
    return NodeError {
        core_code: 0,
        has_core_code: false,
        cause: 0,
        identity: 0,
        has_identity: false,
        operation: 0,
        has_operation: false,
        span_start: 0,
        span_end: 0,
        has_span: false,
        origin: Binding
    }
}

# 合同身份接线探测：命名空间非空、修订号为正、序列化版本号为正。
# 任一不满足返回对应结构化故障；不恒报同一码，不与核心事实字面量比较。
micro node_contract_identity_is_wired() -> Result<unit, NodeBindingFault> {
    if template_contract_namespace().length() == 0 {
        return Fail(ContractStatusInvalid { field: Namespace })
    }
    if template_contract_revision() <= 0 {
        return Fail(ContractStatusInvalid { field: Revision })
    }
    if template_serialization_version() <= 0 {
        return Fail(ContractStatusInvalid { field: SerializationVersion })
    }
    return Fine(unit)
}

# 合同身份探测失败字段 → 局部故障码段（3011–3013）。
micro node_contract_field_code(field: NodeContractField) -> i64 {
    match field {
        case Namespace: 3011
        case Revision: 3012
        case SerializationVersion: 3013
    }
}

# ── 诊断投影 ──────────────────────────────────────────────────────────────

# 边界诊断形态：code / message / 严重度码 / span 来自核心 Diagnostic；
# resource 身份来自 TemplateDiagnosticRecord 外层包装。
structure NodeTemplateDiagnostic {
    resource: i64
    has_resource: bool
    code: utf8
    message: utf8
    severity: i64
    span_start: i64
    span_end: i64
    has_span: bool
}

micro node_severity_code(severity: Severity) -> i64 {
    match severity {
        case Info: 0
        case Warning: 1
        case Error: 2
    }
}

# 核心 Diagnostic → 边界诊断。span 零宽哨兵 0..0 记为无 span；
# 不把核心消息文本二次拼接，不替下游补资源身份。
micro node_template_diagnostic_from_core(diagnostic: Diagnostic) -> NodeTemplateDiagnostic {
    let span: Span = diagnostic.span
    let has_span: bool = span_is_well_formed(span) && (span.start != 0 || span.end != 0)
    return NodeTemplateDiagnostic {
        resource: 0,
        has_resource: false,
        code: diagnostic.code,
        message: diagnostic.message,
        severity: node_severity_code(diagnostic.severity),
        span_start: span.start as i64,
        span_end: span.end as i64,
        has_span: has_span
    }
}

# TemplateDiagnosticRecord → 边界诊断：resource 身份 + 核心 Diagnostic 完整投影，
# 不丢资源归因。
micro node_template_diagnostic_from_record(record: TemplateDiagnosticRecord) -> NodeTemplateDiagnostic {
    let base: NodeTemplateDiagnostic = node_template_diagnostic_from_core(record.diagnostic)
    return NodeTemplateDiagnostic {
        resource: record.resource.value,
        has_resource: true,
        code: base.code,
        message: base.message,
        severity: base.severity,
        span_start: base.span_start,
        span_end: base.span_end,
        has_span: base.has_span
    }
}

# TemplateWriteFailure → 边界错误：resource 进 identity，operation 进 operation，
# span 与 cause 完整投影，不丢身份、不补默认原因。
# 写失败本身不携带核心 fault 码（只有 provider 底层 cause），故 has_core_code = false，
# core_code 不冒充核心码；cause / identity / span 如实保留到对应字段。
micro node_error_from_write_failure(failure: TemplateWriteFailure) -> NodeError {
    let span: Span = failure.span
    let has_span: bool = span_is_well_formed(span) && (span.start != 0 || span.end != 0)
    return NodeError {
        core_code: 0,
        has_core_code: false,
        cause: failure.cause,
        identity: failure.resource.value,
        has_identity: true,
        operation: failure.operation.value,
        has_operation: true,
        span_start: span.start as i64,
        span_end: span.end as i64,
        has_span: has_span,
        origin: Core
    }
}

# 绑定面局部错误码段（3001–3006、3011–3013）；核心诊断码为 utf8，由核心拥有，此处只透传 code。
micro node_binding_fault_code(fault: NodeBindingFault) -> i64 {
    match fault {
        case AlreadyReleased(_): 3001
        case InvalidHandle(_): 3002
        case Cancelled(_): 3003
        case ExportMissing(_): 3004
        case CapabilityMissing(_): 3005
        case ContractStatusInvalid(payload): node_contract_field_code(payload.field)
        case DiagnosticFault(_): 3006
    }
}
