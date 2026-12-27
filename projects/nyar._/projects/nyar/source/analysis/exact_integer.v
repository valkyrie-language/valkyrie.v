namespace nyar.analysis.integer;

using nyar.analysis.integer;
using std.types.{Option, Some, None};

# Mathematical integers have one zero and no declared bit width.
structure ExactInteger {
    negative: bool
    magnitude: IntegerMagnitude
}

micro nonnegative_integer(magnitude: IntegerMagnitude) -> ExactInteger {
    return ExactInteger { negative: false, magnitude: magnitude }
}

micro exact_integer_valid(value: ExactInteger) -> bool {
    return integer_magnitude_valid(value.magnitude) && (!value.negative || value.magnitude.bit_length != 0)
}

micro exact_opposite(value: ExactInteger) -> Option<ExactInteger> {
    if !exact_integer_valid(value) { return None }
    return Some(ExactInteger { negative: !value.negative && value.magnitude.bit_length != 0, magnitude: value.magnitude })
}
