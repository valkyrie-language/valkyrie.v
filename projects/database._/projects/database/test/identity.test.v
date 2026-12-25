namespace database;

# 合同身份、能力声明与失败分级的独立断言。
# 仅调用包内合同面；不 mock 结果，失败以 panic 暴露。

[test]
micro contract_identity_carries_namespace_and_versions() -> unit {
    let identity: DatabaseContractIdentity = database_contract_identity()
    let expected_namespace: [u8] = [47, 118, 48, 47, 100, 97, 116, 97, 98, 97, 115, 101]
    if !database_bytes_equal(identity.namespace, expected_namespace) {
        panic("contract namespace must be /v0/database")
    }
    if identity.contract_revision != database_contract_revision() {
        panic("contract revision must match owner constant")
    }
    if identity.serialization_version != database_serialization_version() {
        panic("serialization version must match owner constant")
    }
    if database_contract_revision() != 1 {
        panic("initial contract revision is 1")
    }
    if database_serialization_version() != 1 {
        panic("initial serialization version is 1")
    }
}

[test]
micro memory_storage_identity_is_distinct_and_equal_by_value() -> unit {
    let memory: DatabaseStorageId = database_storage_memory()
    if memory.value != 1 {
        panic("memory storage id value is 1")
    }
    let other: DatabaseStorageId = DatabaseStorageId { value: 999 }
    if database_storage_id_equal(memory, other) {
        panic("distinct storage ids must not compare equal")
    }
    if !database_storage_id_equal(memory, database_storage_memory()) {
        panic("memory storage id must be stable across calls")
    }
}

[test]
micro memory_engine_capabilities_match_declared_face() -> unit {
    let opened: Result<DatabaseEngine, DatabaseFault> = database_memory_open()
    let engine: DatabaseEngine = database_outcome_must(opened)
    let caps: DatabaseCapabilities = database_engine_capabilities(engine)
    if !caps.transactions {
        panic("memory engine declares transactions")
    }
    if !caps.snapshots {
        panic("memory engine declares snapshots")
    }
    if !caps.reverse_cursor {
        panic("memory engine declares reverse cursor")
    }
    if !caps.batch_atomic {
        panic("memory engine declares batch atomicity")
    }
    if !caps.wal {
        panic("memory engine declares wal")
    }
    if !caps.ordered_index {
        panic("memory engine declares ordered index")
    }
    if caps.durable {
        panic("memory engine must not declare durability")
    }
    if caps.hash_index {
        panic("memory engine must not declare hash index")
    }
}

[test]
micro fault_class_bands_and_unregistered_code_are_hard() -> unit {
    if !database_fault_is_recoverable(database_fault_engine_busy()) {
        panic("engine busy is recoverable")
    }
    if !database_fault_is_recoverable(database_fault_snapshot_expired()) {
        panic("snapshot expired is recoverable")
    }
    if database_fault_is_recoverable(database_fault_engine_closed()) {
        panic("engine closed is hard failure")
    }
    if database_fault_is_recoverable(database_fault_table_missing()) {
        panic("table missing is hard failure")
    }
    if database_fault_is_recoverable(database_fault_transaction_conflict()) {
        panic("transaction conflict is hard failure")
    }
    if database_fault_is_recoverable(database_fault_corrupt_encoding()) {
        panic("corrupt encoding is hard failure")
    }
    if database_fault_is_recoverable(9999) {
        panic("unregistered code defaults to hard failure")
    }
}
