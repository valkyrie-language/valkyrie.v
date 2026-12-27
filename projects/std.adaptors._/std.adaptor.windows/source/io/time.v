# QueryPerformanceCounter and FILETIME use distinct time bases.
namespace std.adaptor.windows.io;

using std.adaptor.windows.io;
using std.adaptor.windows;

# Both LARGE_INTEGER and FILETIME occupy eight bytes in the Windows ABI.
# QPC and QPF write synchronously; no pointer escapes the call.
private micro performance_ns() -> i64 {
    let block: ◆u8 = win_local_alloc(64 as u32, 8)
    if (block as usize) == 0 { std::types::panic("LocalAlloc failed for performance counter") }
    let output: ◆i64 = block as ◆i64
    if win_query_performance_frequency(output) == 0 as i32 {
        win_release_local(block)
        std::types::panic("QueryPerformanceFrequency failed")
    }
    let frequency: i64 = output.◇
    if frequency <= 0 || win_query_performance_counter(output) == 0 as i32 {
        win_release_local(block)
        std::types::panic("Invalid performance counter")
    }
    let counter: i64 = output.◇
    win_release_local(block)
    # Divide before scaling to avoid multiplying the full counter by 10^9.
    let whole: i64 = counter / frequency
    let rest: i64 = counter - whole * frequency
    return whole * 1000000000 + rest * 1000000000 / frequency
}

[host_provider(std::io::now)]
micro time_ms(): i64 {
    let block: ◆u8 = win_local_alloc(64 as u32, 8)
    if (block as usize) == 0 { std::types::panic("LocalAlloc failed for FILETIME") }
    let output: ◆i64 = block as ◆i64
    win_get_system_time_as_file_time(output)
    let ticks: i64 = output.◇
    win_release_local(block)
    # FILETIME counts 100 ns intervals since 1601-01-01.
    let windows_epoch_offset_in_ticks: i64 = 116444736000000000
    let ticks_per_millisecond: i64 = 10000
    return (ticks - windows_epoch_offset_in_ticks) / ticks_per_millisecond
}

[host_provider(std::io::monotonic)]
micro monotonic_ms(): i64 {
    return performance_ns() / 1000000
}

[host_provider(std::io::monotonic_ns)]
micro monotonic_ns(): i64 {
    return performance_ns()
}

[host_provider(std::io::sleep)]
micro sleep_ms(ms: i32): unit {
    win_sleep(ms as u32)
}
