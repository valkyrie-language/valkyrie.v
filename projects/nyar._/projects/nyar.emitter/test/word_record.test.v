namespace nyar.emitter.native.x64.program.test;

using nyar.emitter.native.x64.program;
using std.types.{Some, Fine, Fail};

micro word_record_probe() -> i64 {
    let widths: [usize] = [1, 3, 16, 24, 64]
    let shape: X64WordRecord = x64_word_record(widths).unwrap()
    if shape.words != 2 || shape.fields.length() != widths.length() { return -1 }
    let starts: [usize] = [0, 8, 16, 32, 64]
    let mut i: usize = 0
    while i < starts.length() {
        let field: X64WordField = shape.fields⁅i⁆
        if field.word * 64 + field.shift != starts⁅i⁆ || field.bits != widths⁅i⁆ { return -2 }
        i = i + 1
    }
    match x64_word_record([0]) {
        case Fine(_): return -3
        case Fail(_): ()
    }
    match x64_word_record([65]) {
        case Fine(_): return -4
        case Fail(_): ()
    }
    let mut builder: X64ModuleBuilder = x64_builder()
    let function: X64FunctionId = builder.declare_function(X64Signature { parameters: [], returns: Some(I64) })
    let block: X64BlockId = builder.create_block(function).unwrap()
    let input: X64ValueId = builder.integer_constant(function, block, -1).unwrap()
    let words: [X64ValueId] = x64_pack_words(builder, function, block, shape, [input, input, input, input, input]).unwrap()
    match x64_unpack_field(builder, function, block, shape, words, widths.length()) {
        case Fine(_): return -5
        case Fail(_): ()
    }
    match x64_unpack_field(builder, function, block, shape, [words⁅0⁆], 0) {
        case Fine(_): return -6
        case Fail(_): ()
    }
    return 42
}

[test]
micro test_word_record_boundaries() {
    if word_record_probe() != 42 { panic("invalid x64 word record layout") }
}
