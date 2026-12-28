namespace std.text;

using std.text;
using std.memory.{Storage};
using std.collection.{Array};

# The caller supplies a fresh, writable, already validated byte sequence
# whose owner outlives every use of the result in this execution scope.
[unsafe]
private micro utf8_from_span(source: ◆u8, count: usize) -> Utf8Text {
    let block: Storage<u8> = Storage::<u8> { _base: source, _capacity: count, _stride: 1, _alignment: 1 }
    let bytes: [u8] = Array::<u8> { _storage: block }
    return Utf8Text::from_bytes_unchecked(bytes)
}

[unsafe]
private micro utf8_data(text: Utf8Text) -> ◇u8 { return text.bytes().base_address() }

private micro utf8_size(text: Utf8Text) -> usize { return text.byte_length() }
