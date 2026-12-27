# std.adaptor.windows: 控制台 IO
# STD_OUTPUT_HANDLE = -11, STD_ERROR_HANDLE = -12（GetStdHandle 伪句柄）。

namespace std.adaptor.windows.console;

using std.adaptor.windows.io::{write_standard_stream};

[host_provider(std::console::write)]
micro print(msg: utf8): unit {
    write_standard_stream(4294967285, msg)
}

[host_provider(std::console::write_line)]
micro print_line(msg: utf8): unit {
    write_standard_stream(4294967285, msg)
    write_standard_stream(4294967285, "\n")
}

[host_provider(std::console::error_line)]
micro print_err(msg: utf8): unit {
    write_standard_stream(4294967284, msg)
    write_standard_stream(4294967284, "\n")
}
