namespace nyar.vm.clr;

using nyar.vm.clr;
using nyar.vm.{VmStep, VmOutcome, VmFault, VmFaultKind};
using std.types.{Result, Fine, Fail, Option, Some, None};
using std.collection.{Stack};

# 托管值：本包只建模值身份与形状，不定义堆、GC 布局或装箱规则。
unite ClrValue {
    Primitive { bits: u64 }
    Reference { token: ClrToken }
    Boxed { boxed: ClrToken }
}

enums ClrCallReject {
    InstanceInactive
    SignatureMismatch
    ClosureInvalid
    NotInitialized
    StackOverflow
    StackUnderflow
    MethodNotResolved
}

# 求值栈：深度有界；压栈越界/出栈空栈属于引擎故障，不是 guest 异常。
structure ClrEvalStack {
    depth: usize
    values: Stack<ClrValue>
}

imply ClrEvalStack {
    micro new(depth: usize) -> Self {
        return ClrEvalStack { depth: depth, values: Stack::new() }
    }

    micro push(mut self, value: ClrValue) -> Result<unit, ClrCallReject> {
        if self.values.length() >= self.depth { return Fail(StackOverflow) }
        self.values.push(value)
        return Fine(())
    }

    micro pop(mut self) -> Result<ClrValue, ClrCallReject> {
        match self.values.pop() {
            case Some(value): return Fine(value)
            case None: return Fail(StackUnderflow)
        }
    }

    micro length(self) -> usize {
        return self.values.length()
    }

    micro clear(mut self) -> unit {
        self.values.clear()
    }
}

structure ClrFrame {
    method: ClrMethodKey
    locals: [ClrValue]
    stack: ClrEvalStack
}

# 调用授权：通过调用前检查后才持有该许可；帧方法必须与许可键一致。
structure ClrCallPermission {
    method: ClrMethodKey
}

# 调用前检查：实例/上下文有效、泛型闭合有效、签名匹配、实例已初始化。
# 任一不满足都拒绝调用，不进入方法体；检查顺序不改变错误身份。
micro clr_check_call(
    key: ClrMethodKey,
    instance_active: bool,
    closure_valid: bool,
    signature_match: bool,
    initialized: bool
) -> Result<ClrCallPermission, ClrCallReject> {
    if !instance_active { return Fail(InstanceInactive) }
    if !closure_valid { return Fail(ClosureInvalid) }
    if !signature_match { return Fail(SignatureMismatch) }
    if !initialized { return Fail(NotInitialized) }
    return Fine(ClrCallPermission { method: key })
}

# 旧句柄/旧 token 在上下文或模块卸载后不可用：注册表查不到活跃作用域即视为实例失效。
micro clr_handle_alive(registry: ClrLoadRegistry, key: ClrMethodKey) -> bool {
    match registry.scope_for(key.module) {
        case Some(scope): return scope.context.value == key.context.value
        case None: return false
    }
}

structure ClrInvoker<H, E> {
    step: micro(ClrFrame) -> VmStep<ClrValue, H, E>
}

imply ClrInvoker<H, E> {
    # guest 抛出走 Guest/Raised 通道；引擎故障经 VmFault 走 Fault 通道，
    # 不混作正常返回，也不能被 guest 异常处理器捕获。
    micro invoke(self, frame: ClrFrame, permission: ClrCallPermission) -> VmOutcome<ClrValue, H, E, u32> {
        if !clr_same_method(frame.method, permission.method) {
            return Fault { fault: VmFault { kind: InvalidInstanceState, detail: 7 as u32 } }
        }
        match self.step(frame) {
            case Raised { cause }: return Guest { step: Raised { cause: cause } }
            case event: return Guest { step: event }
        }
    }
}
