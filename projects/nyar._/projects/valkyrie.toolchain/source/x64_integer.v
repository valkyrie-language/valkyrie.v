namespace valkyrie.toolchain;

using nyar.analysis.integer.{ExactInteger, integer_magnitude_u64};
using nyar.analysis.integer.{IntegerDomain, integer_value_fits};
using std.types.{Result, Fine, Fail, Some, None};

# A negative value -m has the low-width encoding (2^width - 1) - (m - 1).
# Both subtractions are exact, including for the most negative signed word.
micro x64_integer_bits(value: ExactInteger, domain: IntegerDomain) -> Result<u64, utf8> {
    if domain.width == 0 || domain.width > 64 { return Fail("integer does not fit one x64 word") }
    if !integer_value_fits(value, domain) { return Fail("invalid integer constant for word layout") }
    let magnitude: u64 = match integer_magnitude_u64(value.magnitude) {
        case Some(result): result
        case None: return Fail("integer constant exceeds target carrier")
    }
    if !value.negative { return Fine(magnitude) }
    let all_bits: u64 = 0xffffffffffffffff
    let mask: u64 = all_bits >> ((64 - domain.width) as u64)
    return Fine(mask - (magnitude - 1))
}
