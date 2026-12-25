namespace nyar.vm.jvm;

using nyar.vm.jvm;
using std.collection.{ArrayList};
using std.types.{Result, Fine, Fail, Option, Some, None};

# 装载阶段标记：用于定位失败发生在哪一步。具体原因保留平台类型，不用布尔值代替已验证对象。
enums JvmLoadStage {
    Decode
    Verify
    Prepare
    Define
    Resolve
    Initialize
    Invoke
}

structure JvmLoadFailure<E> {
    stage: JvmLoadStage
    cause: E
}

enums JvmDefineError {
    DuplicateDefinition
    VerifyRejected
    NotPublished
}

# 已发布到运行时的类定义。状态由初始化协调器推进；仓库只持有定义、证据与当前状态快照。
structure JvmLoadedClass {
    def: JvmClassDef
    proof: JvmVerifyProof
    state: JvmInitialization
}

# 定义加载器表：同一仓库内按类键隔离。不同定义加载器的同名类是两条独立条目；
# 同一类键重复 define 必须拒绝，不能覆盖已发布定义。
class JvmClassRepository {
    _entries: ArrayList<JvmLoadedClass>
}

imply JvmClassRepository {
    micro new() -> Self {
        return JvmClassRepository { _entries: ArrayList::new(0) }
    }

    micro length(self) -> usize {
        return self._entries.length()
    }

    micro lookup(self, key: JvmClassKey) -> Option<JvmLoadedClass> {
        let mut index: usize = 0
        while index < self._entries.length() {
            let entry: JvmLoadedClass = self._entries⁅index⁆
            if jvm_same_class(entry.def.key, key) { return Some(entry) }
            index = index + 1
        }
        return None
    }

    # define：重复定义拒绝；验证证据不通过拒绝。检查全部通过后才发布条目，失败不留下半成品。
    micro define(mut self, def: JvmClassDef, proof: JvmVerifyProof) -> Result<JvmClassKey, JvmDefineError> {
        if self.lookup(def.key).is_some() { return Fail(DuplicateDefinition) }
        if !jvm_verify_proof_ok(proof) { return Fail(VerifyRejected) }
        self._entries.push(JvmLoadedClass { def: def, proof: proof, state: Linked })
        return Fine(def.key)
    }

    # 把已发布类标记为 Initialized；未注册或失败态不允许改写成成功。
    micro mark_initialized(mut self, key: JvmClassKey) -> Result<unit, JvmDefineError> {
        let mut index: usize = 0
        while index < self._entries.length() {
            let entry: JvmLoadedClass = self._entries⁅index⁆
            if jvm_same_class(entry.def.key, key) {
                match entry.state {
                    case Erroneous: return Fail(NotPublished)
                    else:
                        self._entries⁅index⁆ = JvmLoadedClass { def: entry.def, proof: entry.proof, state: Initialized }
                        return Fine(())
                }
            }
            index = index + 1
        }
        return Fail(NotPublished)
    }

    micro mark_failed(mut self, key: JvmClassKey) -> unit {
        let mut index: usize = 0
        while index < self._entries.length() {
            let entry: JvmLoadedClass = self._entries⁅index⁆
            if jvm_same_class(entry.def.key, key) {
                match entry.state {
                    case Erroneous: ()
                    else:
                        self._entries⁅index⁆ = JvmLoadedClass { def: entry.def, proof: entry.proof, state: Erroneous }
                }
                return
            }
            index = index + 1
        }
    }
}

# 装载链：decode → verify → prepare → define。各阶段由平台注入实现；
# 本结构只规定阶段边界与错误归类，不解释制品字节，也不拥有实例、帧或根。
structure JvmLoadPipeline<A, D, E> {
    decode: micro(A) -> Result<D, E>
    verify: micro(D) -> Result<JvmClassDef, E>
    prepare: micro(JvmClassDef) -> Result<JvmVerifyProof, E>
}

imply JvmLoadPipeline<A, D, E> {
    # publish：顺序跑完各阶段；任一步失败即在该阶段返回，仓库不被写入半成品。
    micro publish(self, repo: mut JvmClassRepository, artifact: A) -> Result<JvmClassKey, JvmLoadFailure<E>> {
        let decoded: D = match self.decode(artifact) {
            case Fine(value): value
            case Fail(reason): return Fail(JvmLoadFailure { stage: Decode, cause: reason })
        }
        let def: JvmClassDef = match self.verify(decoded) {
            case Fine(value): value
            case Fail(reason): return Fail(JvmLoadFailure { stage: Verify, cause: reason })
        }
        let proof: JvmVerifyProof = match self.prepare(def) {
            case Fine(value): value
            case Fail(reason): return Fail(JvmLoadFailure { stage: Prepare, cause: reason })
        }
        match repo.define(def, proof) {
            case Fine(key): Fine(key)
            case Fail(reason): Fail(JvmLoadFailure { stage: Define, cause: reason })
        }
    }
}
