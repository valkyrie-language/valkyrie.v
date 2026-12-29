namespace std.primitive;

# 浮点值的原始位模式：以单元素数组的只读地址重新解释为整数，不做数值转换。
[unsafe]
micro float64_bits(value: f64) -> u64 {
    let bits: [f64] = [value]
    let pointer: ◇u64 = bits.base_address() as ◇u64
    return pointer.◇
}

[unsafe]
micro float32_bits(value: f32) -> u32 {
    let bits: [f32] = [value]
    let pointer: ◇u32 = bits.base_address() as ◇u32
    return pointer.◇
}
micro float64_equal(left: f64, right: f64) -> bool {
    let lb: u64 = float64_bits(left)
    let rb: u64 = float64_bits(right)
    let magnitude_mask: u64 = 0x7fffffffffffffff as u64
    let exponent_mask: u64 = 0x7ff0000000000000 as u64
    let fraction_mask: u64 = 0x000fffffffffffff as u64
    if lb == rb {
        if (lb & exponent_mask) == exponent_mask && (lb & fraction_mask) != 0 {
            return false
        }
        return true
    }
    return (lb & magnitude_mask) == 0 && (rb & magnitude_mask) == 0
}

micro float32_equal(left: f32, right: f32) -> bool {
    let lb: u32 = float32_bits(left)
    let rb: u32 = float32_bits(right)
    let magnitude_mask: u32 = 0x7fffffff as u32
    let exponent_mask: u32 = 0x7f800000 as u32
    let fraction_mask: u32 = 0x007fffff as u32
    if lb == rb {
        if (lb & exponent_mask) == exponent_mask && (lb & fraction_mask) != 0 {
            return false
        }
        return true
    }
    return (lb & magnitude_mask) == 0 && (rb & magnitude_mask) == 0
}

micro float64_less(left: f64, right: f64) -> bool {
    let lb: u64 = float64_bits(left)
    let rb: u64 = float64_bits(right)
    let magnitude_mask: u64 = 0x7fffffffffffffff as u64
    let exponent_mask: u64 = 0x7ff0000000000000 as u64
    let fraction_mask: u64 = 0x000fffffffffffff as u64
    if (lb & exponent_mask) == exponent_mask && (lb & fraction_mask) != 0 { return false }
    if (rb & exponent_mask) == exponent_mask && (rb & fraction_mask) != 0 { return false }
    if lb == rb { return false }
    let l_negative: bool = (lb >> 63) != 0
    let r_negative: bool = (rb >> 63) != 0
    if l_negative != r_negative {
        return l_negative && (lb & magnitude_mask) != 0
    }
    if l_negative { return lb > rb }
    return lb < rb
}

micro float32_less(left: f32, right: f32) -> bool {
    let lb: u32 = float32_bits(left)
    let rb: u32 = float32_bits(right)
    let magnitude_mask: u32 = 0x7fffffff as u32
    let exponent_mask: u32 = 0x7f800000 as u32
    let fraction_mask: u32 = 0x007fffff as u32
    if (lb & exponent_mask) == exponent_mask && (lb & fraction_mask) != 0 { return false }
    if (rb & exponent_mask) == exponent_mask && (rb & fraction_mask) != 0 { return false }
    if lb == rb { return false }
    let l_negative: bool = (lb >> 31) != 0
    let r_negative: bool = (rb >> 31) != 0
    if l_negative != r_negative {
        return l_negative && (lb & magnitude_mask) != 0
    }
    if l_negative { return lb > rb }
    return lb < rb
}
