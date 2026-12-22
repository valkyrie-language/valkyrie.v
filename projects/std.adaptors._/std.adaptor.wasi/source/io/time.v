# WASI component model: 时间 provider 与底层绑定

namespace std.adaptor.wasi.io;

[host_provider(std::io::now)]
micro now(): i64 {
    # 日历来源缺 `wasi:clocks/wall-clock` 绑定，暂以单调时钟折算毫秒；缺口已登记账本。
    return wasi_clock_monotonic_now() / 1000000
}

[host_provider(std::io::monotonic)]
micro monotonic(): i64 {
    # wasi 单调时钟返回纳秒，合同单位毫秒。
    return wasi_clock_monotonic_now() / 1000000
}

[host_provider(std::io::monotonic_ns)]
micro monotonic_ns(): i64 {
    return wasi_clock_monotonic_now()
}

[wasi("wasi:clocks/monotonic-clock", "now")]
private micro wasi_clock_monotonic_now(): i64

