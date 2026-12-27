namespace nyar.emitter.native.x64.program;

using nyar.emitter.native.x64.program;
using std.collection.{ArrayList};
using std.types.{Result, Fine, Fail};

# Internal value records only. Natural alignment keeps every scalar in one word.
structure X64WordField {
    word: usize
    shift: usize
    bits: usize
}

structure X64WordRecord {
    fields: [X64WordField]
    words: usize
    memory: X64RecordLayout
}

micro x64_scalar_storage(bits: usize) -> Result<X64FieldLayout, utf8> {
    if bits == 0 || bits > 64 { return Fail("invalid x64 word field width") }
    let mut bytes: usize = 1
    while bytes * 8 < bits { bytes = bytes * 2 }
    return Fine(X64FieldLayout { size: bytes as u32, alignment: bytes as u32, managed: false })
}

micro x64_word_record(widths: [usize]) -> Result<X64WordRecord, utf8> {
    if widths.length() == 0 { return Fail("empty word record") }
    let mut storage: ArrayList<X64FieldLayout> = ArrayList::new(widths.length())
    let mut i: usize = 0
    while i < widths.length() {
        match x64_scalar_storage(widths⁅i⁆) {
            case Fine(field): storage.push(field)
            case Fail(error): return Fail(error)
        }
        i = i + 1
    }
    let layout: X64RecordLayout = match x64_layout_record(storage.to_array()) {
        case Fine(shape): shape
        case Fail(error): return Fail(error)
    }
    let mut fields: ArrayList<X64WordField> = ArrayList::new(widths.length())
    i = 0
    while i < widths.length() {
        let offset: usize = layout.offsets⁅i⁆ as usize
        fields.push(X64WordField { word: offset / 8, shift: (offset % 8) * 8, bits: widths⁅i⁆ })
        i = i + 1
    }
    return Fine(X64WordRecord { fields: fields.to_array(), words: ((layout.size as usize) + 7) / 8, memory: layout })
}

structure X64RecordAccess {
    displacement: i32
    width: X64MemoryWidth
}

# Packed values may occupy full words; only physical fields may be accessed.
micro x64_record_access(shape: X64WordRecord, index: usize) -> Result<X64RecordAccess, utf8> {
    if index >= shape.fields.length() || index >= shape.memory.offsets.length() { return Fail("unknown x64 memory field") }
    if shape.memory.reference_offsets.length() != 0 { return Fail("cannot access managed fields as raw memory") }
    let offset: u32 = shape.memory.offsets⁅index⁆
    if offset > 2147483647_u32 { return Fail("x64 field displacement overflow") }
    let bits: usize = shape.fields⁅index⁆.bits
    let width: X64MemoryWidth = if bits <= 8 { Mem8 } else if bits <= 16 { Mem16 } else if bits <= 32 { Mem32 } else { Mem64 }
    return Fine(X64RecordAccess { displacement: offset as i32, width: width })
}

private micro x64_shift_field(mut builder: X64ModuleBuilder, target: X64FunctionId, current: X64BlockId,
    part: X64ValueId, field: X64WordField, direction: NativeIntegerBinaryOperation
) -> Result<X64ValueId, utf8> {
    if field.shift >= 64 || field.bits > 64 - field.shift { return Fail("invalid x64 word field") }
    if field.shift == 0 { return Fine(part) }
    let count: X64ValueId = match builder.integer_constant(target, current, field.shift as i64) {
        case Fine(value): value
        case Fail(error): return Fail(error)
    }
    return builder.integer_binary(target, current, direction, I64, part, count, Wrap)
}

# The first piece defines the whole word including zero padding. No temporary
# stack area or uninitialized reads are needed to construct a value.
micro x64_pack_words(mut builder: X64ModuleBuilder, target: X64FunctionId, current: X64BlockId,
    shape: X64WordRecord, values: [X64ValueId]
) -> Result<[X64ValueId], utf8> {
    if shape.fields.length() != values.length() || shape.words == 0 { return Fail("invalid x64 record arity") }
    let mut words: ArrayList<X64ValueId> = ArrayList::new(shape.words)
    let mut i: usize = 0
    while i < values.length() {
        let field: X64WordField = shape.fields⁅i⁆
        if field.word > words.length() { return Fail("invalid x64 word index") }
        let low: X64ValueId = match builder.resize_word(target, current, values⁅i⁆, 64, field.bits, false) {
            case Fine(value): value
            case Fail(error): return Fail(error)
        }
        let part: X64ValueId = match x64_shift_field(builder, target, current, low, field, ShiftLeft) {
            case Fine(value): value
            case Fail(error): return Fail(error)
        }
        if field.word == words.length() { words.push(part) }
        else {
            let merged: X64ValueId = match builder.integer_binary(target, current, BitOr, I64, words⁅field.word⁆, part, Wrap) {
                case Fine(value): value
                case Fail(error): return Fail(error)
            }
            words⁅field.word⁆ = merged
        }
        i = i + 1
    }
    if words.length() != shape.words { return Fail("invalid x64 record width") }
    return Fine(words.to_array())
}

micro x64_unpack_field(mut builder: X64ModuleBuilder, target: X64FunctionId, current: X64BlockId,
    shape: X64WordRecord, words: [X64ValueId], index: usize
) -> Result<X64ValueId, utf8> {
    if index >= shape.fields.length() || shape.words != words.length() { return Fail("invalid x64 record projection") }
    let field: X64WordField = shape.fields⁅index⁆
    if field.word >= words.length() { return Fail("invalid x64 word index") }
    let part: X64ValueId = match x64_shift_field(builder, target, current, words⁅field.word⁆, field, ShiftRightUnsigned) {
        case Fine(value): value
        case Fail(error): return Fail(error)
    }
    return builder.resize_word(target, current, part, 64, field.bits, false)
}
