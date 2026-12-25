namespace database.conformance;

# 静态守卫（§9.6 阻断反模式，database 侧）。
#
# 本文件只登记被禁形态与判定规则；源码扫描由外部静态检查在核心 source/ 上执行。
# 本轮盲改：守卫不运行、不出运行证据；静态通过 ≠ 运行通过（§9.6.7、§9.7）。
# 命中任一规则即阻提交：
#   1. 伪字符串符号：以 utf8/名字/路径当实体身份或分支依据；
#   2. 魔法数字：类型码/操作码/隔离级别/错误码/`-1`/`0` 散落在 owner 之外；
#   3. 职责侵占：核心出现 SQLite/Node/Rust 字样、宿主文件/路径/时钟/环境读取；
#   4. 范畴错误：host 当 storage target；文件存在当 capability；单测通过当合同覆盖；
#   5. 静默降级：缺能力/缺导出返回默认值、空成功、吞掉表缺失/编码损坏。

# 核心 source/ 内禁止出现的下游/宿主 token（小写匹配；扫描须排除测试注释投影）。
micro guard_database_forbidden_tokens() -> [utf8] {
    return ["sqlite", "SQLite", "mysql", "redis", "node", "Node", "Rust", "rust", "boost"]
}

# 禁止的哨兵形态（扫描断言：不得作为"无身份/无值"判别值出现）。
micro guard_database_forbidden_sentinels() -> [i64] {
    return [-1, 0]
}

# 守卫规则版本号：与 §9.6 条目一一对应；外部扫描报告应回填命中规则编号。
micro guard_database_rule_count() -> i64 {
    return 5
}
