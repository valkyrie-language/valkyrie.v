namespace database;

# 事务可见性：未提交写入对其他句柄不可见；回滚后不留痕；提交后才对外可见。

[test]
micro staged_write_is_not_visible_until_commit() -> unit {
    let mut engine: DatabaseEngine = database_outcome_must(database_memory_open())
    database_outcome_must(engine.create_table([1]))
    database_outcome_must(engine.put([1], [1], [10]))
    let mut tx: Transaction = database_outcome_must(
        database_tx_begin(engine, database_isolation_repeatable_read())
    )
    database_outcome_must(tx.put([1], [2], [20]))
    let unseen: Option<[u8]> = database_outcome_must(engine.get([1], [2]))
    if unseen.is_some() {
        panic("uncommitted staged write must not be visible to engine handle")
    }
    tx.rollback()
    let rolled: Option<[u8]> = database_outcome_must(engine.get([1], [2]))
    if rolled.is_some() {
        panic("rolled-back write must not remain visible")
    }
}

[test]
micro committed_write_becomes_visible() -> unit {
    let mut engine: DatabaseEngine = database_outcome_must(database_memory_open())
    database_outcome_must(engine.create_table([1]))
    database_outcome_must(engine.put([1], [1], [10]))
    let tx: Transaction = database_outcome_must(
        database_tx_begin(engine, database_isolation_repeatable_read())
    )
    database_outcome_must(tx.put([1], [2], [20]))
    database_outcome_must(database_tx_commit(engine, tx))
    let visible: Option<[u8]> = database_outcome_must(engine.get([1], [2]))
    if visible.is_none() {
        panic("committed write must be visible")
    }
    if !database_bytes_equal(visible.unwrap(), [20]) {
        panic("committed write must carry staged value")
    }
}

[test]
micro closed_transaction_rejects_further_use() -> unit {
    let mut engine: DatabaseEngine = database_outcome_must(database_memory_open())
    database_outcome_must(engine.create_table([1]))
    let mut tx: Transaction = database_outcome_must(
        database_tx_begin(engine, database_isolation_repeatable_read())
    )
    tx.rollback()
    let after_close: Result<bool, DatabaseFault> = tx.put([1], [3], [30])
    if database_outcome_fault_code(after_close) != database_fault_transaction_closed() {
        panic("use after rollback must be transaction_closed")
    }
}
