# std.adaptor.linux: 控制台 IO
# x86-64 机器码目标经 `console.write` operator 直接写出 UTF-8 原始字节：
# 后端按冻结的数组合同把 `Utf8Text` gather 成连续字节并执行 `write(2)`。
# 标准输出文件描述符 1，标准错误 2。

namespace std.adaptor.linux.console;

[host_provider(std::console::write)]
micro print(msg: utf8): unit {
    __console_x86_64_write(1, msg)
}

[host_provider(std::console::write_line)]
micro print_line(msg: utf8): unit {
    __console_x86_64_write(1, msg)
    __console_x86_64_write(1, "\n")
}

[host_provider(std::console::error_line)]
micro print_err(msg: utf8): unit {
    __console_x86_64_write(2, msg)
}

[host_provider(std::console::read_line)]
micro read_line(): utf8 {
    return ""
}

# 机器后端冻结的控制台 operator：句柄按平台解释（Linux fd），
# 消息是 `Utf8Text` 对象；空体由后端按 `console.write` 计划展开。
[x86_64_operator("console.write")]
private micro __console_x86_64_write(handle: i64, message: utf8): unit { }
