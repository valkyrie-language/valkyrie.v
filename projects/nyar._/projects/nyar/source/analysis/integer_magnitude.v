namespace nyar.analysis.integer;

using nyar.analysis.integer;
using std.collection.{ArrayList};
using std.types.{Option, Some, None};

# A non-negative integer in base 2^32, least significant limb first.
# Zero has no limbs. A product and two additional limbs fit exactly in u64.
private micro limb_bits() -> usize { return 32 }
private micro limb_base() -> u64 { return (1 as u64) << (limb_bits() as u64) }

structure IntegerMagnitude {
    limbs: [u32]
    bit_length: usize
}

private micro high_bits(word: u32) -> usize {
    let mut high: u32 = word
    let mut bits: usize = 0
    while high > 0 {
        high = high / 2
        bits = bits + 1
    }
    return bits
}

# Compare the quotient and remainder instead of trusting a cached width.
micro integer_magnitude_valid(value: IntegerMagnitude) -> bool {
    let size: usize = value.limbs.length()
    if size == 0 { return value.bit_length == 0 }
    if value.bit_length == 0 || (value.bit_length - 1) / limb_bits() != size - 1 { return false }
    return high_bits(value.limbs⁅size - 1⁆) == (value.bit_length - 1) % limb_bits() + 1
}

private micro magnitude_from_limbs(words: [u32]) -> Option<IntegerMagnitude> {
    let mut bits: usize = 0
    if words.length() != 0 {
        let last: usize = words.length() - 1
        let head: usize = high_bits(words⁅last⁆)
        if head == 0 { return None }
        bits = last * limb_bits() + head
        if bits == 0 || (bits - 1) / limb_bits() != last { return None }
    }
    return Some(IntegerMagnitude { limbs: words, bit_length: bits })
}

# The largest step is (B - 1)^2 + 2(B - 1) = B^2 - 1, where B = 2^32.
private micro accumulate_limb(word: u32, factor: u32, addend: u32, carry: u64) -> u64 {
    return (word as u64) * (factor as u64) + (addend as u64) + carry
}

# Horner step: words = words * factor + digit, with factor >= 2.
private micro magnitude_scale_add(mut words: ArrayList<u32>, factor: u32, digit: u32) -> unit {
    let mut carry: u64 = digit as u64
    let mut i: usize = 0
    while i < words.length() {
        let value: u64 = accumulate_limb(words⁅i⁆, factor, 0, carry)
        words⁅i⁆ = (value % limb_base()) as u32
        carry = value / limb_base()
        i = i + 1
    }
    if carry != 0 { words.push(carry as u32) }
}

micro integer_magnitude(radix: u32, digits: [u32]) -> Option<IntegerMagnitude> {
    if radix < 2 || digits.length() == 0 { return None }
    let mut words: ArrayList<u32> = ArrayList::new(0)
    let mut i: usize = 0
    while i < digits.length() {
        let digit: u32 = digits⁅i⁆
        if digit >= radix { return None }
        magnitude_scale_add(words, radix, digit)
        i = i + 1
    }
    return magnitude_from_limbs(words.to_array())
}

# Exact sums do not inherit the width or the overflow policy of a caller.
micro magnitude_sum(left: IntegerMagnitude, right: IntegerMagnitude) -> Option<IntegerMagnitude> {
    if !integer_magnitude_valid(left) || !integer_magnitude_valid(right) { return None }
    let mut words: ArrayList<u32> = ArrayList::new(left.limbs.length())
    let mut i: usize = 0
    let mut carry: u64 = 0
    while i < left.limbs.length() || i < right.limbs.length() {
        let mut a: u32 = 0
        let mut b: u32 = 0
        if i < left.limbs.length() { a = left.limbs⁅i⁆ }
        if i < right.limbs.length() { b = right.limbs⁅i⁆ }
        let next: u64 = (a as u64) + (b as u64) + carry
        words.push((next % limb_base()) as u32)
        carry = next / limb_base()
        i = i + 1
    }
    if carry != 0 { words.push(carry as u32) }
    return magnitude_from_limbs(words.to_array())
}

# Subtraction is partial on the naturals. A final borrow has no result.
micro magnitude_difference(left: IntegerMagnitude, right: IntegerMagnitude) -> Option<IntegerMagnitude> {
    if !integer_magnitude_valid(left) || !integer_magnitude_valid(right) || left.bit_length < right.bit_length { return None }
    let mut words: ArrayList<u32> = ArrayList::new(left.limbs.length())
    let mut i: usize = 0
    let mut borrow: u64 = 0
    while i < left.limbs.length() {
        let a: u64 = left.limbs⁅i⁆ as u64
        let mut b: u64 = borrow
        if i < right.limbs.length() { b = b + (right.limbs⁅i⁆ as u64) }
        if a < b {
            words.push((limb_base() + a - b) as u32)
            borrow = 1
        }
        else {
            words.push((a - b) as u32)
            borrow = 0
        }
        i = i + 1
    }
    if borrow != 0 { return None }
    while words.length() > 0 && words⁅words.length() - 1⁆ == 0 { words.pop() }
    return magnitude_from_limbs(words.to_array())
}

micro magnitude_product(left: IntegerMagnitude, right: IntegerMagnitude) -> Option<IntegerMagnitude> {
    if !integer_magnitude_valid(left) || !integer_magnitude_valid(right) { return None }
    if left.bit_length == 0 || right.bit_length == 0 { return magnitude_from_limbs([]) }
    let mut words: ArrayList<u32> = ArrayList::new(left.limbs.length())
    let mut i: usize = 0
    while i < left.limbs.length() {
        let mut carry: u64 = 0
        let mut j: usize = 0
        while j < right.limbs.length() {
            let k: usize = i + j
            if k == words.length() { words.push(0) }
            let step: u64 = accumulate_limb(left.limbs⁅i⁆, right.limbs⁅j⁆, words⁅k⁆, carry)
            words⁅k⁆ = (step % limb_base()) as u32
            carry = step / limb_base()
            j = j + 1
        }
        if carry != 0 { words.push(carry as u32) }
        i = i + 1
    }
    return magnitude_from_limbs(words.to_array())
}

micro magnitude_from_u64(value: u64) -> IntegerMagnitude {
    if value == 0 { return magnitude_from_limbs([]).unwrap() }
    let low: u32 = (value % limb_base()) as u32
    let high: u32 = (value / limb_base()) as u32
    if high == 0 { return magnitude_from_limbs([low]).unwrap() }
    return magnitude_from_limbs([low, high]).unwrap()
}

micro magnitude_bit(value: IntegerMagnitude, index: usize) -> bool {
    if index >= value.bit_length { return false }
    let offset: u32 = (index % limb_bits()) as u32
    return (value.limbs⁅index / limb_bits()⁆ & ((1 as u32) << offset)) != 0
}

micro magnitude_shift_left(value: IntegerMagnitude, count: usize) -> Option<IntegerMagnitude> {
    if !integer_magnitude_valid(value) || value.bit_length + count < count { return None }
    if value.bit_length == 0 { return magnitude_from_limbs([]) }
    let whole: usize = count / limb_bits()
    let factor: u64 = (1 as u64) << ((count % limb_bits()) as u64)
    let mut words: ArrayList<u32> = ArrayList::new(whole + value.limbs.length())
    while words.length() < whole { words.push(0) }
    let mut carry: u64 = 0
    let mut i: usize = 0
    while i < value.limbs.length() {
        let step: u64 = (value.limbs⁅i⁆ as u64) * factor + carry
        words.push((step % limb_base()) as u32)
        carry = step / limb_base()
        i = i + 1
    }
    if carry != 0 { words.push(carry as u32) }
    return magnitude_from_limbs(words.to_array())
}

micro magnitude_power(base: IntegerMagnitude, exponent: usize) -> Option<IntegerMagnitude> {
    if !integer_magnitude_valid(base) { return None }
    let mut value: IntegerMagnitude = integer_magnitude(2, [1]).unwrap()
    let mut factor: IntegerMagnitude = base
    let mut remaining: usize = exponent
    while remaining > 0 {
        if remaining % 2 != 0 {
            match magnitude_product(value, factor) {
                case None: return None
                case Some(product): value = product
            }
        }
        remaining = remaining / 2
        if remaining > 0 {
            match magnitude_product(factor, factor) {
                case None: return None
                case Some(square): factor = square
            }
        }
    }
    return Some(value)
}

structure MagnitudeDivision {
    quotient: IntegerMagnitude
    remainder: IntegerMagnitude
}

# Long division visits only the bits of the quotient, not leading zeroes.
micro magnitude_divide(numerator: IntegerMagnitude, divisor: IntegerMagnitude) -> Option<MagnitudeDivision> {
    if !integer_magnitude_valid(numerator) || !integer_magnitude_valid(divisor) || divisor.bit_length == 0 { return None }
    let mut digits: ArrayList<u32> = ArrayList::new(0)
    let mut rest: IntegerMagnitude = numerator
    if numerator.bit_length >= divisor.bit_length {
        let mut bits: usize = numerator.bit_length - divisor.bit_length + 1
        while bits > 0 {
            bits = bits - 1
            let aligned: IntegerMagnitude = magnitude_shift_left(divisor, bits).unwrap()
            match magnitude_difference(rest, aligned) {
                case None: digits.push(0)
                case Some(next):
                    rest = next
                    digits.push(1)
            }
        }
    }
    else { digits.push(0) }
    let result: IntegerMagnitude = integer_magnitude(2, digits.to_array()).unwrap()
    return Some(MagnitudeDivision { quotient: result, remainder: rest })
}

micro integer_magnitude_is_single_bit(value: IntegerMagnitude) -> bool {
    if !integer_magnitude_valid(value) || value.bit_length == 0 { return false }
    let high: usize = value.limbs.length() - 1
    let mut i: usize = 0
    while i < high {
        if value.limbs⁅i⁆ != 0 { return false }
        i = i + 1
    }
    let word: u32 = value.limbs⁅high⁆
    return (word & (word - (1 as u32))) == 0
}

micro integer_magnitude_u64(value: IntegerMagnitude) -> Option<u64> {
    if !integer_magnitude_valid(value) || value.bit_length > 64 { return None }
    let mut result: u64 = 0
    let mut index: usize = value.limbs.length()
    while index > 0 {
        index = index - 1
        result = result * limb_base() + (value.limbs⁅index⁆ as u64)
    }
    return Some(result)
}
