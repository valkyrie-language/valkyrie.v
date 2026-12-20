namespace std.data.binary.wasm;

using std.collection::{ArrayList};

# BIN4 跨格式抽查：最短 ULEB128 与自定义节边界（127/128、16383/16384）。

[test]
micro test_uleb128_minimal_encoding_boundaries() -> unit {
    let a: [u8] = wasm_uleb128_u32_bytes(127 as u32)
    if a.length() != 1 || a⁅0⁆ != (0x7F as u8) {
        std::types::panic("127 must encode as one byte 0x7f")
    }
    let b: [u8] = wasm_uleb128_u32_bytes(128 as u32)
    if b.length() != 2 || b⁅0⁆ != (0x80 as u8) || b⁅1⁆ != (0x01 as u8) {
        std::types::panic("128 must encode as 0x80 0x01")
    }
    let c: [u8] = wasm_uleb128_u32_bytes(16383 as u32)
    if c.length() != 2 || c⁅0⁆ != (0xFF as u8) || c⁅1⁆ != (0x7F as u8) {
        std::types::panic("16383 must encode as 0xff 0x7f")
    }
    let d: [u8] = wasm_uleb128_u32_bytes(16384 as u32)
    if d.length() != 3 || d⁅0⁆ != (0x80 as u8) || d⁅1⁆ != (0x80 as u8) || d⁅2⁆ != (0x01 as u8) {
        std::types::panic("16384 must encode as 0x80 0x80 0x01")
    }
}

[test]
micro test_custom_section_boundary_payloads() -> unit {
    let small: [u8] = wasm_module_with_custom_section("a", [1 as u8, 2 as u8])
    if small.length() != 8 + 1 + 1 + 1 + 1 + 2 {
        std::types::panic("small custom module length mismatch")
    }
    if small⁅0⁆ != (0 as u8) || small⁅1⁆ != (0x61 as u8) {
        std::types::panic("wasm magic mismatch")
    }
    let mut payload128: ArrayList<u8> = ArrayList::new(128)
    let mut i: usize = 0
    while i < 128 {
        payload128.push((i % 256) as u8)
        i = i + 1
    }
    let module128: [u8] = wasm_module_with_custom_section("x", payload128.to_array())
    # 8 字节头 + 节 id(1) + 内容长度(2) + 名字长度(1) + 名字(1) + 负载(128)
    if module128.length() != 141 {
        std::types::panic("128-byte custom payload length mismatch")
    }
    let mut payload16384: ArrayList<u8> = ArrayList::new(16384)
    let mut j: usize = 0
    while j < 16384 {
        payload16384.push((j % 256) as u8)
        j = j + 1
    }
    let module16384: [u8] = wasm_module_with_custom_section("y", payload16384.to_array())
    # 8 字节头 + 节 id(1) + 内容长度(3) + 名字长度(1) + 名字(1) + 负载(16384)
    if module16384.length() != 16398 {
        std::types::panic("16384-byte custom payload length mismatch")
    }
}
