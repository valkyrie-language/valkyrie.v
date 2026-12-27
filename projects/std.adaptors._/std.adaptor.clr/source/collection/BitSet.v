namespace std.adaptor.clr.collections;

using std.collection;

private micro checked_bit_position(value: usize) -> i32 {
    if value > 2147483647 { std::types::panic("bit position exceeds platform limit") }
    return value as i32
}

private micro required_bit_capacity(index: usize) -> i32 {
    if index >= 2147483647 { std::types::panic("bit index exceeds platform capacity") }
    return (index + 1) as i32
}

[inline(always)]
private micro bit_set_new(): BitSet {
    return __bit_set_clr_new(0)
}

[inline(always)]
private micro bit_set_with_capacity(bits: usize): BitSet {
    return __bit_set_clr_new(checked_bit_position(bits))
}

[inline(always)]
private micro bit_set_set(bits: BitSet, index: usize): unit {
    if index >= (__bit_set_clr_length(bits) as usize) {
        __bit_set_clr_set_length(bits, required_bit_capacity(index))
    }

    __bit_set_clr_set_value(bits, checked_bit_position(index), true)
}

[inline(always)]
private micro bit_set_clear_bit(bits: BitSet, index: usize): unit {
    if index >= (__bit_set_clr_length(bits) as usize) {
        return
    }

    __bit_set_clr_set_value(bits, checked_bit_position(index), false)
}

[inline(always)]
private micro bit_set_get(bits: BitSet, index: usize): bool {
    return bit_set_clr_get_or_false(bits, index)
}

[inline(always)]
private micro bit_set_toggle(bits: BitSet, index: usize): unit {
    let value: bool = bit_set_clr_get_or_false(bits, index)
    if !value && index >= (__bit_set_clr_length(bits) as usize) {
        __bit_set_clr_set_length(bits, required_bit_capacity(index))
    }

    __bit_set_clr_set_value(bits, checked_bit_position(index), !value)
}

[inline(always)]
private micro bit_set_intersect(bits: BitSet, other: BitSet): unit {
    let self_length: usize = (__bit_set_clr_length(bits) as usize)
    let other_length: usize = (__bit_set_clr_length(other) as usize)
    let maximum_length: usize = if self_length > other_length { self_length } else { other_length }
    if self_length < maximum_length {
        __bit_set_clr_set_length(bits, checked_bit_position(maximum_length))
    }

    let mut i: usize = 0
    while i < maximum_length {
        __bit_set_clr_set_value(bits, checked_bit_position(i), bit_set_clr_get_or_false(bits, i) && bit_set_clr_get_or_false(other, i))
        i = i + 1
    }
}

[inline(always)]
private micro bit_set_union(bits: BitSet, other: BitSet): unit {
    let self_length: usize = (__bit_set_clr_length(bits) as usize)
    let other_length: usize = (__bit_set_clr_length(other) as usize)
    let maximum_length: usize = if self_length > other_length { self_length } else { other_length }
    if self_length < maximum_length {
        __bit_set_clr_set_length(bits, checked_bit_position(maximum_length))
    }

    let mut i: usize = 0
    while i < maximum_length {
        __bit_set_clr_set_value(bits, checked_bit_position(i), bit_set_clr_get_or_false(bits, i) || bit_set_clr_get_or_false(other, i))
        i = i + 1
    }
}

[inline(always)]
private micro bit_set_difference(bits: BitSet, other: BitSet): unit {
    let self_length: usize = (__bit_set_clr_length(bits) as usize)
    let mut i: usize = 0
    while i < self_length {
        __bit_set_clr_set_value(bits, checked_bit_position(i), bit_set_clr_get_or_false(bits, i) && !bit_set_clr_get_or_false(other, i))
        i = i + 1
    }
}

[inline(always)]
private micro bit_set_xor(bits: BitSet, other: BitSet): unit {
    let self_length: usize = (__bit_set_clr_length(bits) as usize)
    let other_length: usize = (__bit_set_clr_length(other) as usize)
    let maximum_length: usize = if self_length > other_length { self_length } else { other_length }
    if self_length < maximum_length {
        __bit_set_clr_set_length(bits, checked_bit_position(maximum_length))
    }

    let mut i: usize = 0
    while i < maximum_length {
        __bit_set_clr_set_value(bits, checked_bit_position(i), bit_set_clr_get_or_false(bits, i) != bit_set_clr_get_or_false(other, i))
        i = i + 1
    }
}

[inline(always)]
private micro bit_set_is_empty(bits: BitSet): bool {
    let length: usize = (__bit_set_clr_length(bits) as usize)
    let mut i: usize = 0
    while i < length {
        if __bit_set_clr_get(bits, checked_bit_position(i)) {
            return false
        }

        i = i + 1
    }

    return true
}

[inline(always)]
private micro bit_set_clear_all(bits: BitSet): unit {
    __bit_set_clr_set_all(bits, false)
}

[inline(always)]
private micro bit_set_clr_get_or_false(bits: BitSet, index: usize): bool {
    if index >= (__bit_set_clr_length(bits) as usize) {
        return false
    }

    return __bit_set_clr_get(bits, checked_bit_position(index))
}

[clr("System.Collections", "System.Collections.BitArray", ".ctor")]
private micro __bit_set_clr_new(length: i32): BitSet

[clr("System.Collections", "System.Collections.BitArray", "Get"), pure]
private micro __bit_set_clr_get(bits: BitSet, index: i32): bool

[clr("System.Collections", "System.Collections.BitArray", "Set")]
private micro __bit_set_clr_set_value(bits: BitSet, index: i32, value: bool): unit

[clr("System.Collections", "System.Collections.BitArray", "get_Length"), pure]
private micro __bit_set_clr_length(bits: BitSet): i32

[clr("System.Collections", "System.Collections.BitArray", "set_Length")]
private micro __bit_set_clr_set_length(bits: BitSet, length: i32): unit

[clr("System.Collections", "System.Collections.BitArray", "SetAll")]
private micro __bit_set_clr_set_all(bits: BitSet, value: bool): unit
