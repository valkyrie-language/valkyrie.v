namespace nyar.vm.odin_vm;

using nyar.vm.odin_vm;
using nyar.vm.{VmStep, VmSlice, VmInterpreter, VmOutcome, VmFault, VmFaultKind};
using std.collection.{ArrayList};
using std.types.{Result, Fine, Fail, Option, Some, None};

# 帧绑定到入口与局部槽位数；根是帧内已发布的活跃根句柄快照。
structure OdinFrame {
    entry: OdinEntry
    locals: u32
    roots: [OdinRootHandle]
}

# 状态点：进入可能重入的宿主回调前发布；返回后按代次与帧深度重新观察状态。
structure OdinCheckpoint {
    frame_depth: usize
    roots: [OdinRootHandle]
    generation: u32
}

# 解释器活动状态是引用类型；帧栈与活跃根由本实例持有，不共享全局寄存器或对象模型。
class OdinExecutionState {
    instance: OdinInstanceId
    generation: u32
    frames: ArrayList<OdinFrame>
    active_roots: ArrayList<OdinRootHandle>
}

enums OdinInvokeError {
    InstanceClosed
    InstanceIdentityMismatch
    FunctionOutOfRange
    EntryNotMarked
}

imply OdinExecutionState {
    micro new(instance: OdinInstanceId, generation: u32) -> Self {
        return OdinExecutionState {
            instance: instance,
            generation: generation,
            frames: ArrayList::new(0),
            active_roots: ArrayList::new(0)
        }
    }

    micro push_frame(mut self, frame: OdinFrame) -> unit {
        self.frames.push(frame)
    }

    micro pop_frame(mut self) -> Option<OdinFrame> {
        return self.frames.pop()
    }

    micro frame_depth(self) -> usize {
        return self.frames.length()
    }

    micro publish_root(mut self, handle: OdinRootHandle) -> unit {
        self.active_roots.push(handle)
    }

    micro root_count(self) -> usize {
        return self.active_roots.length()
    }

    micro snapshot(self) -> OdinCheckpoint {
        return OdinCheckpoint {
            frame_depth: self.frames.length(),
            roots: self.active_roots.to_array(),
            generation: self.generation
        }
    }
}

# 入口核对：实例存活、入口归属本实例、函数号在表内、函数被标记为入口。
# 核对通过才产生帧；调用方不能凭槽位或局部序号绕过这些检查。
micro odin_check_entry(description: OdinModuleDescription, instance: OdinInstance, entry: OdinEntry) -> Result<OdinFrame, OdinInvokeError> {
    if !instance.alive() { return Fail(InstanceClosed) }
    if !odin_entry_belongs(entry, instance.id) { return Fail(InstanceIdentityMismatch) }
    let target: OdinFunctionDescriptor = match odin_function_at(description, entry.function.value) {
        case Some(found): found
        case None: return Fail(FunctionOutOfRange)
    }
    if !target.entry { return Fail(EntryNotMarked) }
    return Fine(OdinFrame { entry: entry, locals: target.locals, roots: [] })
}

# 解释器包装：步进协议复用 nyar.vm 的 VmStep/VmSlice/VmInterpreter；
# 一个 step 可以是一条指令或一个有界基本块，预算只按步计数。
structure OdinInterpreter<S, R, H, E> {
    step: micro(state: S) -> VmStep<R, H, E>
}

imply OdinInterpreter<S, R, H, E> {
    micro run(self, state: S, budget: usize) -> VmSlice<R, H, E> {
        let interpreter: VmInterpreter<S, R, H, E> = VmInterpreter { step: self.step }
        return interpreter.run_slice(state, budget)
    }
}

# 回调是否允许重入以导入合同为准；未声明重入的宿主调用不得在帧内再次进入本实例。
micro odin_host_allows_reentry(contract: OdinImport) -> bool {
    return contract.may_reenter
}

# 进入宿主回调前发布状态点与活跃根；回调返回后用本核对重新观察，
# 代次或帧深度变化说明状态已被重入改写，不得沿用回调前缓存。
micro odin_checkpoint_valid(state: OdinExecutionState, checkpoint: OdinCheckpoint) -> bool {
    return state.generation == checkpoint.generation && state.frames.length() == checkpoint.frame_depth
}

# guest 抛出走 VmStep::Raised，是语言可见的正常协议分支；引擎故障走 Fault 通道。
micro odin_guest<R, H, E, F>(step: VmStep<R, H, E>) -> VmOutcome<R, H, E, F> {
    return Guest { step: step }
}

micro odin_engine_fault<R, H, E, F>(kind: VmFaultKind, detail: F) -> VmOutcome<R, H, E, F> {
    return Fault { fault: VmFault { kind: kind, detail: detail } }
}
