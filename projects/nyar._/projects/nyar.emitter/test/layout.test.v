namespace nyar.emitter.native.x64.program;

using nyar.emitter.native.x64.program;
using std.types.{Fine, Fail};

[test]
micro test_x64_aligned_record() -> unit {
    let byte: X64FieldLayout = X64FieldLayout { size: 1, alignment: 1, managed: false }
    let word: X64FieldLayout = X64FieldLayout { size: 4, alignment: 4, managed: false }
    let pointer: X64FieldLayout = X64FieldLayout { size: 8, alignment: 8, managed: true }
    let layout: X64RecordLayout = x64_layout_record([byte, word, pointer, byte]).unwrap()
    if layout.alignment != 8 || layout.size != 24 || layout.offsets⁅1⁆ != 4 || layout.offsets⁅3⁆ != 16 {
        panic("invalid x64 record alignment")
    }
    if layout.reference_offsets.length() != 1 || layout.reference_offsets⁅0⁆ != 8 { panic("invalid reference map") }
    let bad: X64FieldLayout = X64FieldLayout { size: 4, alignment: 4, managed: true }
    match x64_layout_record([bad]) {
        case Fine(_): panic("truncated reference accepted")
        case Fail(_): ()
    }
    let huge: X64FieldLayout = X64FieldLayout { size: 0xFFFFFFFF as u32, alignment: 1, managed: false }
    match x64_layout_record([huge, byte]) {
        case Fine(_): panic("record overflow accepted")
        case Fail(_): ()
    }
}
