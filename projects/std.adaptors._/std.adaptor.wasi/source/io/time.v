# WASI component model: 时间 provider 与底层绑定

namespace std.adaptor.wasi.io;

[host_provider(std::io::monotonic)]
micro monotonic(): i64 {
    # wasi 单调时钟返回纳秒，合同单位毫秒。
    return (wasi_clock_monotonic_now() as i64) / 1000000
}

[host_provider(std::io::monotonic_ns)]
micro monotonic_ns(): i64 {
    return (wasi_clock_monotonic_now() as i64)
}

[wasi("wasi:clocks/monotonic-clock", "now")]
private micro wasi_clock_monotonic_now(): u64

