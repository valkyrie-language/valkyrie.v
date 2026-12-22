# std.adaptor.windows: 时间 contract

namespace std.adaptor.windows.io;

using std.adaptor.windows.io;
using std.adaptor.windows;

[host_provider(std::io::now)]
micro time_ms() -> i64 {
    return win_get_tick_count() as i64
}

[host_provider(std::io::monotonic)]
micro monotonic_ms() -> i64 {
    return win_get_tick_count() as i64
}

[host_provider(std::io::sleep)]
micro sleep_ms(ms: i32) -> unit {
    win_sleep(ms as u32)
}
