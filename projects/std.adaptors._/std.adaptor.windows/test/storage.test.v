namespace std.adaptor.windows.test;

using std.adaptor.windows;
using std.adaptor.windows.io.{time_ms, monotonic_ms, monotonic_ns};

[test]
micro independent_windows_output_buffers() {
    let first: ◆u8 = win_local_alloc(64 as u32, 4)
    if (first as usize) == 0 { std::types::panic("DWORD allocation failed") }
    let second: ◆u8 = win_local_alloc(64 as u32, 8)
    if (second as usize) == 0 {
        win_release_local(first)
        std::types::panic("LARGE_INTEGER allocation failed")
    }
    let mode: ◆u32 = first as ◆u32
    let counter: ◆i64 = second as ◆i64
    let initial_mode: u32 = mode.◇
    let initial_counter: i64 = counter.◇
    let zeroed: bool = initial_mode == 0 as u32 && initial_counter == 0
    mode.◆ = 4294967295 as u32
    let ok: i32 = win_query_performance_frequency(counter)
    let frequency: i64 = counter.◇
    win_release_local(second)
    let preserved: u32 = mode.◇
    win_release_local(first)
    if !zeroed || ok == 0 as i32 || frequency <= 0 || preserved != 4294967295 as u32 {
        std::types::panic("Win32 output buffers were invalid or aliased")
    }
}

[test]
micro windows_clocks_use_distinct_time_bases() {
    let wall: i64 = time_ms()
    let start: i64 = monotonic_ns()
    win_sleep(10 as u32)
    let middle: i64 = monotonic_ms()
    let end: i64 = monotonic_ns()
    if wall < 946684800000 || end <= start || middle < start / 1000000 || middle > end / 1000000 {
        std::types::panic("FILETIME epoch or QPC unit conversion failed")
    }
}
