namespace nyar.vm.jvm;

using nyar.vm.jvm;
using std.collection.{ArrayList};
using std.types.{Result, Fine, Fail, Option, Some, None};

# JVM 值模型：原始值、浮点值、对象引用、空引用与无返回值。对象引用只携带目标类身份，
# 堆对象本身由运行时托管；本模块不定义堆布局与 GC。
unite JvmValue {
    Void
    Int64 { value: i64 }
    Float64 { value: f64 }
    ObjectRef { target: JvmClassKey }
    Null
}

enums JvmFrameError {
    LocalSlotOutOfRange
    StackOverflow
    StackUnderflow
}

# 帧：局部变量表 + 操作数栈。槽位上限在建帧时固定；读写都先核对边界，不静默截断。
class JvmFrame {
    method: JvmMethodId
    max_locals: usize
    max_stack: usize
    locals: ArrayList<JvmValue>
    stack: ArrayList<JvmValue>
}

imply JvmFrame {
    micro new(method: JvmMethodId, max_locals: usize, max_stack: usize) -> Self {
        let mut locals: ArrayList<JvmValue> = ArrayList::new(max_locals)
        let mut index: usize = 0
        while index < max_locals {
            locals.push(Void)
            index = index + 1
        }
        return JvmFrame {
            method: method,
            max_locals: max_locals,
            max_stack: max_stack,
            locals: locals,
            stack: ArrayList::new(max_stack),
        }
    }

    micro local_get(self, slot: usize) -> Result<JvmValue, JvmFrameError> {
        if slot >= self.max_locals { return Fail(LocalSlotOutOfRange) }
        return Fine(self.locals⁅slot⁆)
    }

    micro local_set(mut self, slot: usize, value: JvmValue) -> Result<unit, JvmFrameError> {
        if slot >= self.max_locals { return Fail(LocalSlotOutOfRange) }
        self.locals⁅slot⁆ = value
        return Fine(())
    }

    micro push(mut self, value: JvmValue) -> Result<unit, JvmFrameError> {
        if self.stack.length() >= self.max_stack { return Fail(StackOverflow) }
        self.stack.push(value)
        return Fine(())
    }

    micro pop(mut self) -> Result<JvmValue, JvmFrameError> {
        match self.stack.pop() {
            case Some(value): Fine(value)
            case None: Fail(StackUnderflow)
        }
    }

    micro depth(self) -> usize {
        return self.stack.length()
    }
}

enums JvmCallRejectReason {
    ClassNotInitialized
    MethodNotFound
    SignatureMismatch
    MethodNotStatic
    IllegalAccess
}

unite JvmCallPermission {
    Allowed
    Rejected { reason: JvmCallRejectReason }
}

# 调用权限核对：目标类必须已初始化；方法必须存在、签名匹配、静态/实例约定一致且可访问。
# 核对通过只授予调用许可，不创建帧；帧由执行入口在调用时建立。
micro jvm_state_ready(state: JvmInitialization) -> bool {
    match state {
        case Initialized: true
        else: false
    }
}

micro jvm_check_call(target: Option<JvmMethodDef>, signature: JvmMethodSignature, target_state: JvmInitialization, caller_static: bool) -> JvmCallPermission {
    if !jvm_state_ready(target_state) { return Rejected { reason: ClassNotInitialized } }
    let found: JvmMethodDef = match target {
        case Some(value): value
        case None: return Rejected { reason: MethodNotFound }
    }
    if !jvm_same_method_signature(found.signature, signature) { return Rejected { reason: SignatureMismatch } }
    if found.flags.is_static != caller_static { return Rejected { reason: MethodNotStatic } }
    if !found.flags.is_public { return Rejected { reason: IllegalAccess } }
    return Allowed
}

# 调用结果三通道：正常返回、guest 抛出、引擎故障。Guest 抛出可被异常处理器匹配；
# 引擎故障（格式损坏、内部状态矛盾等）不是 guest 异常，不能被捕获，也不算正常返回。
unite JvmCallOutcome<R, E, F> {
    Returned { result: R }
    Raised { cause: E }
    Fault { reason: F }
}

# 异常处理器：覆盖 [start, end) 区间；catch_type 为 None 表示捕获任意类型。
structure JvmExceptionHandler {
    start: usize
    end: usize
    handler_pc: usize
    catch_type: Option<JvmClassKey>
}

# 异常分发：按表顺序查找覆盖抛出点且类型匹配的处理器；返回处理器 PC，无匹配返回 None。
micro jvm_find_handler(handlers: [JvmExceptionHandler], pc: usize, thrown: JvmClassKey) -> Option<usize> {
    let mut index: usize = 0
    while index < handlers.length() {
        let handler: JvmExceptionHandler = handlers⁅index⁆
        if pc >= handler.start && pc < handler.end {
            match handler.catch_type {
                case None: return Some(handler.handler_pc)
                case Some(catch_type):
                    if jvm_same_class(catch_type, thrown) { return Some(handler.handler_pc) }
            }
        }
        index = index + 1
    }
    return None
}

structure JvmThrownException {
    type: JvmClassKey
    value: JvmValue
}
