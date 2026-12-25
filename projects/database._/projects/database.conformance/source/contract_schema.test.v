namespace database.conformance;

# 合同 D08：schema 冲突、表缺失、编码损坏与未注册存储负例（§9.4、§9.6.5）。
#
# 独立 expected 来自合同：
#   - 重复建表 → `table_exists`；空表名 → `table_invalid`；
#   - 引用未注册表 → `table_missing`；
#   - 损坏值编码 → `corrupt_encoding`，不猜测顺序或类型；
#   - 未注册 storage（DatabaseStorageId 999）→ `backend_unavailable`，fail-closed。
# 本轮盲改：未构建、未装载，运行证据 blocked。

# D08 schema 与编码负例。
micro contract_d08_schema_negatives(open: micro() -> Result<database::DatabaseEngine, database::DatabaseFault>) -> i64 {
    let mut engine: database::DatabaseEngine = database::database_outcome_must(open())

    let first: Result<i64, database::DatabaseFault> = engine.create_table([1])
    if !database::database_outcome_is_fine(first) {
        return 1
    }
    let duplicate: Result<i64, database::DatabaseFault> = engine.create_table([1])
    if database::database_outcome_fault_code(duplicate) != database::database_fault_table_exists() {
        return 2
    }
    let invalid: Result<i64, database::DatabaseFault> = engine.create_table([])
    if database::database_outcome_fault_code(invalid) != database::database_fault_table_invalid() {
        return 3
    }
    let get_missing: Result<Option<[u8]>, database::DatabaseFault> = engine.get([9], [1])
    if database::database_outcome_fault_code(get_missing) != database::database_fault_table_missing() {
        return 4
    }

    # 损坏编码探针：未登记类型码/形态不符 → corrupt_encoding。
    let bad_kind: Result<i64, database::DatabaseFault> = database::database_value_kind([99, 0])
    if database::database_outcome_fault_code(bad_kind) != database::database_fault_corrupt_encoding() {
        return 5
    }

    # 未注册存储：storage 身份 999 无 provider，拒绝打开。
    let unknown: Result<database::DatabaseEngine, database::DatabaseFault> =
        database::DatabaseEngine::open(
            database::database_open_options(database::DatabaseStorageId { value: 999 }))
    if database::database_outcome_fault_code(unknown) != database::database_fault_backend_unavailable() {
        return 6
    }
    return 0
}
