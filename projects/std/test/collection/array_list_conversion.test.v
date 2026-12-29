namespace std.collection.test;

using std.collection.{ArrayList};
using std.types.{panic};

structure ArrayConversionPair {
    a: i64
    b: i64
}

[test]
micro array_list_conversion_preserves_text_and_record_elements() {
    let mut words: ArrayList<utf8> = ArrayList::new(2)
    words.push("hi")
    let mut pairs: ArrayList<ArrayConversionPair> = ArrayList::new(2)
    pairs.push(ArrayConversionPair { a: 1, b: 2 })

    let arr_pairs: [ArrayConversionPair] = pairs.to_array()
    let arr_words: [utf8] = words.to_array()
    if arr_pairs.length() != 1 || arr_words.length() != 1 {
        panic("to_array must preserve visible element count")
    }
    if arr_pairs⁅0⁆.a != 1 || arr_pairs⁅0⁆.b != 2 {
        panic("to_array must copy record element values")
    }
    if arr_words⁅0⁆ != "hi" {
        panic("to_array must preserve utf8 elements")
    }
}
