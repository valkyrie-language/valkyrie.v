# std.adaptor.wasm: 时间 contract

namespace std.adaptor.wasm.io;

using std.adaptor.wasm.performance::{perf_now};

[host_provider(std::io::now)]
micro time_ms(): i64 {
    return js_epoch_ms() as i64
}

[host_provider(std::io::monotonic)]
micro monotonic_ms(): i64 {
    return perf_now() as i64
}

[host_provider(std::io::monotonic_ns)]
micro monotonic_ns(): i64 {
    return (perf_now() * 1000000.0) as i64
}

[js_builtin("Date.now")]
private micro js_epoch_ms(): f64
