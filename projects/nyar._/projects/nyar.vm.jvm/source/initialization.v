namespace nyar.vm.jvm;

using nyar.vm.jvm;
using std.collection.{ArrayList};
using std.types.{Result, Fine, Fail, Option, Some, None};

# 类文件的二进制名在同一运行时驻留。定义加载器是类身份的一部分，发起加载器不是；不同定义加载器的同名类状态隔离。
structure JvmDefiningLoaderId { value: u64 }
structure JvmBinaryNameId { value: u64 }
structure JvmClassKey {
    loader: JvmDefiningLoaderId
    name: JvmBinaryNameId
}

micro jvm_same_class(left: JvmClassKey, right: JvmClassKey) -> bool {
    return left.loader.value == right.loader.value && left.name.value == right.name.value
}

structure JvmThreadId { value: u64 }

unite JvmInitialization {
    Linked
    Initializing { owner: JvmThreadId }
    Initialized
    Erroneous
}

enums JvmInitAction {
    ClaimInitialization
    ContinueUse
    WaitForOwner
    RejectFailedClass
}

# 在类初始化锁下决定下一步。Claim 必须先发布 owner，再离锁初始化父类与自身；
# 失败态对该类定义永久有效。等待者醒来后重新检查，不能重复执行初始化副作用。
micro jvm_active_use(state: JvmInitialization, caller: JvmThreadId) -> JvmInitAction {
    match state {
        case Linked: ClaimInitialization
        case Initializing { owner }:
            if owner.value == caller.value { ContinueUse } else { WaitForOwner }
        case Initialized: ContinueUse
        case Erroneous: RejectFailedClass
    }
}

# 初始化父类必须先于自身完成；父类未就绪时不能进入本类的 <clinit>。
micro jvm_superclass_initialized(parent: JvmInitialization) -> bool {
    match parent {
        case Initialized: true
        else: false
    }
}

enums JvmInitClaimError {
    AlreadyOwned
    FailedClass
}

enums JvmInitTransitionError {
    NotRegistered
    NotInitializing
    FailedClass
}

# 协调器条目：类键、初始化状态、首次失败原因。失败原因只记录首次，不被后续失败覆盖。
structure JvmInitEntry {
    key: JvmClassKey
    state: JvmInitialization
    failure: Option<u64>
}

# 类初始化协调器：裁决谁进入初始化、谁等待、谁被永久拒绝。
# 协调器不执行 <clinit> 副作用，也不触碰常量池或方法表；状态迁移只经本类方法发生。
class JvmInitializationCoordinator {
    _entries: ArrayList<JvmInitEntry>
}

imply JvmInitializationCoordinator {
    micro new() -> Self {
        return JvmInitializationCoordinator { _entries: ArrayList::new(0) }
    }

    micro _find(self, key: JvmClassKey) -> Option<usize> {
        let mut index: usize = 0
        while index < self._entries.length() {
            if jvm_same_class(self._entries⁅index⁆.key, key) { return Some(index) }
            index = index + 1
        }
        return None
    }

    # 未注册的类按 Linked 处理：首次使用才进入 claim。
    micro state_of(self, key: JvmClassKey) -> JvmInitialization {
        let found: Option<usize> = self._find(key)
        if found.is_none() { return Linked }
        return self._entries⁅found.unwrap()⁆.state
    }

    micro failure_of(self, key: JvmClassKey) -> Option<u64> {
        let found: Option<usize> = self._find(key)
        if found.is_none() { return None }
        return self._entries⁅found.unwrap()⁆.failure
    }

    micro action(self, key: JvmClassKey, caller: JvmThreadId) -> JvmInitAction {
        return jvm_active_use(self.state_of(key), caller)
    }

    # claim：在初始化锁内把 Linked 推进为 Initializing 并发布 owner。
    # 同线程递归进入返回 Fine；其他线程正在初始化返回 AlreadyOwned；失败态拒绝。
    micro claim(mut self, key: JvmClassKey, caller: JvmThreadId) -> Result<unit, JvmInitClaimError> {
        let found: Option<usize> = self._find(key)
        if found.is_none() {
            self._entries.push(JvmInitEntry { key: key, state: Initializing { owner: caller }, failure: None })
            return Fine(())
        }
        let index: usize = found.unwrap()
        let entry: JvmInitEntry = self._entries⁅index⁆
        match entry.state {
            case Linked:
                self._entries⁅index⁆ = JvmInitEntry { key: key, state: Initializing { owner: caller }, failure: None }
                Fine(())
            case Initializing { owner }:
                if owner.value == caller.value { Fine(()) } else { Fail(AlreadyOwned) }
            case Initialized: Fine(())
            case Erroneous: Fail(FailedClass)
        }
    }

    # complete：只有当前 owner 能把 Initializing 收尾为 Initialized。
    micro complete(mut self, key: JvmClassKey) -> Result<unit, JvmInitTransitionError> {
        let found: Option<usize> = self._find(key)
        if found.is_none() { return Fail(NotRegistered) }
        let index: usize = found.unwrap()
        let entry: JvmInitEntry = self._entries⁅index⁆
        match entry.state {
            case Initializing { owner }:
                self._entries⁅index⁆ = JvmInitEntry { key: key, state: Initialized, failure: None }
                Fine(())
            case Erroneous: Fail(FailedClass)
            else: Fail(NotInitializing)
        }
    }

    # fail：把类标记为 Erroneous。失败态永久有效；已失败的类保留首次失败原因，不被覆盖。
    micro fail(mut self, key: JvmClassKey, cause: u64) -> unit {
        let found: Option<usize> = self._find(key)
        if found.is_none() {
            self._entries.push(JvmInitEntry { key: key, state: Erroneous, failure: Some(cause) })
            return
        }
        let index: usize = found.unwrap()
        let entry: JvmInitEntry = self._entries⁅index⁆
        match entry.state {
            case Erroneous: ()
            else:
                self._entries⁅index⁆ = JvmInitEntry { key: key, state: Erroneous, failure: Some(cause) }
        }
    }
}
