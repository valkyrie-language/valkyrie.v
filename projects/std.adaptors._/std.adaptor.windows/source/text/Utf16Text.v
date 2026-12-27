namespace std.adaptor.windows.text;

using std.adaptor.windows.text;
using std.text.{utf16, Utf16Text};

micro host_length(value: std.text.utf16): usize {
    return value.units().length()
}
