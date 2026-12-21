namespace legion;

# 工程会话文本索引：开放寻址查找、缺失标记与扩容后重散列回归。

[test]
micro test_text_table_find_missing_returns_negative() {
    let mut table: LegionTextTable = legion_text_table_new(0)
    if legion_text_table_find(table, "missing") >= 0 {
        std::types::panic("empty table must miss")
    }
    if legion_text_table_find(table, "") >= 0 {
        std::types::panic("empty key must miss")
    }
}

[test]
micro test_text_table_put_find_and_grow() {
    let mut table: LegionTextTable = legion_text_table_new(0)
    let mut index: usize = 0
    while index < 64 {
        legion_text_table_put(table, "member" ++ "{index}", index as i64)
        index = index + 1
    }
    index = 0
    while index < 64 {
        let found: i64 = legion_text_table_find(table, "member" ++ "{index}")
        if found != index as i64 {
            std::types::panic("lookup must preserve value after growth")
        }
        index = index + 1
    }
    if legion_text_table_find(table, "member64") >= 0 {
        std::types::panic("absent key must miss after growth")
    }
    if table.keys.length() < 64 {
        std::types::panic("table must grow beyond initial capacity")
    }
}

[test]
micro test_text_table_overwrite_and_zero_value() {
    let mut table: LegionTextTable = legion_text_table_new(0)
    legion_text_table_put(table, "cached-miss", 0)
    legion_text_table_put(table, "cached-hit", 7)
    legion_text_table_put(table, "cached-hit", 9)
    if legion_text_table_find(table, "cached-miss") != 0 {
        std::types::panic("zero value must be distinguishable from missing")
    }
    if legion_text_table_find(table, "cached-hit") != 9 {
        std::types::panic("later put must overwrite earlier value")
    }
}
