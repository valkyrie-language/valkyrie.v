namespace database.conformance;

# 合同 D07：统计事实与估计分离（§9.4 观测、§9.6.4）。
#
# 独立 expected 来自合同：
#   - record_count / table_records 是精确事实；
#   - estimate_size 是下界近似，不冒充精确占用；不得把估计字段当精确值断言；
#   - 缺失表的统计读取 → `table_missing`。
# 本轮盲改：未构建、未装载，运行证据 blocked。

# D07 精确计数 vs 尺寸估计。
micro contract_d07_stats(open: micro() -> Result<database::DatabaseEngine, database::DatabaseFault>) -> i64 {
    let mut engine: database::DatabaseEngine = database::database_outcome_must(open())
    if engine.record_count() != 0 {
        return 1
    }
    let created: Result<i64, database::DatabaseFault> = engine.create_table([1])
    if !database::database_outcome_is_fine(created) {
        return 2
    }
    let seeded: Result<i64, database::DatabaseFault> = engine.put([1], [5], [1, 2])
    if !database::database_outcome_is_fine(seeded) {
        return 3
    }
    if engine.record_count() != 1 {
        return 4
    }
    let one_table: i64 = database::database_outcome_must(engine.table_records([1]))
    if one_table != 1 {
        return 5
    }

    # 估计值下界：键 + 值 + 每记录常数；只断言下界，不断言精确占用。
    let estimated: i64 = engine.estimate_size()
    if estimated < 1 + 2 + database::database_stats_record_overhead() {
        return 6
    }

    let missing: Result<i64, database::DatabaseFault> = engine.table_records([9])
    if database::database_outcome_fault_code(missing) != database::database_fault_table_missing() {
        return 7
    }
    return 0
}
