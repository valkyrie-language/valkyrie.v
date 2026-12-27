namespace std.adaptor.jvm.io;

[host_provider(std::io::now)]
micro now(): i64 {
    return __system_current_time_millis()
}

[host_provider(std::io::monotonic)]
micro monotonic(): i64 {
    # System.nanoTime 返回纳秒，合同单位毫秒。
    return __system_nano_time() / 1000000
}

[host_provider(std::io::monotonic_ns)]
micro monotonic_ns(): i64 {
    return __system_nano_time()
}

[host_provider(std::io::sleep)]
micro sleep(ms: i32): unit {
    __thread_sleep(ms as i64)
}

[jvm("java.lang.System", "currentTimeMillis")]
private micro __system_current_time_millis(): i64

[jvm("java.lang.System", "nanoTime")]
private micro __system_nano_time(): i64

[jvm("java.lang.Thread", "sleep")]
private micro __thread_sleep(milliseconds: i64): unit
