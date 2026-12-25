namespace nyar.vm.legend_vm;

using nyar.vm.legend_vm;
using std.types.{Result, Fine, Fail};

# 根持有方：交出方为语言解释器，接收方为残余目标。
enums LegendHolder {
    Interpreter
    Residual
}

enums LegendHandoffPhase {
    HeldByInterpreter
    HeldByResidual
}

enums LegendHandoffError {
    PublishFailed
    UnexpectedHolder
}

structure LegendRootLease<Root> {
    root: Root
    holder: LegendHolder
}

# 发布动作：由目标侧设施提供；成功返回接收方持有的根（身份与别名不变），
# 失败说明接收方根未发布，旧持有方继续保护该根，接收方根由平台清理。
structure LegendRootPublish<Root> {
    publish: micro(Root) -> Result<Root, LegendHandoffError>
}

# 根交接状态机：进入残余先发布接收方根，发布成功后才释放交出方根；
# 回到解释器先发布解释器侧根，成功后释放残余侧根。任一阶段失败都不产生半交接根。
class LegendHandoff<Root> {
    _phase: LegendHandoffPhase
    _lease: LegendRootLease<Root>
}

imply LegendHandoff<Root> {
    micro new_interpreter(root: Root) -> Self {
        return LegendHandoff {
            _phase: HeldByInterpreter,
            _lease: LegendRootLease { root: root, holder: Interpreter }
        }
    }

    # 进入残余：先在残余侧发布接收方根；成功后释放解释器侧根。
    # 发布失败保持原持有方与原根不变。
    micro publish_to_residual(mut self, candidate: Root, publish: LegendRootPublish<Root>) -> Result<LegendRootLease<Root>, LegendHandoffError> {
        match self._phase {
            case HeldByInterpreter: ()
            case HeldByResidual: return Fail(UnexpectedHolder)
        }
        match publish.publish(candidate) {
            case Fine(published):
                self._phase = HeldByResidual
                self._lease = LegendRootLease { root: published, holder: Residual }
                return Fine(self._lease)
            case Fail(error): return Fail(error)
        }
    }

    # 回到解释器：先在解释器侧发布根；成功后释放残余侧根。
    # 发布失败保持残余侧持有，不把根交给未发布的解释器侧。
    micro publish_back_to_interpreter(mut self, candidate: Root, publish: LegendRootPublish<Root>) -> Result<LegendRootLease<Root>, LegendHandoffError> {
        match self._phase {
            case HeldByResidual: ()
            case HeldByInterpreter: return Fail(UnexpectedHolder)
        }
        match publish.publish(candidate) {
            case Fine(published):
                self._phase = HeldByInterpreter
                self._lease = LegendRootLease { root: published, holder: Interpreter }
                return Fine(self._lease)
            case Fail(error): return Fail(error)
        }
    }

    micro lease(self) -> LegendRootLease<Root> {
        return self._lease
    }
}

# 跨边界状态：根与 checkpoint 同属一方持有。进入残余期间残余目标持有帧与根，
# 回到解释器后解释器持有 guest checkpoint 与根；交接不复制对象，身份与别名保持。
structure LegendBoundary<Root, C> {
    lease: LegendRootLease<Root>
    checkpoint: C
}

imply LegendBoundary<Root, C> {
    micro holder(self) -> LegendHolder {
        return self.lease.holder
    }
}
