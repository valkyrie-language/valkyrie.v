namespace nyar.test;

using nyar.analysis.integer;
using nyar.analysis.integer.{IntegerMagnitude, ExactInteger, integer_magnitude, integer_magnitude_u64, nonnegative_integer, exact_opposite};
using std.types.{Option, Some, None};

micro integer_magnitude_probe() -> i64 {
    let edge: IntegerMagnitude = integer_magnitude(10, [1,2,8]).unwrap()
    if integer_magnitude_fits(edge, signed(8).unwrap()) { return -1 }
    if !integer_magnitude_fits(edge, unsigned(8).unwrap()) { return -2 }
    if integer_magnitude(2, [0,2]).is_some() || integer_magnitude(10, []).is_some() { return -3 }
    let zero: IntegerMagnitude = integer_magnitude(10, [0,0]).unwrap()
    if zero.bit_length != 0 || !integer_magnitude_fits(zero, signed(1).unwrap()) { return -4 }
    let max: IntegerMagnitude = integer_magnitude(10, [1,8,4,4,6,7,4,4,0,7,3,7,0,9,5,5,1,6,1,5]).unwrap()
    if integer_magnitude_u64(max).unwrap() != 0xffffffffffffffff { return -5 }
    let over: IntegerMagnitude = integer_magnitude(10, [1,8,4,4,6,7,4,4,0,7,3,7,0,9,5,5,1,6,1,6]).unwrap()
    if over.bit_length != 65 || integer_magnitude_u64(over).is_some() { return -6 }
    let wide: IntegerMagnitude = integer_magnitude(16, [1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0]).unwrap()
    if wide.bit_length != 129 || integer_magnitude_fits(wide, signed(129).unwrap()) { return -7 }
    if !integer_magnitude_fits(wide, unsigned(129).unwrap()) { return -8 }
    let minimum: ExactInteger = exact_opposite(nonnegative_integer(edge)).unwrap()
    if !integer_value_fits(minimum, signed(8).unwrap()) || integer_value_fits(minimum, unsigned(8).unwrap()) { return -9 }
    if integer_value_fits(exact_opposite(minimum).unwrap(), signed(8).unwrap()) { return -10 }
    if exact_opposite(nonnegative_integer(zero)).unwrap().negative { return -11 }
    let invalid: ExactInteger = ExactInteger { negative: true, magnitude: zero }
    if exact_opposite(invalid).is_some() || integer_value_fits(invalid, signed(8).unwrap()) { return -12 }
    let negative: ExactInteger = exact_opposite(nonnegative_integer(wide)).unwrap()
    if !integer_value_fits(negative, signed(129).unwrap()) || integer_value_fits(negative, signed(128).unwrap()) { return -13 }
    return 42
}

[test]
micro `integer magnitude checks domain before machine projection`() {
    if integer_magnitude_probe() != 42 { panic("integer magnitude mismatch") }
}
