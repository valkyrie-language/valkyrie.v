namespace nyar.vm;

using nyar.vm;

# 引擎自身的失败（格式损坏、验证失败、绑定失败、实例化失败、宿主故障）与 guest 抛出是两条通道。
# guest 抛出走 VmStep::Raised，是语言可见的正常协议分支；VmFault 不可被 guest 的异常处理器捕获，
# 也不能当作正常返回。F 是引擎保留的详细原因类型。
enums VmFaultKind {
    MalformedArtifact
    VerificationFailed
    BindingFailed
    PreparationFailed
    InstantiationFailed
    ResolutionFailed
    InvalidInstanceState
    HostFailure
}

structure VmFault<F> {
    kind: VmFaultKind
    detail: F
}

# 宿主入口看到的二选一结果。Guest 载荷仍是 VmStep，不把 guest 抛出提升为引擎故障。
unite VmOutcome<R, H, E, F> {
    Guest { step: VmStep<R, H, E> }
    Fault { fault: VmFault<F> }
}

imply VmOutcome<R, H, E, F> {
    micro is_fault(self): bool {
        match self {
            case Guest { step }: false
            case Fault { fault }: true
        }
    }
}

# 装载阶段失败映射到协议级故障类别；详细原因原样保留，不丢失失败阶段。
micro fault_for_stage<F>(stage: VmLoadStage, detail: F) -> VmFault<F> {
    match stage {
        case Decode: return VmFault { kind: MalformedArtifact, detail: detail }
        case Verify: return VmFault { kind: VerificationFailed, detail: detail }
        case Bind: return VmFault { kind: BindingFailed, detail: detail }
        case Prepare: return VmFault { kind: PreparationFailed, detail: detail }
        case Instantiate: return VmFault { kind: InstantiationFailed, detail: detail }
    }
}