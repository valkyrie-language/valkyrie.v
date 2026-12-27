namespace std.adaptor.linux.text;

micro host_length(value: std.text.utf16): usize {
    return value.units().length()
}
