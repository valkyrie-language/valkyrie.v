namespace std.adaptor.wasi.text;

micro host_length(value: std.text.utf16): usize {
    return value.units().length()
}
