namespace database.conformance;

# 合同 D05：事务可见性、提交/回滚与快照 revision（§9.4、readme 事务/快照语义）。
#
# 独立 expected 来自合同：
#   - 事务内读己之写；提交后写对引擎可见；回滚后暂写不可见；
#   - 关闭事务继续使用 → `transaction_closed`；
#   - 快照 revision 等于创建时刻的引擎 revision；后续写入不改变已冻结快照。
# 本轮盲改：未构建、未装载，运行证据 blocked。

# D05 事务可见性与快照 revision。
micro contract_d05_transaction_visibility(open: micro() -> Result<database::DatabaseEngine, database::DatabaseFault>) -> i64 {
    let mut engine: database::DatabaseEngine = database::database_outcome_must(open())
    let created: Result<i64, database::DatabaseFault> = engine.create_table([1])
    if !database::database_outcome_is_fine(created) {
        return 1
    }
    let seeded: Result<i64, database::DatabaseFault> = engine.put([1], [1], [10])
    if !database::database_outcome_is_fine(seeded) {
        return 2
    }

    let mut tx: database::Transaction = database::database_outcome_must(
        database::database_tx_begin(engine, database::database_isolation_repeatable_read()))
    let staged: Result<bool, database::DatabaseFault> = tx.put([1], [1], [11])
    if !database::database_outcome_is_fine(staged) {
        return 3
    }
    let own_write: Option<[u8]> = database::database_outcome_must(tx.get([1], [1]))
    if !database::database_bytes_equal(own_write.unwrap(), [11]) {
        return 4
    }

    let committed: Result<i64, database::DatabaseFault> = database::database_tx_commit(engine, tx)
    if !database::database_outcome_is_fine(committed) {
        return 5
    }
    let visible: Option<[u8]> = database::database_outcome_must(engine.get([1], [1]))
    if !database::database_bytes_equal(visible.unwrap(), [11]) {
        return 6
    }

    let mut rollback_tx: database::Transaction = database::database_outcome_must(
        database::database_tx_begin(engine, database::database_isolation_repeatable_read()))
    let rollback_staged: Result<bool, database::DatabaseFault> = rollback_tx.put([1], [2], [20])
    if !database::database_outcome_is_fine(rollback_staged) {
        return 7
    }
    rollback_tx.rollback()
    let rolled_back: Option<[u8]> = database::database_outcome_must(engine.get([1], [2]))
    if rolled_back.is_some() {
        return 8
    }
    let after_rollback: Result<bool, database::DatabaseFault> = rollback_tx.put([1], [2], [20])
    if database::database_outcome_fault_code(after_rollback) != database::database_fault_transaction_closed() {
        return 9
    }

    let snapshot: database::DatabaseSnapshot = database::database_outcome_must(database::database_snapshot(engine))
    if database::database_snapshot_revision(snapshot) != engine.revision() {
        return 10
    }
    return 0
}
