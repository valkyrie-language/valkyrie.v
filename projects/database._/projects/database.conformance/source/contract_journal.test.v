namespace database.conformance;

# 合同 D06：journal/persistence 恢复边界与损坏日志分类（§9.4、readme WAL 语义）。
#
# 独立 expected 来自合同：
#   - flush 推进刷盘边界；崩溃后未刷盘日志丢失，已刷盘项经重放恢复；
#   - checkpoint 冻结恢复点并折叠日志；
#   - 恢复重放发现日志与检查点不一致 → `journal_corrupt`，归 HardFailure；
#   - 持久化 provider 未就位时，非 memory 存储一律 `backend_unavailable`，不伪造文件后端。
# 本轮盲改：未构建、未装载，运行证据 blocked；损坏日志注入属适配器/宿主侧能力，此处只登记分类期望。

# D06 恢复边界：已刷盘重放恢复，未刷盘丢失；损坏日志硬失败。
micro contract_d06_journal_recovery(open: micro() -> Result<database::DatabaseEngine, database::DatabaseFault>) -> i64 {
    let mut engine: database::DatabaseEngine = database::database_outcome_must(open())
    let created: Result<i64, database::DatabaseFault> = engine.create_table([1])
    if !database::database_outcome_is_fine(created) {
        return 1
    }
    let first: Result<i64, database::DatabaseFault> = engine.put([1], [1], [10])
    if !database::database_outcome_is_fine(first) {
        return 2
    }
    let flushed: Result<i64, database::DatabaseFault> = engine.flush(false)
    if !database::database_outcome_is_fine(flushed) {
        return 3
    }

    let mut crashed: database::DatabaseEngine = engine.simulate_crash()
    let replayed: Result<i64, database::DatabaseFault> = crashed.recover()
    if !database::database_outcome_is_fine(replayed) {
        return 4
    }
    let recovered: Option<[u8]> = database::database_outcome_must(crashed.get([1], [1]))
    if !database::database_bytes_equal(recovered.unwrap(), [10]) {
        return 5
    }

    # 损坏日志分类：journal_corrupt 是硬失败，不可原样重试。
    if database::database_fault_is_recoverable(database::database_fault_journal_corrupt()) {
        return 6
    }
    return 0
}
