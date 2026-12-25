namespace nyar.vm;

using nyar.vm;

# 恢复输入由宿主/调度方交给引擎解释；基础协议不规定 X 的语义，它由具体引擎决定。
# 挂起句柄 H 由引擎拥有，恢复入口只能消费 H，不能从 step 入口重放已发生的效果。
unite VmResume<X> {
    Provided { input: X }
    Cancelled
}

# 可选续跑的引擎接口。step 从入口状态开始，resume 只接受挂起句柄；
# 取消同样经 resume 交给引擎，由引擎在返回前清理挂起资源。
structure VmSession<S, R, H, X, E> {
    step: micro(S) -> VmStep<R, H, E>
    resume: micro(H, VmResume<X>) -> VmStep<R, H, E>
}

imply VmSession<S, R, H, X, E> {
    micro run(self, state: S, budget: usize) -> VmSlice<R, H, E> {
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

    micro provide(self, handle: H, input: X) -> VmStep<R, H, E> {
        return self.resume(handle, Provided { input: input })
    }

    micro cancel(self, handle: H) -> VmStep<R, H, E> {
        return self.resume(handle, Cancelled)
    }
}