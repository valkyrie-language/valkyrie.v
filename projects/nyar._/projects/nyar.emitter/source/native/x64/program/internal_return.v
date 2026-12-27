namespace nyar.emitter.native.x64.program;

using nyar.emitter.native.x64.program;
using std.collection.{ArrayList};
using std.types.{Result, Fine, Fail, Option, Some, None};

# This convention applies only to machine functions within one module.
# It transports carrier words; it does not describe the record's memory layout.
structure X64InternalReturn {
    words: usize
}

micro x64_internal_return(words: usize) -> Result<X64InternalReturn, utf8> {
    if words > 1 {
        match x64_word_offset(words - 1) {
            case Fine(_): ()
            case Fail(error): return Fail(error)
        }
    }
    return Fine(X64InternalReturn { words: words })
}

imply X64InternalReturn {
    micro register_result(self) -> Option<X64Scalar> {
        if self.words == 1 { return Some(I64) }
        return None
    }

    micro result_parameter_count(self) -> u32 {
        if self.words > 1 { return 1 }
        return 0
    }
}

structure X64InternalCallInput {
    arguments: [X64ValueId]
    area: Option<X64ValueId>
}

micro x64_prepare_internal_call(mut builder: X64ModuleBuilder, function: X64FunctionId, block: X64BlockId,
    transport: X64InternalReturn, arguments: [X64ValueId]
) -> Result<X64InternalCallInput, utf8> {
    if transport.words <= 1 { return Fine(X64InternalCallInput { arguments: arguments, area: None }) }
    let area: X64ValueId = match builder.stack_area(function, block, transport.words as u32) {
        case Fine(value): value
        case Fail(error): return Fail(error)
    }
    let mut physical: ArrayList<X64ValueId> = ArrayList::new(arguments.length() + 1)
    physical.push(area)
    let mut i: usize = 0
    while i < arguments.length() {
        physical.push(arguments⁅i⁆)
        i = i + 1
    }
    return Fine(X64InternalCallInput { arguments: physical.to_array(), area: Some(area) })
}

micro x64_receive_internal_return(mut builder: X64ModuleBuilder, function: X64FunctionId, block: X64BlockId,
    transport: X64InternalReturn, area: Option<X64ValueId>, result: Option<X64ValueId>
) -> Result<[X64ValueId], utf8> {
    if transport.words == 0 && area.is_none() && result.is_none() { return Fine([]) }
    if transport.words == 1 && area.is_none() && result.is_some() { return Fine([result.unwrap()]) }
    if transport.words <= 1 || area.is_none() || result.is_some() { return Fail("invalid internal call result") }
    let base: X64ValueId = area.unwrap()
    let mut words: ArrayList<X64ValueId> = ArrayList::new(transport.words)
    while words.length() < transport.words {
        let displacement: i32 = match x64_word_offset(words.length()) {
            case Fine(value): value
            case Fail(error): return Fail(error)
        }
        match builder.load(function, block, base, displacement, Mem64) {
            case Fine(word): words.push(word)
            case Fail(error): return Fail(error)
        }
    }
    return Fine(words.to_array())
}

micro x64_write_internal_return(mut builder: X64ModuleBuilder, function: X64FunctionId, block: X64BlockId,
    transport: X64InternalReturn, area: Option<X64ValueId>, words: [X64ValueId]
) -> Result<bool, utf8> {
    if words.length() != transport.words { return Fail("invalid internal return width") }
    if transport.words == 0 && area.is_none() { return builder.terminate(function, block, ReturnVoid) }
    if transport.words == 1 && area.is_none() { return builder.terminate(function, block, ReturnValue { value: words⁅0⁆ }) }
    if transport.words <= 1 || area.is_none() { return Fail("invalid internal return area") }
    let base: X64ValueId = area.unwrap()
    let mut i: usize = 0
    while i < words.length() {
        let displacement: i32 = match x64_word_offset(i) {
            case Fine(value): value
            case Fail(error): return Fail(error)
        }
        match builder.store(function, block, base, displacement, Mem64, words⁅i⁆) {
            case Fine(_): ()
            case Fail(error): return Fail(error)
        }
        i = i + 1
    }
    return builder.terminate(function, block, ReturnVoid)
}
