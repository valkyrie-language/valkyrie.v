namespace std.adaptor.clr.io;

[host_provider(std::io::sleep)]
micro sleep(ms: i32): unit {
    __thread_sleep(ms)
}

[clr("System.Threading.Thread", "System.Threading.Thread", "Sleep")]
private micro __thread_sleep(milliseconds: i32): unit
