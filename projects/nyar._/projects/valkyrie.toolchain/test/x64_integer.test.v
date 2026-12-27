namespace valkyrie.toolchain.test;

using nyar.analysis.integer.{ExactInteger, magnitude_from_u64};
using nyar.analysis.integer.{IntegerDomain};
using valkyrie.toolchain.{x64_integer_bits};
using std.types.{Fine, Fail};

micro word_encoding(value: u64, negative: bool, signed: bool, width: usize) -> utf8 {
    let exact: ExactInteger = ExactInteger { negative: negative, magnitude: magnitude_from_u64(value) }
    let domain: IntegerDomain = IntegerDomain { width: width, signed: signed }
    match x64_integer_bits(exact, domain) {
        case Fine(bits): return "{bits}"
        case Fail(_): return "invalid"
    }
}

[test]
micro integer_word_encoding_is_bounded_and_excludes_negative_zero() {
    if word_encoding(1, true, true, 1) != "1" || word_encoding(1, false, true, 1) != "invalid" { panic("one bit") }
    if word_encoding(4, true, true, 3) != "4" || word_encoding(1, true, true, 3) != "7" { panic("excess high bits") }
    if word_encoding(0, true, true, 24) != "invalid" || word_encoding(1, true, false, 24) != "invalid" { panic("invalid sign") }
    if word_encoding(0x8000000000000000, true, true, 64) != "9223372036854775808" { panic("most negative") }
    if word_encoding(1, false, false, 65) != "invalid" { panic("oversized word") }
}
