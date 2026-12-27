namespace nyar.emitter.native.x64.program;

using nyar.emitter.native.x64.program;

unite X64Terminator {
    Jump { target: X64BlockId }
    [constructor]
    BranchIfZero { condition: X64ValueId, then_block: X64BlockId, else_block: X64BlockId }
    [constructor]
    ReturnValue { value: X64ValueId }
    ReturnVoid
    TrapInvalidControl
    Unreachable
}

structure X64Block {
    id: X64BlockId
    instructions: [X64Operation]
    terminator: X64Terminator
}
