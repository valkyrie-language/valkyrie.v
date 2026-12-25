namespace nyar.vm;

using nyar.vm;

# S 是引擎自己的活动状态（引用类型），不是统一的寄存器、操作数栈、对象模型或帧。
# 一个 step 可以是一条指令或一个有界基本块。宿主整段调用不必伪装成可抢占的 step。
# Raised 是 guest 语言可见的抛出结果；引擎自身故障走 VmOutcome 的 Fault 通道，不是 guest 异常。
# 这里不定义 Value、IR、堆或 GC；各 VM 的状态生命周期与根由各自拥有。
unite VmStep<R, H, E> {
    Advanced
    Returned { result: R }
    Suspended { suspension: H }
    Raised { cause: E }
}

unite VmSlice<R, H, E> {
    BudgetReached
    Stopped { outcome: VmStep<R, H, E> }
}

# 执行预算只按步计数，不承诺墙钟时间；零预算表示不推进任何一步。
structure VmBudget {
    steps: usize
}

imply VmBudget {
    micro of(steps: usize): VmBudget {
        return VmBudget { steps: steps }
    }

    micro zero(): VmBudget {
        return VmBudget { steps: 0 }
    }

    micro exhausted(self): bool {
        return self.steps == 0
    }
}

structure VmInterpreter<S, R, H, E> {
    step: micro(S) -> VmStep<R, H, E>
}

imply VmInterpreter<S, R, H, E> {
    # 预算耗尽时 S 仍由调用者持有；挂起则由 H 接管，不能从入口重放副作用。
    # 引擎在交还控制权前发布活跃根。预算计步，不承诺墙钟时间。
    micro run_slice(self, state: S, budget: usize) -> VmSlice<R, H, E> {
        let mut remaining: usize = budget
        while remaining > 0 {
            let event: VmStep<R, H, E> = self.step(state)
            match event {
                case Advanced: remaining = remaining - 1
                else: return Stopped { outcome: event }
            }
        }
        return BudgetReached
    }

    micro run_budget(self, state: S, budget: VmBudget) -> VmSlice<R, H, E> {
        return self.run_slice(state, budget.steps)
    }
}