namespace nyar.vm.odin_vm;

using nyar.vm.odin_vm;
using nyar.vm.{VmFactory, VmLoadError};
using std.collection.{ArrayList};
using std.types.{Result, Fine, Fail, Option, Some, None};

structure OdinTaskId { value: u64 }
structure OdinGlobalSlot { index: u32 }
structure OdinRootHandle { index: u32 }

unite OdinInstanceState {
    Opened
    Closed
}

enums OdinInstantiateError {
    GlobalsDenied
    TaskClaimFailed
}

# 实例化上下文只携带本次申请的资源量与分配到的实例身份；映像本身在实例间共享。
structure OdinInstanceContext {
    instance_id: OdinInstanceId
    requested_globals: u32
    requested_tasks: u32
}

# 活动实例拥有 globals、任务、根、生命周期与代次。实例身份不随槽位复用；
# 同一局部函数号在两个实例间不是同一全局入口，跨实例入口必须重新核对身份。
class OdinInstance {
    id: OdinInstanceId
    generation: u32
    globals: u32
    tasks: u32
    roots: ArrayList<OdinRootHandle>
    state: OdinInstanceState
    ledger: ArrayList<OdinReleaseStep>
}

imply OdinInstance {
    micro alive(self) -> bool {
        match self.state {
            case Opened: true
            case Closed: false
        }
    }

    # 发布活跃根；根句柄登记进台账，关闭时随实例统一撤销。
    micro publish_root(mut self, handle: OdinRootHandle) -> unit {
        self.roots.push(handle)
        self.ledger.push(RootHandle { root: handle })
    }

    # 移除活跃根；句柄不删除，释放归属由台账与代次承担。
    micro drop_root(mut self, handle: OdinRootHandle) -> unit {
        let mut kept: ArrayList<OdinRootHandle> = ArrayList::new(0)
        let mut cursor: usize = 0
        while cursor < self.roots.length() {
            let existing: OdinRootHandle = self.roots⁅cursor⁆
            if existing.index != handle.index { kept.push(existing) }
            cursor = cursor + 1
        }
        self.roots = kept
    }

    micro root_count(self) -> usize {
        return self.roots.length()
    }

    # 关闭：逆序撤销台账资源，清空根发布，代次递增使旧句柄失效。
    # 关闭后的实例不能再被选为入口，也不恢复到上一代次。
    micro close(mut self) -> usize {
        let mut revoked: usize = 0
        while self.ledger.length() > 0 {
            match self.ledger.pop() {
                case Some(step):
                    match step {
                        case HostSlot { slot }: ()
                        case GlobalSlot { slot }: ()
                        case TaskHandle { task }: ()
                        case RootHandle { root }: ()
                    }
                    revoked = revoked + 1
                case None: ()
            }
        }
        self.roots.clear()
        self.state = Closed
        self.generation = self.generation + 1
        return revoked
    }
}

# 按上下文申请 globals 与任务；先占有的资源记入撤销台账。
# 任一阶段失败即逆序撤销已获资源，不发布半初始化实例，也不安排自动重试。
micro odin_open_instance(image: OdinModuleImage, context: OdinInstanceContext) -> Result<OdinInstance, OdinInstantiateError> {
    let mut ledger: ArrayList<OdinReleaseStep> = odin_ledger_new()
    if context.requested_globals > image.globals {
        return Fail(GlobalsDenied)
    }
    let mut g: u32 = 0
    while g < context.requested_globals {
        odin_ledger_record(ledger, GlobalSlot { slot: OdinGlobalSlot { index: g } })
        g = g + 1
    }
    if context.requested_tasks == 0 {
        odin_ledger_revoke(ledger)
        return Fail(TaskClaimFailed)
    }
    let mut t: u32 = 0
    while t < context.requested_tasks {
        odin_ledger_record(ledger, TaskHandle { task: OdinTaskId { value: t as u64 } })
        t = t + 1
    }
    let instance: OdinInstance = OdinInstance {
        id: context.instance_id,
        generation: 1,
        globals: context.requested_globals,
        tasks: context.requested_tasks,
        roots: ArrayList::new(0),
        state: Opened,
        ledger: ledger
    }
    return Fine(instance)
}

# 入口身份匹配：实例号与局部函数号必须同时一致。
micro odin_entries_match(left: OdinEntry, right: OdinEntry) -> bool {
    return left.instance.value == right.instance.value && left.function.value == right.function.value
}

# 入口只归属于登记实例；局部函数号相同不构成跨实例入口。
micro odin_entry_belongs(entry: OdinEntry, instance: OdinInstanceId) -> bool {
    return entry.instance.value == instance.value
}

# 实例工厂：把平台提供的实例化闭包装进 nyar.vm 的装载协议；
# 实例化失败由 VmFactory 映射为 Instantiate 阶段错误，平台不在这里自动重试。
structure OdinInstanceFactory<C, S, E> {
    create: micro(image: OdinModuleImage, context: C) -> Result<S, E>
}

imply OdinInstanceFactory<C, S, E> {
    micro open(self, image: OdinModuleImage, context: C) -> Result<S, VmLoadError<E>> {
        let factory: VmFactory<OdinModuleImage, C, S, E> = VmFactory { instantiate: self.create }
        return factory.open(image, context)
    }
}
