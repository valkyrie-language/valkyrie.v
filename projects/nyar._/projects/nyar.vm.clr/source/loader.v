namespace nyar.vm.clr;

using nyar.vm.clr;
using nyar.vm.{VmLoadStage, VmLoadError};
using std.types.{Result, Fine, Fail};

# 装载链：decode -> load_and_validate -> resolve -> instantiate_checked -> invoke。
# 解码与校验由格式层/宿主注入；本包只编排阶段边界，不解释元数据字节，也不自动重试。
# 阶段映射：decode=Decode，load_and_validate=Verify，resolve=Bind，instantiate_checked=Instantiate。
structure ClrLoadChain<A, D, V, R, G, E> {
    decode: micro(A) -> Result<D, E>
    validate: micro(D) -> Result<V, E>
    resolve: micro(V) -> Result<R, E>
    instantiate: micro(R) -> Result<G, E>
    discard: micro(E) -> unit
}

imply ClrLoadChain<A, D, V, R, G, E> {
    # 任一段失败：先经 discard 丢弃已产生的半成品，再报告失败阶段与原因；
    # 不发布半初始化模块或实例，失败链不被重放。
    micro load(self, artifact: A) -> Result<G, VmLoadError<E>> {
        let decoded: D = match self.decode(artifact) {
            case Fine(data): data
            case Fail(reason):
                self.discard(reason)
                return Fail(VmLoadError { stage: Decode, cause: reason })
        }
        let checked: V = match self.validate(decoded) {
            case Fine(proof): proof
            case Fail(reason):
                self.discard(reason)
                return Fail(VmLoadError { stage: Verify, cause: reason })
        }
        let resolved: R = match self.resolve(checked) {
            case Fine(result): result
            case Fail(reason):
                self.discard(reason)
                return Fail(VmLoadError { stage: Bind, cause: reason })
        }
        match self.instantiate(resolved) {
            case Fine(closure): Fine(closure)
            case Fail(reason):
                self.discard(reason)
                return Fail(VmLoadError { stage: Instantiate, cause: reason })
        }
    }
}
