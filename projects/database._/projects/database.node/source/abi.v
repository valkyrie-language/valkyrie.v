namespace database.node;

using database.node;
using database;
using std.text::{Utf8Text};

# ──────────────────────────────────────────────────────────────────────────
# 绑定边界类型：句柄、取消令牌、结构化错误与错误投影。
#
# 本文件只承载绑定面身份与投影，不复制核心码表；核心错误事实只经
# `node_error_from_database_fault` 从 DatabaseFault 投影。
# ──────────────────────────────────────────────────────────────────────────

# ── 句柄 ──────────────────────────────────────────────────────────────────

# 宿主会话句柄身份。value 是绑定面本地分配的槽位号，不是核心实体身份；
# 核心实体身份（表 / 列 / 索引等）由 database 核心 newtype 拥有，不进本类型。
structure NodeHandleId {
    value: i64
}

# 句柄槽位状态。释放后再取用必须报 AlreadyReleased，不静默重建、不空成功。
enums NodeSlotStatus {
    Live
    Released
}

structure NodeHandleSlot {
    id: i64
    status: NodeSlotStatus
}

# 句柄表（值语义；宿主 N-API 侧持有的不透明指针由宿主装配，本表为 V 侧校验与分配骨架）。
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

# 分配新槽位。返回新表与句柄；失败时返回结构化绑定错误。
micro node_handle_table_allocate(table: NodeHandleTable) -> Result<NodeHandleAlloc, NodeBindingFault> {
    let handle: i64 = table.next_id
    let entry: NodeHandleSlot = NodeHandleSlot { id: handle, status: Live }
    let next_table: NodeHandleTable = NodeHandleTable { slots: push(table.slots, entry), next_id: table.next_id + 1 }
    return Fine(NodeHandleAlloc { table: next_table, handle: handle })
}

# 释放句柄。已释放 → AlreadyReleased；表中无此句柄 → InvalidHandle。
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

# 查询槽位状态；无此句柄 → InvalidHandle。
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

# 取消令牌身份。令牌状态由宿主取消通道回填；核心操作的取消钩子本轮未落地。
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

# 错误来源 owner：Core = database 核心；Host = Node 宿主；Adapter = 下游适配器；
# Binding = 绑定面自身（句柄 / 取消 / 缺导出 / 缺能力）。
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
    ProbeMemorySession
    ProbeMemoryCapabilities
    CancelStateIsCancelled
}

# 合同身份探测失败字段：命名空间解码 / 修订号 / 序列化版本号。
enums NodeContractField {
    NamespaceDecode
    Revision
    SerializationVersion
}

# 绑定面结构化错误通道。变体即错误分类；载荷只携带定位所需的标量身份，
# 不复制核心码表，不靠字符串匹配分支。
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
    CoreFault {
        code: i64
    }
}

# 边界错误形态：扁平标量字段，供 N-API 侧编码。
# core_code 仅在 has_core_code = true 时有效；其余字段来自核心 DatabaseFault
# 投影；缺席位保持 false / 0，绑定层不补默认值。
structure NodeError {
    core_code: i64
    has_core_code: bool
    cause: i64
    identity: i64
    has_identity: bool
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
        span_start: 0,
        span_end: 0,
        has_span: false,
        origin: Binding
    }
}

# 核心 cause_source owner → 边界 origin。NoCause 表示无上游原因，错误仍产自核心。
micro node_origin_from_cause_source(source: DatabaseCauseSource) -> NodeErrorOrigin {
    match source {
        case Core: Core
        case Host: Host
        case Adapter: Adapter
        case NoCause: Core
    }
}

# 核心 DatabaseFault → 绑定错误。八字段完整投影，不丢 identity / span / cause；
# 缺席位由核心 has_identity / has_span 标志决定，绑定层不猜；核心码真实存在。
micro node_error_from_database_fault(fault: DatabaseFault) -> NodeError {
    return NodeError {
        core_code: fault.code,
        has_core_code: true,
        cause: fault.cause,
        identity: fault.identity,
        has_identity: fault.has_identity,
        span_start: fault.span_start,
        span_end: fault.span_end,
        has_span: fault.has_span,
        origin: node_origin_from_cause_source(fault.cause_source)
    }
}

# 失败分级投影：可恢复判定唯一来自核心 database_fault_is_recoverable，
# 绑定层不复写硬失败 / 可恢复码表。
micro node_fault_is_recoverable(code: i64) -> bool {
    return database_fault_is_recoverable(code)
}

# 合同命名空间字节 → utf8：经 Utf8Text::from_bytes 严格 UTF-8 验证；
# 解码失败归 ContractStatusInvalid，不手写命名空间字面量，也不以空串顶替非法字节。
micro node_contract_namespace_text() -> Result<utf8, NodeBindingFault> {
    let bytes: [u8] = database_contract_namespace()
    match Utf8Text::from_bytes(bytes) {
        case Fine(text): return Fine(text)
        case Fail(_): return Fail(ContractStatusInvalid { field: NamespaceDecode })
    }
}

# 合同身份接线探测：命名空间字节可解码、修订号为正、序列化版本号为正。
# 任一不满足返回对应结构化故障；不恒报同一码，不与核心事实字面量比较。
micro node_contract_identity_is_wired() -> Result<unit, NodeBindingFault> {
    match node_contract_namespace_text() {
        case Fine(_):
            if database_contract_revision() <= 0 {
                return Fail(ContractStatusInvalid { field: Revision })
            }
            if database_serialization_version() <= 0 {
                return Fail(ContractStatusInvalid { field: SerializationVersion })
            }
            return Fine(unit)
        case Fail(fault):
            return Fail(fault)
    }
}

# 绑定面能力槽位常量（局部位，不映射核心能力键）。
micro node_capability_session() -> i64 {
    return 1
}

micro node_capability_cancel_hook() -> i64 {
    return 2
}

# 合同身份探测失败字段 → 局部故障码段（3011–3013）。
micro node_contract_field_code(field: NodeContractField) -> i64 {
    match field {
        case NamespaceDecode: 3011
        case Revision: 3012
        case SerializationVersion: 3013
    }
}

# 绑定面局部错误码段（3001–3005、3011–3013）；核心码段（2001–2199）由核心拥有，此处只透传。
# 局部码只在本投影函数集中出现，不在其它模块散落字面量。
micro node_binding_fault_code(fault: NodeBindingFault) -> i64 {
    match fault {
        case AlreadyReleased(_): 3001
        case InvalidHandle(_): 3002
        case Cancelled(_): 3003
        case ExportMissing(_): 3004
        case CapabilityMissing(_): 3005
        case ContractStatusInvalid(payload): node_contract_field_code(payload.field)
        case CoreFault(payload): payload.code
    }
}
