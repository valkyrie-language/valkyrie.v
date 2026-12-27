namespace nyar.emitter.native.x64.abi;

using nyar.emitter.native.x64.abi.win64.{Win64Abi, win64_abi, win64_call_layout, win64_call_layout_for_count};
using nyar.emitter.native.x64.abi.sysv.{SysVAbi, sysv_abi, sysv_call_layout, sysv_call_layout_for_count};
using nyar.emitter.native.x64.program.{X64Signature};
using nyar.emitter.native.x64.abi.{X64CallLayout, X64StackPolicy};

# x86-64 目标内的调用约定选择。每个变体保留具体约定实现，不是跨 ISA 的通用 ABI 抽象。
unite X64Abi {
    [constructor]
    Win64 { abi: Win64Abi }
    [constructor]
    SysV { abi: SysVAbi }
}

micro x64_stack_policy(convention: X64Abi) -> X64StackPolicy {
    match convention {
        case Win64 { abi }: return abi.stack
        case SysV { abi }: return abi.stack
    }
}

micro x64_win64_abi() -> X64Abi {
    return Win64 { abi: win64_abi() }
}

micro x64_sysv_abi() -> X64Abi {
    return SysV { abi: sysv_abi() }
}

micro x64_abi_call_layout(abi: X64Abi, signature: X64Signature) -> X64CallLayout {
    match abi {
        case Win64 { abi: inner }:
            return win64_call_layout(inner, signature)
        case SysV { abi: inner }:
            return sysv_call_layout(inner, signature)
    }
}

micro x64_abi_layout_for_count(abi: X64Abi, parameter_count: usize) -> X64CallLayout {
    match abi {
        case Win64 { abi: inner }:
            return win64_call_layout_for_count(inner, parameter_count)
        case SysV { abi: inner }:
            return sysv_call_layout_for_count(inner, parameter_count)
    }
}
