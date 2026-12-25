namespace database;

# 游标生命周期：新建未定位、定位后可取、耗尽/越界后读取一律 cursor_invalid，
# 不返回默认记录、不静默重开。

[test]
micro fresh_cursor_read_is_invalid_until_positioned() -> unit {
    let engine: DatabaseEngine = database_outcome_must(database_memory_open())
    database_outcome_must(engine.create_table([1]))
    database_outcome_must(engine.put([1], [10], [100]))
    let cursor: DatabaseCursor = database_outcome_must(engine.cursor([1]))
    let before: Result<[u8], DatabaseFault> = cursor.key()
    if database_outcome_fault_code(before) != database_fault_cursor_invalid() {
        panic("fresh unpositioned cursor read must be cursor_invalid")
    }
}

[test]
micro exhausted_cursor_read_stays_invalid() -> unit {
    let engine: DatabaseEngine = database_outcome_must(database_memory_open())
    database_outcome_must(engine.create_table([1]))
    database_outcome_must(engine.put([1], [10], [100]))
    database_outcome_must(engine.put([1], [20], [200]))
    let mut cursor: DatabaseCursor = database_outcome_must(engine.cursor([1]))
    if !cursor.first() {
        panic("non-empty cursor must position on first")
    }
    if !database_bytes_equal(database_outcome_must(cursor.key()), [10]) {
        panic("first key must be [10]")
    }
    if !cursor.next() {
        panic("second row must advance")
    }
    cursor.next()
    if cursor.valid() {
        panic("exhausted cursor must be invalid")
    }
    let after: Result<[u8], DatabaseFault> = cursor.key()
    if database_outcome_fault_code(after) != database_fault_cursor_invalid() {
        panic("exhausted cursor read must be cursor_invalid")
    }
    let value_after: Result<[u8], DatabaseFault> = cursor.value()
    if database_outcome_fault_code(value_after) != database_fault_cursor_invalid() {
        panic("exhausted cursor value read must be cursor_invalid")
    }
}
