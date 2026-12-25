namespace database.conformance;

# 合同 D02：DatabaseFault 的 code/cause_source/cause/identity/span 保留与失败分级
# （§9.4、§9.6.6）。
#
# 独立 expected 来自合同：
#   - 失败通道扁平字段：code、cause_source、cause、identity、has_identity、
#     span_start、span_end、has_span；
#   - 无底层原因时 cause_source = NoCause，cause 无效；
#   - identity 携带 DatabaseSymbolId，span 携带半开区间；
#   - 分级：2001–2099 硬失败、2101–2199 可恢复；未登记码一律 HardFailure。
# 本轮盲改：未构建、未装载，运行证据 blocked。
# 枚举判定经 owner 投影 `database_fault_is_recoverable` 与 match，不做枚举 ==/!= 比较。

# D02a 故障保留：表缺失失败码保留；带身份/span/cause 构造器逐字段保留。
micro contract_d02_fault_preservation(open: micro() -> Result<database::DatabaseEngine, database::DatabaseFault>) -> i64 {
    let mut engine: database::DatabaseEngine = database::database_outcome_must(open())
    let missing: Result<Option<[u8]>, database::DatabaseFault> = engine.get([9], [1])
    if database::database_outcome_is_fine(missing) {
        return 1
    }
    if database::database_outcome_fault_code(missing) != database::database_fault_table_missing() {
        return 2
    }

    # 带身份构造：identity 落 DatabaseSymbolId，has_identity 置位。
    let identified: database::DatabaseFault = database::database_fault_with_identity(
        database::database_fault_table_missing(),
        database::DatabaseSymbolId { value: 7 })
    if identified.code != database::database_fault_table_missing() {
        return 3
    }
    if !identified.has_identity {
        return 4
    }
    if identified.identity != 7 {
        return 5
    }

    # 带 span 构造：半开区间 [start, end) 保留，has_span 置位。
    let spanned: database::DatabaseFault = database::database_fault_with_span(
        database::database_fault_table_missing(), 3, 9)
    if !spanned.has_span {
        return 6
    }
    if spanned.span_start != 3 || spanned.span_end != 9 {
        return 7
    }

    # 带 cause 构造：cause_source 经 match 判定，cause 一并保留。
    let caused: database::DatabaseFault = database::database_fault_with_cause(
        database::database_fault_backend_unavailable(),
        Host, 42)
    let source_is_host: bool = match caused.cause_source {
        case Host: true
        else: false
    }
    if !source_is_host {
        return 8
    }
    if caused.cause != 42 {
        return 9
    }
    return 0
}

# D02b 失败分级：硬失败带 / 可恢复带 / 未登记码默认硬失败。
micro contract_d02_fault_classification() -> i64 {
    # 硬失败带（2001–2099）：不得被判可恢复。
    if database::database_fault_is_recoverable(database::database_fault_table_missing()) {
        return 1
    }
    if database::database_fault_is_recoverable(database::database_fault_engine_closed()) {
        return 2
    }
    if database::database_fault_is_recoverable(database::database_fault_corrupt_encoding()) {
        return 3
    }
    # 可恢复带（2101–2199）：必须被判可恢复。
    if !database::database_fault_is_recoverable(database::database_fault_engine_busy()) {
        return 4
    }
    if !database::database_fault_is_recoverable(database::database_fault_snapshot_expired()) {
        return 5
    }
    # 未登记码默认硬失败，不允许按可重试处理。
    if database::database_fault_is_recoverable(2999) {
        return 6
    }
    return 0
}
