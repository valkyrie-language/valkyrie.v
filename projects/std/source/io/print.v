namespace std.io;

using std.text.{utf8};

using std.io;

micro print(message: utf8): unit {
    std.console.write(message)
}

micro print_line(message: utf8): unit {
    std.console.write_line(message)
}

micro error(message: utf8): unit {
    std.console.error_line(message)
}

micro trace(message: utf8): unit {
    std.console.error_line(message)
}

micro debug(message: utf8): unit {
    print_line(message)
}

