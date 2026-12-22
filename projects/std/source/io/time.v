namespace std.io;

using std.io;

# std.io: time - 时间与计时
# 统一时间 contract，由 provider 决定具体宿主来源。
# `now` 是日历时间（epoch 毫秒）；`monotonic` 是单调时间（毫秒）；
# `monotonic_ns` 是高分辨率单调时间（纳秒），用于阶段计时与工作量观测，
# 各目标经自己的时间适配器提供同一语义，禁止按子串或宿主猜测来源。

[host_contract]
micro now(): i64

[host_contract]
micro monotonic(): i64

[host_contract]
micro monotonic_ns(): i64

[host_contract]
micro sleep(ms: i32): unit

micro elapsed_since(start: i64): i64 {
    return monotonic() - start
}

