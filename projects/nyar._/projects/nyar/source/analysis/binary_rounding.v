namespace nyar.analysis.floating;

using nyar.analysis.floating;
using nyar.analysis.integer;
using std.types.{Option, Some, None};

# The literal denotes coefficient * 10^scale. A prefix is a separate call.
structure DecimalInput {
    coefficient: IntegerMagnitude
    scale: i64
}

# IEEE-style binary interchange encoding, independent of target byte order.
structure BinaryConstant {
    format: FloatingDomain
    bits: IntegerMagnitude
}

# A finite encoding may have a sign bit, but never an all-ones exponent.
micro binary_constant_valid(value: BinaryConstant, domain: FloatingDomain) -> bool {
    if domain.precision < 2 || domain.exponent_bits < 2 { return false }
    if value.format.precision != domain.precision || value.format.exponent_bits != domain.exponent_bits { return false }
    if !integer_magnitude_valid(value.bits) { return false }
    let width: usize = domain.precision + domain.exponent_bits
    if width < domain.precision || value.bits.bit_length > width { return false }
    let mut i: usize = domain.precision - 1
    while i < width - 1 {
        if !magnitude_bit(value.bits, i) { return true }
        i = i + 1
    }
    return false
}

private micro finite_binary(bits: IntegerMagnitude, domain: FloatingDomain) -> Option<BinaryConstant> {
    let result: BinaryConstant = BinaryConstant { format: domain, bits: bits }
    if !binary_constant_valid(result, domain) { return None }
    return Some(result)
}

# Scale by powers of two before the single rounding decision. The denominator
# is nonzero and the input sizes have already passed the work limit.
private micro rounded_ratio(top: IntegerMagnitude, bottom: IntegerMagnitude, shift: i64) -> IntegerMagnitude {
    let mut numerator: IntegerMagnitude = top
    let mut denominator: IntegerMagnitude = bottom
    if shift >= 0 { numerator = magnitude_shift_left(top, shift as usize).unwrap() }
    else { denominator = magnitude_shift_left(bottom, (0 - shift) as usize).unwrap() }
    let division: MagnitudeDivision = magnitude_divide(numerator, denominator).unwrap()
    let twice: IntegerMagnitude = magnitude_shift_left(division.remainder, 1).unwrap()
    match magnitude_difference(twice, denominator) {
        case None: return division.quotient
        case Some(delta):
            if delta.bit_length == 0 && !magnitude_bit(division.quotient, 0) { return division.quotient }
            return magnitude_sum(division.quotient, integer_magnitude(2, [1]).unwrap()).unwrap()
    }
}

private micro ratio_exponent(top: IntegerMagnitude, bottom: IntegerMagnitude) -> i64 {
    let guess: i64 = (top.bit_length as i64) - (bottom.bit_length as i64)
    if guess >= 0 {
        if magnitude_difference(top, magnitude_shift_left(bottom, guess as usize).unwrap()).is_none() { return guess - 1 }
    }
    else if magnitude_difference(magnitude_shift_left(top, (0 - guess) as usize).unwrap(), bottom).is_none() { return guess - 1 }
    return guess
}

# Work limit of this evaluator, not a restriction on type declarations.
private micro decimal_work_bits() -> i64 { return 65536 }

micro round_decimal(input: DecimalInput, domain: FloatingDomain) -> Option<BinaryConstant> {
    if !integer_magnitude_valid(input.coefficient) || domain.precision < 2 || domain.exponent_bits < 2 { return None }
    if input.coefficient.bit_length == 0 { return finite_binary(input.coefficient, domain) }
    let budget: i64 = decimal_work_bits()
    if domain.exponent_bits > 62 || domain.precision > budget as usize || input.coefficient.bit_length > budget as usize { return None }
    let fraction: i64 = (domain.precision as i64) - 1
    let bias: i64 = ((1 as i64) << ((domain.exponent_bits as i64) - 1)) - 1
    let floor: i64 = 1 - bias
    # 10^k >= 2^k. Reject impossible finite results or identify certain
    # underflow before negating a potentially minimum signed exponent.
    if input.scale > bias { return None }
    if input.scale < floor - fraction - (input.coefficient.bit_length as i64) {
        return finite_binary(integer_magnitude(2, [0]).unwrap(), domain)
    }
    if input.scale > budget / 4 || input.scale < 0 - budget / 4 { return None }
    let mut scale: i64 = input.scale
    if scale < 0 { scale = 0 - scale }
    let power: IntegerMagnitude = magnitude_power(integer_magnitude(10, [1, 0]).unwrap(), scale as usize).unwrap()
    let mut top: IntegerMagnitude = input.coefficient
    let mut bottom: IntegerMagnitude = integer_magnitude(2, [1]).unwrap()
    if input.scale < 0 { bottom = power }
    else { top = magnitude_product(top, power).unwrap() }
    let mut exponent: i64 = ratio_exponent(top, bottom)
    if exponent > bias { return None }
    if exponent < floor - fraction - 1 { return finite_binary(integer_magnitude(2, [0]).unwrap(), domain) }
    if exponent < floor { exponent = floor }
    let significand: IntegerMagnitude = rounded_ratio(top, bottom, fraction - exponent)
    # Include the hidden leading bit in the sum. Its carry advances the
    # exponent at both the subnormal boundary and powers of two.
    let offset: IntegerMagnitude = magnitude_from_u64((exponent - floor) as u64)
    let encoded: IntegerMagnitude = magnitude_shift_left(offset, fraction as usize).unwrap()
    return finite_binary(magnitude_sum(encoded, significand).unwrap(), domain)
}
