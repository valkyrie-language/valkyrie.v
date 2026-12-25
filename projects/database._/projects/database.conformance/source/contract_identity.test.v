namespace database.conformance;

# 合同 D01：/v0 合同身份、contract_revision 与 serialization_version（§9.3、§9.4）。
#
# 独立 expected 来自合同定义，不从当前实现反推：
#   - 命名空间常量 `/v0/database`（[u8]，核心不使用 utf8 聚合字段）；
#   - 初始 contract_revision = 1；
#   - 初始 serialization_version = 1。
# 本轮盲改：未构建、未装载，运行证据 blocked；以下调用按 §9.4 冻结名称编写。

# D01 合同身份：命名空间常量、revision、serialization_version 与身份结构逐字段一致。
micro contract_d01_contract_identity() -> i64 {
    let identity: database::DatabaseContractIdentity = database::database_contract_identity()
    let namespace: [u8] = database::database_contract_namespace()
    if !database::database_bytes_equal(namespace, contract_d01_namespace_bytes()) {
        return 1
    }
    if !database::database_bytes_equal(identity.namespace, namespace) {
        return 2
    }
    if database::database_contract_revision() != 1 {
        return 3
    }
    if identity.contract_revision != 1 {
        return 4
    }
    if database::database_serialization_version() != 1 {
        return 5
    }
    if identity.serialization_version != 1 {
        return 6
    }
    return 0
}

# `/v0/database` 的字节形态（合同命名空间常量；非实现反推）。
micro contract_d01_namespace_bytes() -> [u8] {
    return [47, 118, 48, 47, 100, 97, 116, 97, 98, 97, 115, 101]
}
