namespace nyar.emitter.native.machine;

unite NativeTerminator {
    Jump { target: NativeBlockId }
    [constructor]
    BranchIfZero { condition: NativeValueId, then_block: NativeBlockId, else_block: NativeBlockId }
    [constructor]
    ReturnValue { value: NativeValueId }
    Unreachable
}

structure NativeBlock {
    id: NativeBlockId
    instructions: [NativeInstruction]
    terminator: NativeTerminator
}
