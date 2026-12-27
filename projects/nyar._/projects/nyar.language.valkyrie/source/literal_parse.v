namespace nyar.language.valkyrie;

using nyar.language.valkyrie;
using nyar.analysis.floating.{DecimalInput};
using nyar.analysis.integer.{integer_magnitude_fits, signed};
using nyar.analysis.integer.{IntegerMagnitude, integer_magnitude, integer_magnitude_u64};
using std.collection.{ArrayList};
using std.types.{Option, Some, None, Result, Fine, Fail};

private micro literal_digit(byte: u8) -> u32 {
    if byte >= b'0' && byte <= b'9' { return (byte - b'0') as u32 }
    if byte >= b'a' && byte <= b'f' { return (byte - b'a') as u32 + 10 }
    if byte >= b'A' && byte <= b'F' { return (byte - b'A') as u32 + 10 }
    return 16
}

# A separator is only legal between two digits of the same run. A single
# separator before a suffix is consumed separately by literal_body_end.
private micro literal_digits(text: utf8, start: usize, end: usize, radix: u32, mut digits: ArrayList<u32>) -> usize {
    let mut at: usize = start
    while at < end {
        let byte: u8 = text.byte_at(at)
        if byte == b'_' {
            if at == start || at + 1 >= end || literal_digit(text.byte_at(at + 1)) >= radix { break }
        }
        else {
            let digit: u32 = literal_digit(byte)
            if digit >= radix { break }
            digits.push(digit)
        }
        at = at + 1
    }
    return at
}

private micro literal_radix(text: utf8) -> u32 {
    if text.byte_length() < 2 || text.byte_at(0) != b'0' { return 10 }
    let marker: u8 = text.byte_at(1)
    if marker == b'x' || marker == b'X' { return 16 }
    if marker == b'b' || marker == b'B' { return 2 }
    if marker == b'o' || marker == b'O' { return 8 }
    return 10
}

# The spelling names a declaration. No width or target is selected here.
private micro literal_suffix(text: utf8, floating: bool) -> utf8 {
    let end: usize = text.byte_length()
    if end < 3 || literal_digit(text.byte_at(0)) >= 10 { return "" }
    let mut at: usize = end
    if !floating && text.ends_with("size") { at = end - 4 }
    else {
        while at > 0 && literal_digit(text.byte_at(at - 1)) < 10 { at = at - 1 }
        if at == end || text.byte_at(at) == b'0' { return "" }
    }
    if at < 2 { return "" }
    let prefix: u8 = text.byte_at(at - 1)
    if floating {
        if prefix != b'f' || literal_radix(text) != 10 { return "" }
    }
    else if prefix != b'i' && prefix != b'u' { return "" }
    return text.slice(at - 1, end - at + 1)
}

private micro literal_body_end(text: utf8, suffix: utf8) -> usize {
    let end: usize = text.byte_length() - suffix.byte_length()
    if suffix.byte_length() > 0 && end > 0 && text.byte_at(end - 1) == b'_' { return end - 1 }
    return end
}

micro valkyrie_has_integer_suffix(text: utf8) -> bool {
    return valkyrie_integer_literal_type(text).byte_length() != 0
}

micro valkyrie_integer_literal_type(text: utf8) -> utf8 {
    return literal_suffix(text, false)
}

micro valkyrie_integer_magnitude(text: utf8) -> Option<IntegerMagnitude> {
    let radix: u32 = literal_radix(text)
    let start: usize = if radix == 10 { 0 as usize } else { 2 as usize }
    let end: usize = literal_body_end(text, valkyrie_integer_literal_type(text))
    if start >= end { return None }
    let mut digits: ArrayList<u32> = ArrayList::new(end - start)
    if literal_digits(text, start, end, radix, digits) != end { return None }
    return integer_magnitude(radix, digits.to_array())
}

micro valkyrie_float_suffix(text: utf8) -> utf8 {
    return literal_suffix(text, true)
}

# Accumulate below zero so the asymmetric lower bound is representable.
private micro literal_exponent(text: utf8, start: usize, end: usize) -> Option<i64> {
    if start == end { return None }
    let sign: u8 = text.byte_at(start)
    let negative: bool = sign == b'-'
    let mut at: usize = start
    if negative || sign == b'+' { at = at + 1 }
    let first: usize = at
    if first == end { return None }
    let maximum: i64 = 9223372036854775807
    let limit: i64 = if negative { -maximum - 1 } else { -maximum }
    let mut value: i64 = 0
    while at < end {
        if text.byte_at(at) == b'_' {
            if at == first || at + 1 == end { return None }
            at = at + 1
        }
        let digit: i64 = literal_digit(text.byte_at(at)) as i64
        if digit >= 10 || value < limit / 10 { return None }
        value = value * 10
        if value < limit + digit { return None }
        value = value - digit
        at = at + 1
    }
    if negative { return Some(value) }
    return Some(-value)
}

micro valkyrie_float_input(text: utf8) -> Option<DecimalInput> {
    let suffix: utf8 = valkyrie_float_suffix(text)
    let end: usize = literal_body_end(text, suffix)
    let mut digits: ArrayList<u32> = ArrayList::new(end)
    let mut at: usize = literal_digits(text, 0, end, 10, digits)
    if at == 0 { return None }
    let mut fraction: i64 = 0
    if at < end && text.byte_at(at) == b'.' {
        let whole: usize = digits.length()
        at = literal_digits(text, at + 1, end, 10, digits)
        if digits.length() == whole { return None }
        fraction = (digits.length() - whole) as i64
        if fraction < 0 { return None }
    }
    let mut exponent: i64 = 0
    if at < end {
        if text.byte_at(at) != b'e' && text.byte_at(at) != b'E' { return None }
        match literal_exponent(text, at + 1, end) {
            case Some(value): exponent = value
            case None: return None
        }
    }
    else if fraction == 0 && suffix.byte_length() == 0 { return None }
    let maximum: i64 = 9223372036854775807
    if exponent < -maximum - 1 + fraction { return None }
    match integer_magnitude(10, digits.to_array()) {
        case Some(value): return Some(DecimalInput { coefficient: value, scale: exponent - fraction })
        case None: return None
    }
}

micro valkyrie_parse_i64_literal(text: utf8) -> Result<i64, utf8> {
    match valkyrie_integer_magnitude(text) {
        case None: return Fail("invalid integer literal")
        case Some(value):
            if !integer_magnitude_fits(value, signed(64).unwrap()) { return Fail("value exceeds signed 64 bits") }
            return Fine(integer_magnitude_u64(value).unwrap() as i64)
    }
}
