namespace nyar.test;

using nyar.analysis.floating;
using nyar.analysis.integer;

private micro rounded_bits(n: u64, scale: i64, format: FloatingDomain) -> u64 {
    let input: DecimalInput = DecimalInput { coefficient: magnitude_from_u64(n), scale: scale }
    return integer_magnitude_u64(round_decimal(input, format).unwrap().bits).unwrap()
}

micro binary_rounding_probe() -> i64 {
    let half: FloatingDomain = FloatingDomain { exponent_bits: 5, precision: 11 }
    let brain: FloatingDomain = FloatingDomain { exponent_bits: 8, precision: 8 }
    if rounded_bits(1, 0, half) != 0x3c00 || rounded_bits(1, 0, brain) != 0x3f80 { return -1 }
    if rounded_bits(100048828125, -11, half) != 0x3c00 || rounded_bits(100146484375, -11, half) != 0x3c02 { return -2 }
    if rounded_bits(1000488281250000001, -18, half) != 0x3c01 { return -3 }
    if rounded_bits(298, -10, half) != 0 || rounded_bits(299, -10, half) != 1 { return -4 }
    if rounded_bits(65519, 0, half) != 0x7bff { return -5 }
    if round_decimal(DecimalInput { coefficient: magnitude_from_u64(65520), scale: 0 }, half).is_some() { return -6 }
    let small: FloatingDomain = FloatingDomain { exponent_bits: 3, precision: 3 }
    if rounded_bits(15625, -4, small) != 14 || rounded_bits(1, -1, small) != 2 { return -7 }
    return 42
}

[test]
micro decimal_values_round_once_in_the_bound_format() {
    if binary_rounding_probe() != 42 { panic("incorrect binary rounding") }
}
