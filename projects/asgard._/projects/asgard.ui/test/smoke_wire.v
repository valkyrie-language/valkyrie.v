# Asgard UI wire 解码 smoke（legion test）

using asgard.ui.wire;
using asgard.ui.ir;
using std.types::{Fine, Fail};

micro push_u32_le(out: ArrayList<u8>, value: i32) {
    push(out, (value & 255) as u8)
    push(out, ((value >> 8) & 255) as u8)
    push(out, ((value >> 16) & 255) as u8)
    push(out, ((value >> 24) & 255) as u8)
}

micro push_wire_string(out: ArrayList<u8>, text: utf8) {
    push_u32_le(out, text.byte_length())
    let mut index: i32 = 0
    while index < text.byte_length() {
        push(out, text._repr[index])
        index = index + 1
    }
}

micro minimal_package(flags: i32): [u8] {
    let mut out: ArrayList<u8> = ArrayList::new(64)
    let magic: [u8] = [0x41, 0x53, 0x47, 0x41, 0x52, 0x44, 0x55, 0x49]
    let mut mi: i32 = 0
    while mi < magic.length {
        push(out, magic[mi])
        mi = mi + 1
    }
    push(out, 0x02)
    push_u32_le(out, 1)
    push_wire_string(out, "r")
    push_wire_string(out, "c")
    push_u32_le(out, 1)
    push_wire_string(out, "p")
    push(out, 0)
    push(out, flags as u8)
    if flags & 2 != 0 {
        push_wire_string(out, "0")
    }
    push_u32_le(out, 0)
    push_u32_le(out, 0)
    push_u32_le(out, 0)
    return out.to_array()
}

[test]
micro `decode empty is empty`() {
    let components: Result<[UiComponent], std.text::Utf8DecodeError> = decode_package([])
    match components {
        case Fine(loaded):
            if loaded.length != 0 {
                panic("decode_package([]) should be empty")
            }
        case Fail(error):
            panic("decode_package([]) must not fail")
    }
}

[test]
micro `find section empty is empty`() {
    let section: [u8] = find_asgard_ui_section([])
    if section.length != 0 {
        panic("find on empty container should be empty")
    }
}

[test]
micro `header magic alone is not a package`() {
    # ASGARDUI (8 bytes) alone — too short for a valid package body
    let data: [u8] = [0x41, 0x53, 0x47, 0x41, 0x52, 0x44, 0x55, 0x49]
    let components: Result<[UiComponent], std.text::Utf8DecodeError> = decode_package(data)
    match components {
        case Fine(loaded):
            if loaded.length != 0 {
                panic("magic-only payload should not decode components")
            }
        case Fail(error):
            panic("magic-only payload must decode to empty, not fail")
    }
}

[test]
micro `empty package with magic and zero count`() {
    # ASGARDUI + u32 LE component_count = 0
    let data: [u8] = [
        0x41, 0x53, 0x47, 0x41, 0x52, 0x44, 0x55, 0x49,
        0x00, 0x00, 0x00, 0x00
    ]
    let components: Result<[UiComponent], std.text::Utf8DecodeError> = decode_package(data)
    match components {
        case Fine(loaded):
            if loaded.length != 0 {
                panic("zero-count package should yield empty component list")
            }
        case Fail(error):
            panic("zero-count package must not fail")
    }
}

[test]
micro `abi property flags reject contradiction and reserved bits`() {
    let valid: [u8] = minimal_package(0)
    match decode_package(valid) {
        case Fine(loaded):
            if loaded.length != 1 || loaded[0].route != "r" || loaded[0].name != "c" {
                panic("valid package must decode component route and name")
            }
        case Fail(error):
            panic("valid property flags must decode")
    }
    let contradictory: [u8] = minimal_package(3)
    match decode_package(contradictory) {
        case Fine(loaded):
            panic("required with default must fail")
        case Fail(error):
            ()
    }
    let reserved: [u8] = minimal_package(4)
    match decode_package(reserved) {
        case Fine(loaded):
            panic("reserved flag bit must fail")
        case Fail(error):
            ()
    }
}
