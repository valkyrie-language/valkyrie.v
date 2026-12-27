namespace nyar.language.valkyrie.test;

using nyar.language.valkyrie;
using nyar.analysis.floating.{DecimalInput};
using nyar.analysis.integer.{integer_magnitude_u64};

micro decimal_input_probe() -> i64 {
    # 2^64 + 1 differs from the adjacent power of two beyond host precision.
    let wide: DecimalInput = valkyrie_float_input("18_446_744_073_709_551_61.7e-2_f24").unwrap()
    let limbs: [u32] = wide.coefficient.limbs
    if limbs.length() != 3 || limbs⁅0⁆ != 1 || limbs⁅1⁆ != 0 || limbs⁅2⁆ != 1 { return -1 }
    if wide.scale != -3 || valkyrie_float_suffix("1.7e-2_f24") != "f24" { return -2 }
    let scaled: DecimalInput = valkyrie_float_input("0.00_10E+1_2").unwrap()
    if scaled.scale != 8 || integer_magnitude_u64(scaled.coefficient).unwrap() != 10 { return -3 }
    if valkyrie_float_input("0f128").unwrap().coefficient.bit_length != 0 { return -4 }
    if valkyrie_float_suffix("0.1") != "" || valkyrie_float_suffix("0xff32") != "" { return -5 }
    let maximum: i64 = 9223372036854775807
    if valkyrie_float_input("1e9223372036854775807").unwrap().scale != maximum { return -6 }
    if valkyrie_float_input("1e-9223372036854775808").unwrap().scale != -maximum - 1 { return -7 }
    if valkyrie_float_input("1.0e-9223372036854775807").unwrap().scale != -maximum - 1 { return -8 }
    let invalid: [utf8] = ["", "1", "-1.0", "+1e2", ".2", "1.", "1..0", "1.0 ", "1e", "1e+", "1e--2", "1e2e3",
        "_1.0", "1_.0", "1._0", "1.0_", "1__2.0", "1.0_e1", "1e_2", "1e+_2", "1e2__3", "1e2_", "1e2__f24",
        "1.0f", "1.0f_32", "1.0f24x", "1.0u8", "1.0f0", "0xf32", "1e9223372036854775808", "1e-9223372036854775809", "1.0e-9223372036854775808"]
    let mut i: usize = 0
    while i < invalid.length() {
        if valkyrie_float_input(invalid⁅i⁆).is_some() { return -20 - i as i64 }
        i = i + 1
    }
    return 42
}

micro integer_input_probe() -> i64 {
    if valkyrie_integer_literal_type("0_usize") != "usize" || valkyrie_integer_literal_type("42i24") != "i24" { return -1 }
    if valkyrie_has_integer_suffix("1l") || valkyrie_has_integer_suffix("0xff32") { return -2 }
    if integer_magnitude_u64(valkyrie_integer_magnitude("0xAf_E0_u32").unwrap()).unwrap() != 45024 { return -3 }
    if integer_magnitude_u64(valkyrie_integer_magnitude("0b1_01i8").unwrap()).unwrap() != 5 { return -4 }
    if integer_magnitude_u64(valkyrie_integer_magnitude("0o7_7").unwrap()).unwrap() != 63 { return -5 }
    let invalid: [utf8] = ["", "1l", "1u", "1uli", "1__u8", "1_u_8", "_1", "1_", "1__2", "-1", "+1", "1 ", "0x", "0x_f", "0b2", "0o8", "0x1g", "1f16"]
    let mut i: usize = 0
    while i < invalid.length() {
        if valkyrie_integer_magnitude(invalid⁅i⁆).is_some() { return -10 - i as i64 }
        i = i + 1
    }
    return 42
}

[test]
micro decimal_keeps_exact_coefficient_and_checked_scale() {
    if decimal_input_probe() != 42 { panic("decimal input was rounded or malformed syntax accepted") }
}

[test]
micro integer_keeps_radix_and_explicit_suffix() {
    if integer_input_probe() != 42 { panic("unexpected radix, separator or suffix") }
}
