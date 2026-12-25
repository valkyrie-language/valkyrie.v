namespace database.conformance;

# 合同 D03：能力声明缺省与缺能力失败（§9.4 DatabaseCapabilities、§9.6.5）。
#
# 独立 expected 来自合同：
#   - 能力面唯一形态 `DatabaseCapabilities`，由 `database_engine_capabilities(engine)` 产出；
#   - 内存参考引擎声明：transactions / snapshots / reverse_cursor / batch_atomic / wal /
#     ordered_index；不声明 durable、hash_index；
#   - 要求未声明持久性 → `durability_unsupported`；需要未声明能力 → `capability_missing`；
#     不得以另一项已声明能力顶替。
# 本轮盲改：未构建、未装载，运行证据 blocked。

# D03 能力缺省：内存参考引擎的能力位与持久性拒绝边界。
micro contract_d03_capabilities(open: micro() -> Result<database::DatabaseEngine, database::DatabaseFault>) -> i64 {
    let mut engine: database::DatabaseEngine = database::database_outcome_must(open())
    let caps: database::DatabaseCapabilities = database::database_engine_capabilities(engine)

    if !caps.transactions {
        return 1
    }
    if !caps.snapshots {
        return 2
    }
    if !caps.reverse_cursor {
        return 3
    }
    if !caps.batch_atomic {
        return 4
    }
    if !caps.wal {
        return 5
    }
    if !caps.ordered_index {
        return 6
    }
    if caps.durable {
        return 7
    }
    if caps.hash_index {
        return 8
    }

    # 请求未声明的持久保证：durability_unsupported，不得降级为普通 flush 成功。
    let durable_flush: Result<i64, database::DatabaseFault> = engine.flush(true)
    if database::database_outcome_fault_code(durable_flush) != database::database_fault_durability_unsupported() {
        return 9
    }
    return 0
}
