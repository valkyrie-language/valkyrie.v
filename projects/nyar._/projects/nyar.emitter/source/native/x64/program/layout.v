namespace nyar.emitter.native.x64.program;

using nyar.emitter.native.x64.program;
using std.collection.{ArrayList};
using std.types.{Result, Fine, Fail};

# A word is a machine spill or ABI slot. Record fields instead follow their
# own alignment and can be smaller than a slot.
micro x64_word_offset(index: usize) -> Result<i32, utf8> {
    if index > 268435455 { return Fail("x64 slot displacement overflow") }
    return Fine((index * 8) as i32)
}

structure X64FieldLayout {
    size: u32
    alignment: u32
    managed: bool
}

structure X64RecordLayout {
    size: u32
    alignment: u32
    offsets: [u32]
    reference_offsets: [u32]
}

# Projected references must identify distinct, naturally aligned fields. The
# ordered offsets permit a linear merge, including when the record repeats.
micro x64_reference_map_valid(layout: X64RecordLayout) -> Result<bool, utf8> {
    if layout.size == 0 || layout.alignment == 0 || layout.alignment > 16 {
        return Fail("invalid x64 object size or alignment")
    }
    if (layout.alignment & (layout.alignment - 1)) != 0 || layout.size % layout.alignment != 0 {
        return Fail("unaligned x64 object stride")
    }
    if layout.reference_offsets.length() == 0 { return Fine(true) }
    if layout.alignment < 8 { return Fail("unaligned x64 reference stride") }
    let mut field: usize = 0
    let mut index: usize = 0
    while index < layout.reference_offsets.length() {
        let offset: u32 = layout.reference_offsets⁅index⁆
        if offset % 8 != 0 || (offset as u64) + 8 > layout.size as u64 {
            return Fail("invalid x64 reference offset")
        }
        if index != 0 && layout.reference_offsets⁅index - 1⁆ >= offset {
            return Fail("unordered x64 reference slots")
        }
        while field < layout.offsets.length() && layout.offsets⁅field⁆ < offset {
            field = field + 1
        }
        if field >= layout.offsets.length() || layout.offsets⁅field⁆ != offset {
            return Fail("reference is not an x64 field")
        }
        field = field + 1
        if field < layout.offsets.length() && (layout.offsets⁅field⁆ as u64) < (offset as u64) + 8 {
            return Fail("overlapping x64 reference field")
        }
        index = index + 1
    }
    return Fine(true)
}

micro x64_layout_record(fields: [X64FieldLayout]) -> Result<X64RecordLayout, utf8> {
    let mut end: u64 = 0
    let mut align: u64 = 1
    let mut offsets: ArrayList<u32> = ArrayList::new(fields.length())
    let mut refs: ArrayList<u32> = ArrayList::new(0)
    let mut i: usize = 0
    while i < fields.length() {
        let field: X64FieldLayout = fields⁅i⁆
        let boundary: u64 = field.alignment as u64
        if field.size == 0 || boundary == 0 || boundary > 16 || (boundary & (boundary - 1)) != 0 {
            return Fail("invalid x64 field layout")
        }
        if field.managed && (field.size != 8 || boundary != 8) { return Fail("invalid x64 reference slot") }
        if boundary > align { align = boundary }
        let start: u64 = ((end + boundary - 1) / boundary) * boundary
        end = start + (field.size as u64)
        if end > 4294967295 as u64 { return Fail("x64 field offset overflow") }
        offsets.push(start as u32)
        if field.managed { refs.push(start as u32) }
        i = i + 1
    }
    let size: u64 = ((end + align - 1) / align) * align
    if size > 4294967295 as u64 { return Fail("x64 record size overflow") }
    return Fine(X64RecordLayout { size: size as u32, alignment: align as u32, offsets: offsets.to_array(), reference_offsets: refs.to_array() })
}
