namespace nyar.analysis.test;

using nyar.analysis.integer;

micro magnitude_probe() -> i64 {
    let zero: IntegerMagnitude = integer_magnitude(10, [0,0]).unwrap()
    let one: IntegerMagnitude = integer_magnitude(10, [1]).unwrap()
    let max: IntegerMagnitude = integer_magnitude(16, [15,15,15,15,15,15,15,15,15,15,15,15,15,15,15,15]).unwrap()
    let power: IntegerMagnitude = magnitude_sum(max, one).unwrap()
    if power.bit_length != 65 || !integer_magnitude_is_single_bit(power) || integer_magnitude_u64(power).is_some() { return -1 }
    if integer_magnitude_u64(magnitude_difference(power, one).unwrap()).unwrap() != 0xffffffffffffffff { return -2 }
    if magnitude_difference(one, power).is_some() || magnitude_difference(max, max).unwrap().bit_length != 0 { return -3 }
    let square: IntegerMagnitude = magnitude_product(max, max).unwrap()
    if square.bit_length != 128 || square.limbs.length() != 4 || square.limbs⁅0⁆ != 1 || square.limbs⁅1⁆ != 0
        || square.limbs⁅2⁆ != 4294967294 || square.limbs⁅3⁆ != 4294967295 { return -4 }
    if magnitude_product(power, zero).unwrap().bit_length != 0 { return -5 }
    let forged: IntegerMagnitude = IntegerMagnitude { limbs: [0,0,1], bit_length: 1 }
    if integer_magnitude_u64(forged).is_some() || integer_magnitude_is_single_bit(forged) || magnitude_sum(forged, one).is_some() { return -6 }
    if integer_magnitude_valid(IntegerMagnitude { limbs: [1,0], bit_length: 32 }) { return -7 }
    if integer_magnitude_valid(IntegerMagnitude { limbs: [], bit_length: 1 }) { return -8 }
    if integer_magnitude_valid(IntegerMagnitude { limbs: [7], bit_length: 2 }) { return -9 }
    if magnitude_divide(one, zero).is_some() || magnitude_divide(forged, one).is_some() { return -10 }
    let division: MagnitudeDivision = magnitude_divide(power, max).unwrap()
    if integer_magnitude_u64(division.quotient).unwrap() != 1 || integer_magnitude_u64(division.remainder).unwrap() != 1 { return -11 }
    if !magnitude_bit(magnitude_shift_left(one, 97).unwrap(), 97) || magnitude_bit(power, 65) { return -12 }
    if magnitude_power(magnitude_from_u64(2), 64).unwrap().bit_length != 65 { return -13 }
    return 42
}

[test]
micro exact_magnitudes_preserve_carries_and_reject_invalid_values() {
    if magnitude_probe() != 42 { panic("incorrect exact arithmetic") }
}
