namespace nyar.emitter.native.abi;

using std.data.binary.x64::{Reg64, Rax, Rcx, Rdx, R8, R9, Rdi, Rsi};

# 目标 ABI 服务：调用约定、栈帧布局与对齐规则由发射端拥有。
# 语言 × 目标适配器只消费本层给出的结构化事实，不再自行决定寄存器、影子空间与帧大小。

enums NativeAbi {
    Win64
    SysV
}

# 寄存器传参的整数参数个数；超出部分按顺序进入栈实参区。
micro native_abi_arg_count(abi: NativeAbi) -> usize {
    match abi {
        case Win64:
            return 4
        case SysV:
            return 6
        else:
            return 0
    }
}

# 第 index 个整数参数使用的寄存器；越界返回 Rax，调用方须先按 arg_count 拒绝。
micro native_abi_arg_register(abi: NativeAbi, index: usize) -> Reg64 {
    match abi {
        case Win64:
            if index == 0 { return Rcx }
            if index == 1 { return Rdx }
            if index == 2 { return R8 }
            if index == 3 { return R9 }
        case SysV:
            if index == 0 { return Rdi }
            if index == 1 { return Rsi }
            if index == 2 { return Rdx }
            if index == 3 { return Rcx }
            if index == 4 { return R8 }
            if index == 5 { return R9 }
        else:
            ()
    }
    return Rax
}

# Win64 调用方影子空间 32 字节；SysV 无影子空间。
micro native_abi_shadow_space(abi: NativeAbi) -> u32 {
    match abi {
        case Win64:
            return 32 as u32
        case SysV:
            return 0 as u32
        else:
            return 0 as u32
    }
}

# 入口栈实参相对帧基址的起始偏移（返回地址与影子空间之后）。
micro native_abi_stack_arg_base(abi: NativeAbi) -> i32 {
    return native_abi_shadow_space(abi) as i32
}

# 超出寄存器容量的实参占用的栈字节数。
micro native_abi_stack_args_size(abi: NativeAbi, argument_count: usize) -> u32 {
    let register_count: usize = native_abi_arg_count(abi)
    if argument_count <= register_count {
        return 0 as u32
    }
    return ((argument_count - register_count) * 8) as u32
}

# 第 index 个实参的栈上序号；返回 -1 表示走寄存器。
micro native_abi_arg_stack_index(abi: NativeAbi, index: usize) -> i32 {
    let register_count: usize = native_abi_arg_count(abi)
    if index < register_count {
        return -1
    }
    return (index - register_count) as i32
}

# 帧内槽区之前的固定开销：影子空间加本函数各调用所需的最大栈实参区。
micro native_abi_frame_base_offset(abi: NativeAbi, max_call_args: usize) -> u32 {
    let extra: u32 = native_abi_stack_args_size(abi, max_call_args)
    match abi {
        case Win64:
            return 32 as u32 + extra
        case SysV:
            return extra
        else:
            return extra
    }
}

# 帧大小：固定开销加 8 字节槽区后向上调整，使 call 落栈后 rsp 维持 16 字节对齐。
micro native_abi_frame_size(base: u32, slot_count: usize) -> u32 {
    let raw: u32 = base + (slot_count * 8) as u32
    let mut size: u32 = raw
    while size % 16 != 8 {
        size = size + 1
    }
    return size
}

# 帧内第 slot 个 8 字节槽相对 rsp 的偏移。
micro native_abi_slot_offset(base: u32, slot: usize) -> i32 {
    return base as i32 + (slot * 8) as i32
}
