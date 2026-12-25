namespace database;

# Fault 构造器保留 code / identity / span / cause；无身份、无 span、无原因时
# 对应标记为 false，不以 -1/0 当“无”哨兵。

[test]
micro plain_fault_carries_code_only() -> unit {
    let fault: DatabaseFault = database_fault(database_fault_table_missing())
    if fault.code != database_fault_table_missing() {
        panic("plain fault must retain code")
    }
    if fault.has_identity || fault.has_span {
        panic("plain fault must carry no identity or span")
    }
    let no_cause: bool = match fault.cause_source {
        case NoCause: true
        case Core: false
        case Host: false
        case Adapter: false
    }
    if !no_cause {
        panic("plain fault cause source is NoCause")
    }
    if fault.cause != 0 {
        panic("plain fault cause is inactive")
    }
}

[test]
micro identity_fault_retains_symbol() -> unit {
    let symbol: DatabaseSymbolId = DatabaseSymbolId { value: 42 }
    let fault: DatabaseFault = database_fault_with_identity(database_fault_table_missing(), symbol)
    if fault.code != database_fault_table_missing() {
        panic("identity fault must retain code")
    }
    if !fault.has_identity || fault.identity != 42 {
        panic("identity fault must retain symbol identity")
    }
    if fault.has_span {
        panic("identity fault carries no span")
    }
}

[test]
micro span_fault_retains_interval() -> unit {
    let fault: DatabaseFault = database_fault_with_span(database_fault_corrupt_encoding(), 7, 19)
    if fault.code != database_fault_corrupt_encoding() {
        panic("span fault must retain code")
    }
    if !fault.has_span || fault.span_start != 7 || fault.span_end != 19 {
        panic("span fault must retain interval")
    }
    if fault.has_identity {
        panic("span fault carries no identity")
    }
}

[test]
micro cause_fault_retains_source_and_cause() -> unit {
    let fault: DatabaseFault = database_fault_with_cause(database_fault_engine_busy(), DatabaseCauseSource.Host, 55)
    if fault.code != database_fault_engine_busy() {
        panic("cause fault must retain code")
    }
    let host_cause: bool = match fault.cause_source {
        case NoCause: false
        case Core: false
        case Host: true
        case Adapter: false
    }
    if !host_cause {
        panic("cause fault must retain source Host")
    }
    if fault.cause != 55 {
        panic("cause fault must retain cause code")
    }
}
