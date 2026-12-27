namespace nyar.emitter.native.x64.program;

using nyar.emitter.native.x64.program;

structure X64FunctionId {
    value: u32
}

structure X64BlockId {
    value: u32
}

structure X64ValueId {
    value: u32
}

enums X64Scalar {
    I64
    I32
    Bool
}

enums X64MemoryWidth {
    Mem8
    Mem16
    Mem32
    Mem64
}
