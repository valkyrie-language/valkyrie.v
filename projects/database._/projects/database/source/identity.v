namespace database;

# 合同身份、结构化身份、能力声明与失败分级（§9.4 冻结边界）。
#
# 本模块是 database 包身份与错误边界的唯一 owner：
# - 合同命名空间/版本号由本模块产生；fingerprint 由构建/绑定 provenance 层派生，
#   本模块不内嵌指纹字面量，也不按字符串猜版本；
# - 实体身份（存储/表/操作/类型/符号）一律 newtype 结构化身份；名字 [u8] 只是查找输入；
# - 能力声明统一走 DatabaseCapabilities，查询是纯字段读取，不回调宿主；
# - 失败分级唯一由 DatabaseFaultClass 判定；DatabaseFault 扁平携带
#   code / cause / identity / span，不以 -1/0 当“无”哨兵。
# 合同面数值一律 i64；文本一律 [u8]；无 Option/嵌套聚合字段（Option 只出现在返回值）。

# ── 合同身份 ──────────────────────────────────────────────────────────

structure DatabaseContractIdentity {
    namespace: [u8]
    contract_revision: i64
    serialization_version: i64
}

# 对外合同命名空间 `/v0/database`（[u8] 字节，不使用 utf8 聚合字段）。
micro database_contract_namespace() -> [u8] {
    # `/` `v` `0` `/` `d` `a` `t` `a` `b` `a` `s` `e`
    return [47, 118, 48, 47, 100, 97, 116, 97, 98, 97, 115, 101]
}

# 合同修订：公共类型/字段名、错误码含义、能力键、序列化布局任一变化递增。
micro database_contract_revision() -> i64 {
    return 1
}

# 序列化版本：仅 wire/编码布局变化递增。
micro database_serialization_version() -> i64 {
    return 1
}

micro database_contract_identity() -> DatabaseContractIdentity {
    return DatabaseContractIdentity {
        namespace: database_contract_namespace(),
        contract_revision: database_contract_revision(),
        serialization_version: database_serialization_version()
    }
}

# ── 结构化身份（newtype）──────────────────────────────────────────────

# 存储目标实例身份；适配器登记自己的 storage，不用名字匹配。
structure DatabaseStorageId {
    value: i64
}

# catalog 表实体身份；表名 [u8] 只是查找输入，冲突/缺失诊断携带实体身份。
structure DatabaseTableId {
    value: i64
}

# 操作/写入集身份（错误归因、批量/事务项）；不靠序号隐式猜。
structure DatabaseOperationId {
    value: i64
}

# 值类型语义身份；0..5 码点只在 key.v/value.v 编解码边界经 database_kind_* 命名函数出现。
structure DatabaseTypeId {
    value: i64
}

# 表/列/索引等声明实体身份，用于错误 identity 与 catalog 归属。
structure DatabaseSymbolId {
    value: i64
}

# 内存参考存储目标身份。
micro database_storage_memory() -> DatabaseStorageId {
    return DatabaseStorageId { value: 1 }
}

micro database_storage_id_equal(a: DatabaseStorageId, b: DatabaseStorageId) -> bool {
    return a.value == b.value
}

# ── 能力声明 ─────────────────────────────────────────────────────────

structure DatabaseCapabilities {
    transactions: bool
    snapshots: bool
    reverse_cursor: bool
    batch_atomic: bool
    wal: bool
    durable: bool
    ordered_index: bool
    hash_index: bool
}

# 从引擎既有 _cap_* 字段读取能力面，不回调宿主、不推断未声明能力。
micro database_engine_capabilities(engine: DatabaseEngine) -> DatabaseCapabilities {
    return DatabaseCapabilities {
        transactions: engine._cap_transactions,
        snapshots: engine._cap_snapshots,
        reverse_cursor: engine._cap_reverse_cursor,
        batch_atomic: engine._cap_batch_atomic,
        wal: engine._cap_wal,
        durable: engine._cap_durable,
        ordered_index: engine._cap_ordered_index,
        hash_index: engine._cap_hash_index
    }
}

# ── 失败分级与原因来源 ────────────────────────────────────────────────

enums DatabaseFaultClass {
    HardFailure
    Recoverable
}

# cause 来源 owner；NoCause 表示无底层原因；core 不解释 adapter/host 原因码。
enums DatabaseCauseSource {
    NoCause
    Core
    Host
    Adapter
}

# 硬失败带起点（2001–2099）。
micro database_fault_hard_band_start() -> i64 {
    return 2001
}

# 硬失败带终点。
micro database_fault_hard_band_end() -> i64 {
    return 2099
}

# 可恢复带起点（2101–2199）。
micro database_fault_recoverable_band_start() -> i64 {
    return 2101
}

# 可恢复带终点。
micro database_fault_recoverable_band_end() -> i64 {
    return 2199
}

# 失败分级唯一判定：2101–2199 可恢复；其余（含 2001–2099 与未登记码）一律 HardFailure。
micro database_fault_class(code: i64) -> DatabaseFaultClass {
    if code >= database_fault_recoverable_band_start() && code <= database_fault_recoverable_band_end() {
        return Recoverable
    }
    return HardFailure
}

# 投影：可重试仅限可原样重试的瞬时态；不可恢复与需修正请求分开。
micro database_fault_is_recoverable(code: i64) -> bool {
    return match database_fault_class(code) {
        case Recoverable: true
        case HardFailure: false
    }
}

# ── 统一错误通道 ──────────────────────────────────────────────────────

# 扁平错误字段：code 为 owner 码表；cause 仅在 cause_source != NoCause 时有效；
# identity 为 DatabaseSymbolId.value，has_identity 标记是否携带；span 同理。
structure DatabaseFault {
    code: i64
    cause_source: DatabaseCauseSource
    cause: i64
    identity: i64
    has_identity: bool
    span_start: i64
    span_end: i64
    has_span: bool
}

# 标准构造：无底层原因、无实体身份、无 span。
micro database_fault(code: i64) -> DatabaseFault {
    return DatabaseFault {
        code: code,
        cause_source: NoCause,
        cause: 0,
        identity: 0,
        has_identity: false,
        span_start: 0,
        span_end: 0,
        has_span: false
    }
}

# 携带底层原因：cause 的来源 owner 由 cause_source 标明。
micro database_fault_with_cause(code: i64, cause_source: DatabaseCauseSource, cause: i64) -> DatabaseFault {
    return DatabaseFault {
        code: code,
        cause_source: cause_source,
        cause: cause,
        identity: 0,
        has_identity: false,
        span_start: 0,
        span_end: 0,
        has_span: false
    }
}

# 携带声明实体身份（表/列/索引等符号）。
micro database_fault_with_identity(code: i64, identity: DatabaseSymbolId) -> DatabaseFault {
    return DatabaseFault {
        code: code,
        cause_source: NoCause,
        cause: 0,
        identity: identity.value,
        has_identity: true,
        span_start: 0,
        span_end: 0,
        has_span: false
    }
}

# 携带源码/记录区间。
micro database_fault_with_span(code: i64, span_start: i64, span_end: i64) -> DatabaseFault {
    return DatabaseFault {
        code: code,
        cause_source: NoCause,
        cause: 0,
        identity: 0,
        has_identity: false,
        span_start: span_start,
        span_end: span_end,
        has_span: true
    }
}
