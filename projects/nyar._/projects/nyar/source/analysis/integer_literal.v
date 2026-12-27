namespace nyar.analysis.integer;

using nyar.analysis.integer;

micro integer_magnitude_fits(value: IntegerMagnitude, domain: IntegerDomain) -> bool {
    if domain.width == 0 || !integer_magnitude_valid(value) { return false }
    if domain.signed { return value.bit_length < domain.width }
    return value.bit_length <= domain.width
}

micro integer_value_fits(value: ExactInteger, domain: IntegerDomain) -> bool {
    if !value.negative { return integer_magnitude_fits(value.magnitude, domain) }
    if !domain.signed || domain.width == 0 || !exact_integer_valid(value) { return false }
    if value.magnitude.bit_length < domain.width { return true }
    return value.magnitude.bit_length == domain.width && integer_magnitude_is_single_bit(value.magnitude)
}
