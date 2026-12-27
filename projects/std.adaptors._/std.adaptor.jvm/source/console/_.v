namespace std.adaptor.jvm.console;

using std.adaptor.jvm::{JavaPrintStream, JavaInputStream, jvm_system_out, jvm_system_err, jvm_system_in};

[host_provider(std::console::write)]
micro write(message: utf8): unit {
    __console_write(jvm_system_out(), message)
}

[host_provider(std::console::write_line)]
micro write_line(message: utf8): unit {
    __console_write_line(jvm_system_out(), message)
}

[host_provider(std::console::error_line)]
micro error_line(message: utf8): unit {
    __console_write_line(jvm_system_err(), message)
}

[host_provider(std::console::read_char)]
micro read_char(): i32 {
    return __console_read(jvm_system_in())
}

[jvm("java.io.PrintStream", "print")]
private micro __console_write(stream: JavaPrintStream, value: utf8): unit

[jvm("java.io.PrintStream", "println")]
private micro __console_write_line(stream: JavaPrintStream, value: utf8): unit

[jvm("java.io.InputStream", "read")]
private micro __console_read(stream: JavaInputStream): i32
