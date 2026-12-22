namespace std.adaptor.clr.io;

[host_provider(std::io::now)]
micro now(): i64 {
    return __stopwatch_get_timestamp()
}

[host_provider(std::io::monotonic)]
micro monotonic(): i64 {
    # Stopwatch.GetTimestamp 为 100ns 刻度，合同单位毫秒。
    return __stopwatch_get_timestamp() / 10000
}

[host_provider(std::io::monotonic_ns)]
micro monotonic_ns(): i64 {
    return __stopwatch_get_timestamp() * 100
}

[host_provider(std::io::sleep)]
micro sleep(ms: i32): unit {
    __thread_sleep(ms)
}

[clr("System.Runtime", "System.Diagnostics.Stopwatch", "GetTimestamp")]
private micro __stopwatch_get_timestamp(): i64

[clr("System.Runtime", "System.Threading.Thread", "Sleep")]
private micro __thread_sleep(milliseconds: i32): unit
