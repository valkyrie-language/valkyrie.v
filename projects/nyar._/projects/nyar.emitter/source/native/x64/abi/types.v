namespace nyar.emitter.native.x64.abi;

using std.data.binary.x64.{Reg64};
using std.types.{Option, Some, None};

# x86-64 调用约定的参数位置结果：按完整签名返回每个参数的有类型位置。
# entry_rsp 指被调方刚进入、尚未建帧时的 RSP；栈参数偏移相对该基准。
unite X64ParamPlacement {
    [constructor]
    Register { reg: Reg64 }
    [constructor]
    Stack { entry_rsp_offset: i32 }
}

structure X64CallLayout {
    placements: [X64ParamPlacement]
    return_register: Reg64
    shadow_space_bytes: i32
    stack_argument_bytes: i32
    stack_area_bytes: i32
}

# Target word and return address widths, in bytes.
micro x64_slot_bytes() -> i32 { return 8 }
micro x64_return_address_bytes() -> i32 { return 8 }

structure X64StackPolicy {
    alignment: i32
    probe_interval: i32
    register_arguments: usize
}

micro x64_align_stack(value: i32, alignment: i32) -> i32 {
    let remainder: i32 = value % alignment
    if remainder == 0 { return value }
    return value + (alignment - remainder)
}
