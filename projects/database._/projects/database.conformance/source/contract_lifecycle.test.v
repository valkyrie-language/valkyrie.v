namespace database.conformance;

# 合同 D04：游标与引擎生命周期（§9.4 身份/span 保留、readme 游标协议）。
#
# 独立 expected 来自合同：
#   - 新建游标未定位；未定位取用 key/value → `cursor_invalid`；
#   - 正向迭代耗尽后回到未定位，再取用仍 `cursor_invalid`；
#   - 引擎关闭后，游标/引擎任何操作 → `engine_closed`，不产出部分结果；
#   - 表被删除后引用该表的游标读取 → `table_missing`。
# 本轮盲改：未构建、未装载，运行证据 blocked。

# D04 游标生命周期：新建未定位、耗尽失效、关闭后硬失败。
micro contract_d04_cursor_lifecycle(open: micro() -> Result<database::DatabaseEngine, database::DatabaseFault>) -> i64 {
    let mut engine: database::DatabaseEngine = database::database_outcome_must(open())
    let created: Result<i64, database::DatabaseFault> = engine.create_table([1])
    if !database::database_outcome_is_fine(created) {
        return 1
    }
    let seeded: Result<i64, database::DatabaseFault> = engine.put([1], [10], [1])
    if !database::database_outcome_is_fine(seeded) {
        return 2
    }

    let fresh: database::DatabaseCursor = database::database_outcome_must(engine.cursor([1]))
    let unpositioned: Result<[u8], database::DatabaseFault> = fresh.key()
    if database::database_outcome_fault_code(unpositioned) != database::database_fault_cursor_invalid() {
        return 3
    }

    let mut walker: database::DatabaseCursor = fresh
    if !walker.first() {
        return 4
    }
    while walker.next() {
    }
    if walker.valid() {
        return 5
    }
    let exhausted: Result<[u8], database::DatabaseFault> = walker.key()
    if database::database_outcome_fault_code(exhausted) != database::database_fault_cursor_invalid() {
        return 6
    }

    engine.close()
    let after_close: Result<[u8], database::DatabaseFault> = walker.key()
    if database::database_outcome_fault_code(after_close) != database::database_fault_engine_closed() {
        return 7
    }
    return 0
}
