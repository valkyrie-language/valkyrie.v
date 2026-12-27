namespace nyar.emitter.native.x64.abi.sysv;

using std.data.binary.x64.{Reg64, Rax, Rdi, Rsi, Rdx, Rcx, R8, R9};
using nyar.emitter.native.x64.program.{X64Signature};
using nyar.emitter.native.x64.abi.{X64ParamPlacement, Register, Stack, X64CallLayout, X64StackPolicy, x64_align_stack, x64_slot_bytes, x64_return_address_bytes};
using std.collection.{ArrayList};
using std.types.{Option, Some, None};

# System V AMD64 ABI：RDI/RSI/RDX/RCX/R8/R9 六个整型参数寄存器，无影子空间；
# 第 7 个参数起在入口位于 entry_rsp+8，后续每个 +8。
structure SysVAbi {
    stack: X64StackPolicy
}

micro sysv_abi() -> SysVAbi {
    # Use a conservative page interval until the emitter can probe larger frames.
    return SysVAbi { stack: X64StackPolicy {
        alignment: 16, probe_interval: 4096, register_arguments: 6
    } }
}

micro sysv_call_layout_for_count(abi: SysVAbi, parameter_count: usize) -> X64CallLayout {
    let mut placements: ArrayList<X64ParamPlacement> = ArrayList::new(0)
    let mut index: usize = 0
    while index < parameter_count {
        if index == 0 {
            placements.push(Register { reg: Rdi })
        }
        else if index == 1 {
            placements.push(Register { reg: Rsi })
        }
        else if index == 2 {
            placements.push(Register { reg: Rdx })
        }
        else if index == 3 {
            placements.push(Register { reg: Rcx })
        }
        else if index == 4 {
            placements.push(Register { reg: R8 })
        }
        else if index == 5 {
            placements.push(Register { reg: R9 })
        }
        else {
            let offset: i32 = x64_return_address_bytes() + ((index - abi.stack.register_arguments) as i32) * x64_slot_bytes()
            let placement: X64ParamPlacement = Stack(offset)
            placements.push(placement)
        }
        index = index + 1
    }
    let mut stack_argument_bytes: i32 = 0
    if parameter_count > abi.stack.register_arguments {
        stack_argument_bytes = ((parameter_count - abi.stack.register_arguments) as i32) * x64_slot_bytes()
    }
    return X64CallLayout {
        placements: placements.to_array(),
        return_register: Rax,
        shadow_space_bytes: 0,
        stack_argument_bytes: stack_argument_bytes,
        stack_area_bytes: x64_align_stack(stack_argument_bytes, abi.stack.alignment)
    }
}

micro sysv_call_layout(abi: SysVAbi, signature: X64Signature) -> X64CallLayout {
    return sysv_call_layout_for_count(abi, signature.parameters.length())
}

micro sysv_find_placement(layout: X64CallLayout, index: usize) -> Option<X64ParamPlacement> {
    if index >= layout.placements.length() {
        return None
    }
    return Some(layout.placements⁅index⁆)
}
