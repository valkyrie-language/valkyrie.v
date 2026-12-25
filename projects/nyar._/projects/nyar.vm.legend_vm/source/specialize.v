namespace nyar.vm.legend_vm;

using nyar.vm.legend_vm;
using nyar.vm.{VmStep};
using nyar.vm.odin_vm.{OdinEntry};
using std.types.{Result, Fine, Fail};

# 动态语言 AOT 必须经过第一投影 S(I_L, P)。运行输入不传给特化器。
# R 是语言自己的残余程序，D 是经检查的依赖闭包（含守卫失效所需的解释路径）。
# 不能消除动态操作时保留原操作，不能提供所需运行时则拒绝交付。
structure LegendResidual<R, D> {
    program: R
    dependencies: D
}

structure LegendAot<I, P, R, D, A, E> {
    specialize: micro(I, P) -> Result<LegendResidual<R, D>, E>
    lower: micro(R, D) -> Result<A, E>
}

imply LegendAot<I, P, R, D, A, E> {
    micro build(self, interpreter: I, program: P) -> Result<A, E> {
        match self.specialize(interpreter, program) {
            case Fail(reason): Fail(reason)
            case Fine(residual): self.lower(residual.program, residual.dependencies)
        }
    }
}

# LegendVM 直接复用 nyar.vm.odin_vm 的公开装载、绑定、实例与调用设施，不设 legend_odin/第三层。
# 投影到 Odin 时 A 为 OdinModule，经 OdinVM 验证、绑定与实例化后才可选择入口。
# 动态执行直接进入当前实例的已绑定代码，不启动第二台 VM，也不重解码外码。
# 构建期只生成残余与依赖声明，不运行用户回调、入口或外部写入。
# 动态执行允许直接解释，和缺少特化器时绕过动态 AOT 是两回事。
unite LegendProjection {
    InterpretOnly
    Residual { entry: OdinEntry }
}

# 守卫失效时 C 含下一操作位置、已发布的根、异常和挂起状态。
unite LegendExit<C, O, H, E> {
    Observed { event: VmStep<O, H, E> }
    Invalidated { checkpoint: C }
}

structure LegendExecutor<I, C, O, H, E> {
    interpret: micro(I, C) -> VmStep<O, H, E>
    execute: micro(OdinEntry, C) -> LegendExit<C, O, H, E>
}

imply LegendExecutor<I, C, O, H, E> {
    # 已执行的写入、回调和异常不能被当作特化失败重试。
    # 只有离开残余、回到解释器时才使用语言侧 checkpoint；先发布 guest 根，再释放已转移的 Odin 根。
    micro advance(self, interpreter: I, plan: LegendProjection<OdinEntry>, state: C) -> VmStep<O, H, E> {
        match plan {
            case InterpretOnly: self.interpret(interpreter, state)
            case Residual { entry }:
                match self.execute(entry, state) {
                    case Observed { event }: event
                    case Invalidated { checkpoint }: self.interpret(interpreter, checkpoint)
                }
        }
    }
}

# 构建期（静态）输入与运行期（动态）输入的分离：第一投影只接收静态输入；
# 运行期值经解释器状态 C 进入执行，不进入特化器，也不被折叠进残余制品。
# 静态输入由程序与已检查事实决定；对象内容、回调、元表、原型、调用目标与外部效果留给运行期。
structure LegendStaticInput<S> { value: S }
structure LegendDynamicInput<X> { value: X }

# 第一投影的可特化决策：成功给出残余程序与依赖闭包；拒绝给出结构化原因。
# 拒绝不是运行失败：调用方按 InterpretOnly 路径继续解释，不得用单个样例输入代替全部输入。
unite LegendSpecializeOutcome<R, D, E> {
    Specialized { residual: LegendResidual<R, D> }
    Rejected { reason: E }
}

# 第一投影接口：I 为语言侧封装，P 为待特化程序，S 为构建期静态输入。
# 实现不得在投影期运行用户回调、入口或外部写入；不能静态定案的操作原样保留进残余。
structure LegendProjector<I, P, S, R, D, E> {
    project: micro(I, P, LegendStaticInput<S>) -> Result<LegendResidual<R, D>, E>
}

imply LegendProjector<I, P, S, R, D, E> {
    micro decide(self, interpreter: I, program: P, static_input: LegendStaticInput<S>) -> LegendSpecializeOutcome<R, D, E> {
        match self.project(interpreter, program, static_input) {
            case Fine(residual): Specialized { residual: residual }
            case Fail(reason): Rejected { reason: reason }
        }
    }
}

# 特化请求：程序与静态输入在构建期绑定；动态输入留待运行期，不随请求进入制品。
structure LegendSpecializeRequest<P, S> {
    program: P
    static_input: LegendStaticInput<S>
}
