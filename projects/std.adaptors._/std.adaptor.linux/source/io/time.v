# std.adaptor.linux: 时间 contract（内核 syscall）

namespace std.adaptor.linux.io;

[x86_64_operator("pointer.null")]
private micro __null_const_u8(): ◇u8 { }

[x86_64_operator("pointer.null")]
private micro __null_mut_u8(): ◆u8 { }

[host_provider(std::io::now)]
micro time_ms() -> i64 {
    return 0
}

[host_provider(std::io::monotonic)]
micro monotonic_ms() -> i64 {
    return 0
}

[host_provider(std::io::monotonic_ns)]
micro monotonic_ns(): i64 {
    # Linux 时钟 syscall 绑定未接入，保持既有 stub 语义；账本已登记缺口。
    return 0
}

[host_provider(std::io::sleep)]
micro sleep_ms(ms: i32) -> unit {
    sys_nanosleep(__null_const_u8(), __null_mut_u8())
}
