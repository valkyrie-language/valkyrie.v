namespace nyar.emitter.native.x64.program;

using nyar.emitter.native.x64.program;
using std.types.{Option};

enums NativeOverflowBehavior {
    Wrap
    Trap
    Saturate
}

enums NativeIntegerBinaryOperation {
    Add
    Subtract
    Multiply
    DivideSigned
    RemainderSigned
    DivideUnsigned
    RemainderUnsigned
    BitAnd
    BitOr
    BitXor
    ShiftLeft
    ShiftRightSigned
    ShiftRightUnsigned
}

enums NativeCompareOperation {
    Equal
    NotEqual
    LessSigned
    LessEqualSigned
    GreaterSigned
    GreaterEqualSigned
    LessUnsigned
    LessEqualUnsigned
    GreaterUnsigned
    GreaterEqualUnsigned
}

enums NativeUnaryOperation {
    Negate
    BitNot
}

enums NativeCastKind {
    SignExtend
    ZeroExtend
    Truncate
}

unite X64Operation {
    [constructor]
    Parameter { index: u32, scalar: X64Scalar, result: X64ValueId }
    [constructor]
    IntegerConstant { value: i64, result: X64ValueId }
    [constructor]
    IntegerUnary {
        operation: NativeUnaryOperation,
        scalar: X64Scalar,
        operand: X64ValueId,
        result: X64ValueId
    }
    [constructor]
    IntegerBinary {
        operation: NativeIntegerBinaryOperation,
        scalar: X64Scalar,
        lhs: X64ValueId,
        rhs: X64ValueId,
        overflow: NativeOverflowBehavior,
        result: X64ValueId
    }
    [constructor]
    Compare {
        operation: NativeCompareOperation,
        scalar: X64Scalar,
        lhs: X64ValueId,
        rhs: X64ValueId,
        result: X64ValueId
    }
    [constructor]
    Call { callee: X64FunctionId, arguments: [X64ValueId], result: Option<X64ValueId> }
    [constructor]
    CallIndirect { address: X64ValueId, arguments: [X64ValueId], result: Option<X64ValueId> }
    [constructor]
    CallImport { import_id: X64ImportId, arguments: [X64ValueId], result: X64ValueId }
    [constructor]
    FunctionAddress { callee: X64FunctionId, result: X64ValueId }
    [constructor]
    StackArea { slot_count: u32, result: X64ValueId }
    [constructor]
    DataAddress { data: X64DataId, offset: u32, result: X64ValueId }
    [constructor]
    Load { base: X64ValueId, offset: i32, width: X64MemoryWidth, result: X64ValueId }
    [constructor]
    IntegerCast {
        value: X64ValueId,
        from: X64Scalar,
        to: X64Scalar,
        kind: NativeCastKind,
        result: X64ValueId
    }
    [constructor]
    Store { base: X64ValueId, offset: i32, width: X64MemoryWidth, value: X64ValueId }
}
