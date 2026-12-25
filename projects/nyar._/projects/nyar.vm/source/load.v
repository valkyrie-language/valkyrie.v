namespace nyar.vm;

using nyar.vm;
using std.types.{Result, Fine, Fail};

# 阶段标记只用于定位失败，具体原因保留平台类型，不能用布尔值代替已验证对象。
enums VmLoadStage {
    Decode
    Verify
    Bind
    Prepare
    Instantiate
}

structure VmLoadError<E> {
    stage: VmLoadStage
    cause: E
}

# A 为制品输入；D、V、B、I 分别为解码结果、验证证据、绑定结果和不可变映像。
# 它们由平台提供和封装。这里只规定装载阶段边界，不是共享 VM 内核；不解释制品字节，也不拥有实例、帧、根或清理实现。
# 延迟链接的平台只绑定当前单元需要的能力；后续解析仍须经过平台的检查。
structure VmLoader<A, D, V, B, I, E> {
    decode: micro(A) -> Result<D, E>
    verify: micro(D) -> Result<V, E>
    bind: micro(V) -> Result<B, E>
    prepare: micro(B) -> Result<I, E>
}

imply VmLoader<A, D, V, B, I, E> {
    micro load(self, artifact: A) -> Result<I, VmLoadError<E>> {
        let decoded: D = match self.decode(artifact) {
            case Fine(data): data
            case Fail(reason): return Fail(VmLoadError { stage: Decode, cause: reason })
        }
        let checked: V = match self.verify(decoded) {
            case Fine(proof): proof
            case Fail(reason): return Fail(VmLoadError { stage: Verify, cause: reason })
        }
        let bound: B = match self.bind(checked) {
            case Fine(bindings): bindings
            case Fail(reason): return Fail(VmLoadError { stage: Bind, cause: reason })
        }
        match self.prepare(bound) {
            case Fine(image): Fine(image)
            case Fail(reason): Fail(VmLoadError { stage: Prepare, cause: reason })
        }
    }
}

# 映像可以复用，实例拥有自己的 globals、宿主授权、任务和根。
# 实例化可能执行初始化代码。失败时由平台撤销已注册的资源，禁止自动重试。
structure VmFactory<I, C, S, E> {
    instantiate: micro(I, C) -> Result<S, E>
}

imply VmFactory<I, C, S, E> {
    micro open(self, image: I, context: C) -> Result<S, VmLoadError<E>> {
        match self.instantiate(image, context) {
            case Fine(instance): Fine(instance)
            case Fail(reason): Fail(VmLoadError { stage: Instantiate, cause: reason })
        }
    }
}
