namespace std.adaptor.jvm.collections;

using std.collection;

private micro checked_bit_position(value: usize) -> i32 {
    if value > 2147483647 { std::types::panic("bit position exceeds platform limit") }
    return value as i32
}

[inline(always)]
private micro bit_set_new(): BitSet {
    return __bit_set_jvm_new()
}

[inline(always)]
private micro bit_set_with_capacity(bits: usize): BitSet {
    return __bit_set_jvm_new_with_capacity(checked_bit_position(bits))
}

[inline(always)]
private micro bit_set_set(bits: BitSet, index: usize): unit {
    __bit_set_jvm_set(bits, checked_bit_position(index))
}

[inline(always)]
private micro bit_set_clear_bit(bits: BitSet, index: usize): unit {
    __bit_set_jvm_clear_index(bits, checked_bit_position(index))
}

[inline(always)]
private micro bit_set_get(bits: BitSet, index: usize): bool {
    return __bit_set_jvm_get(bits, checked_bit_position(index))
}

[inline(always)]
private micro bit_set_toggle(bits: BitSet, index: usize): unit {
    __bit_set_jvm_flip(bits, checked_bit_position(index))
}

[inline(always)]
private micro bit_set_intersect(bits: BitSet, other: BitSet): unit {
    __bit_set_jvm_and(bits, other)
}

[inline(always)]
private micro bit_set_union(bits: BitSet, other: BitSet): unit {
    __bit_set_jvm_or(bits, other)
}

[inline(always)]
private micro bit_set_difference(bits: BitSet, other: BitSet): unit {
    __bit_set_jvm_and_not(bits, other)
}

[inline(always)]
private micro bit_set_xor(bits: BitSet, other: BitSet): unit {
    __bit_set_jvm_xor(bits, other)
}

[inline(always)]
private micro bit_set_is_empty(bits: BitSet): bool {
    return __bit_set_jvm_is_empty(bits)
}

[inline(always)]
private micro bit_set_clear_all(bits: BitSet): unit {
    __bit_set_jvm_clear_all(bits)
}

[jvm("java.util.BitSet", "<init>")]
private micro __bit_set_jvm_new(): BitSet

[jvm("java.util.BitSet", "<init>")]
private micro __bit_set_jvm_new_with_capacity(bits: i32): BitSet

[jvm("java.util.BitSet", "set")]
private micro __bit_set_jvm_set(bits: BitSet, index: i32): unit

[jvm("java.util.BitSet", "clear")]
private micro __bit_set_jvm_clear_index(bits: BitSet, index: i32): unit

[jvm("java.util.BitSet", "get"), pure]
private micro __bit_set_jvm_get(bits: BitSet, index: i32): bool

[jvm("java.util.BitSet", "flip")]
private micro __bit_set_jvm_flip(bits: BitSet, index: i32): unit

[jvm("java.util.BitSet", "and")]
private micro __bit_set_jvm_and(bits: BitSet, other: BitSet): unit

[jvm("java.util.BitSet", "or")]
private micro __bit_set_jvm_or(bits: BitSet, other: BitSet): unit

[jvm("java.util.BitSet", "xor")]
private micro __bit_set_jvm_xor(bits: BitSet, other: BitSet): unit

[jvm("java.util.BitSet", "andNot")]
private micro __bit_set_jvm_and_not(bits: BitSet, other: BitSet): unit

[jvm("java.util.BitSet", "isEmpty"), pure]
private micro __bit_set_jvm_is_empty(bits: BitSet): bool

[jvm("java.util.BitSet", "clear")]
private micro __bit_set_jvm_clear_all(bits: BitSet): unit
