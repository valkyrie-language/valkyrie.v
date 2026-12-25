namespace database.conformance;

# 合同条目导出入口（对接 harness 的 `[export]` 收录方式，见 harness.v）。
#
# 与既有 C1–C16 相同：逐用例 `[export]`，工厂参数注入 `database::database_memory_open`。
# 包装器独立异名（c17–c25），不与各 suite 内层合同自由函数重名，也不构成自递归。
# 本轮盲改：未构建、未装载，运行证据 blocked；下列导出暂不进入 run.mjs 用例清单，
# 待解除 blocked 后由 runner 按 manifest 逐条收录。

[export]
micro conformance_memory_c17_identity() -> i64 {
    return contract_d01_contract_identity()
}

[export]
micro conformance_memory_c18_preservation() -> i64 {
    return contract_d02_fault_preservation(database::database_memory_open)
}

[export]
micro conformance_memory_c19_classification() -> i64 {
    return contract_d02_fault_classification()
}

[export]
micro conformance_memory_c20_capabilities() -> i64 {
    return contract_d03_capabilities(database::database_memory_open)
}

[export]
micro conformance_memory_c21_cursor_lifecycle() -> i64 {
    return contract_d04_cursor_lifecycle(database::database_memory_open)
}

[export]
micro conformance_memory_c22_transaction_visibility() -> i64 {
    return contract_d05_transaction_visibility(database::database_memory_open)
}

[export]
micro conformance_memory_c23_journal_recovery() -> i64 {
    return contract_d06_journal_recovery(database::database_memory_open)
}

[export]
micro conformance_memory_c24_stats() -> i64 {
    return contract_d07_stats(database::database_memory_open)
}

[export]
micro conformance_memory_c25_schema_negatives() -> i64 {
    return contract_d08_schema_negatives(database::database_memory_open)
}
