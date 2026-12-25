# std.adaptor.windows: 时间 contract
# 单调时间用 QueryPerformanceCounter（高分辨率、无 49.7 天回绕）；
# 日历时间用 GetSystemTimeAsFileTime（UTC epoch 毫秒），两者语义分开（01 §2.4、账本 P0-3）。

namespace std.adaptor.windows.io;

using std.adaptor.windows.io;
using std.adaptor.windows;

[x86_64_operator("slot.address")]
private micro __i64_slot(): ◆i64 { }

# 频率与计数值按 boot 期常量缓存：QPF 每次调用重复读寄存器无收益。
private micro __qpc_frequency(): i64 {
    let slot: ◆i64 = __i64_slot()
    if win_query_performance_frequency(slot) == 0 as i32 {
        return 0
    }
    return slot.◇
}

private micro __qpc_counter(): i64 {
    let slot: ◆i64 = __i64_slot()
    if win_query_performance_counter(slot) == 0 as i32 {
        return 0
    }
    return slot.◇
}

# 计数值 → 纳秒：先整除再取余，避免 counter * 1e9 溢出 i64。
private micro __qpc_to_ns(counter: i64, frequency: i64): i64 {
    if frequency <= 0 {
        return 0
    }
    let whole: i64 = counter / frequency
    let rest: i64 = counter - whole * frequency
    return whole * 1000000000 + rest * 1000000000 / frequency
}

[host_provider(std::io::now)]
micro time_ms(): i64 {
    let slot: ◆i64 = __i64_slot()
    win_get_system_time_as_file_time(slot)
    # FILETIME 为 100ns 间隔、自 1601-01-01；减去到 epoch 的偏移后换算毫秒。
    let ticks: i64 = slot.◇
    let windows_epoch_offset_in_ticks: i64 = 116444736000000000
    let ticks_per_millisecond: i64 = 10000
    return (ticks - windows_epoch_offset_in_ticks) / ticks_per_millisecond
}

[host_provider(std::io::monotonic)]
micro monotonic_ms(): i64 {
    return __qpc_to_ns(__qpc_counter(), __qpc_frequency()) / 1000000
}

[host_provider(std::io::monotonic_ns)]
micro monotonic_ns(): i64 {
    return __qpc_to_ns(__qpc_counter(), __qpc_frequency())
}

[host_provider(std::io::sleep)]
micro sleep_ms(ms: i32): unit {
    win_sleep(ms as u32)
}
