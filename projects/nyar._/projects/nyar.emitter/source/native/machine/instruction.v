namespace nyar.emitter.native.machine;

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

structure NativeSignature {
    parameters: [NativeScalar]
    returns: NativeScalar
}

unite NativeInstruction {
    [constructor]
    Parameter { index: u32, scalar: NativeScalar, result: NativeValueId }
    [constructor]
    IntegerConstant { value: i64, result: NativeValueId }
    [constructor]
    IntegerUnary {
        operation: NativeUnaryOperation,
        scalar: NativeScalar,
        operand: NativeValueId,
        result: NativeValueId
    }
    [constructor]
    IntegerBinary {
        operation: NativeIntegerBinaryOperation,
        scalar: NativeScalar,
        lhs: NativeValueId,
        rhs: NativeValueId,
        overflow: NativeOverflowBehavior,
        result: NativeValueId
    }
    [constructor]
    Compare {
        operation: NativeCompareOperation,
        scalar: NativeScalar,
        lhs: NativeValueId,
        rhs: NativeValueId,
        result: NativeValueId
    }
    [constructor]
    Call { callee: NativeFunctionId, arguments: [NativeValueId], result: NativeValueId }
    [constructor]
    CallImport { import_id: NativeImportId, arguments: [NativeValueId], result: NativeValueId }
    [constructor]
    DataAddress { data: NativeDataId, offset: u32, result: NativeValueId }
    [constructor]
    Load { base: NativeValueId, offset: i32, scalar: NativeScalar, result: NativeValueId }
    [constructor]
    IntegerCast {
        value: NativeValueId,
        from: NativeScalar,
        to: NativeScalar,
        kind: NativeCastKind,
        result: NativeValueId
    }
    [constructor]
    Store { base: NativeValueId, offset: i32, scalar: NativeScalar, value: NativeValueId }
}
