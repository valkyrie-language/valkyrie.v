namespace nyar.emitter.native.x64.abi.win64;

using std.data.binary.x64.{Reg64, Rax, Rcx, Rdx, R8, R9};
using nyar.emitter.native.x64.program.{X64Signature};
using nyar.emitter.native.x64.abi.{X64ParamPlacement, Register, Stack, X64CallLayout, X64StackPolicy, x64_align_stack, x64_slot_bytes, x64_return_address_bytes};
using std.collection.{ArrayList};
using std.types.{Option, Some, None};

# Windows x64 调用约定：RCX/RDX/R8/R9 四个整型参数寄存器；
# 调用方预留 32 字节影子空间；第 5 个参数起在调用前位于 caller_rsp+32，
# 被调方入口时返回地址在 entry_rsp，首栈参数位于 entry_rsp+40。
structure Win64Abi {
    shadow_space_bytes: i32
    stack: X64StackPolicy
}

micro win64_abi() -> Win64Abi {
    return Win64Abi { shadow_space_bytes: 32, stack: X64StackPolicy {
        alignment: 16, probe_interval: 4096, register_arguments: 4
    } }
}

micro win64_call_layout_for_count(abi: Win64Abi, parameter_count: usize) -> X64CallLayout {
    let mut placements: ArrayList<X64ParamPlacement> = ArrayList::new(0)
    let mut index: usize = 0
    while index < parameter_count {
        if index == 0 {
            placements.push(Register { reg: Rcx })
        }
        else if index == 1 {
            placements.push(Register { reg: Rdx })
        }
        else if index == 2 {
            placements.push(Register { reg: R8 })
        }
        else if index == 3 {
            placements.push(Register { reg: R9 })
        }
        else {
            let offset: i32 = x64_return_address_bytes() + abi.shadow_space_bytes
                + ((index - abi.stack.register_arguments) as i32) * x64_slot_bytes()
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
        shadow_space_bytes: abi.shadow_space_bytes,
        stack_argument_bytes: stack_argument_bytes,
        stack_area_bytes: x64_align_stack(abi.shadow_space_bytes + stack_argument_bytes, abi.stack.alignment)
    }
}

micro win64_call_layout(abi: Win64Abi, signature: X64Signature) -> X64CallLayout {
    return win64_call_layout_for_count(abi, signature.parameters.length())
}

micro win64_find_placement(layout: X64CallLayout, index: usize) -> Option<X64ParamPlacement> {
    if index >= layout.placements.length() {
        return None
    }
    return Some(layout.placements⁅index⁆)
}
