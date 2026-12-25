namespace nyar.vm.legend_vm;

using nyar.vm.legend_vm;
using std.types.{Result, Fine, Fail};

micro ok_publish() -> LegendRootPublish<u64> {
    return LegendRootPublish {
        publish: micro(root: u64) -> Result<u64, LegendHandoffError> { return Fine(root) }
    }
}

micro failing_publish() -> LegendRootPublish<u64> {
    return LegendRootPublish {
        publish: micro(root: u64) -> Result<u64, LegendHandoffError> { return Fail(PublishFailed) }
    }
}

[test]
micro publish_failure_keeps_old_root() {
    let mut handoff: LegendHandoff<u64> = LegendHandoff::new_interpreter(11)
    match handoff.publish_to_residual(22, failing_publish()) {
        case Fine(_): panic("publish should have failed")
        case Fail(error):
            match error {
                case PublishFailed: ()
                else: panic("wrong handoff error")
            }
    }

    let current: LegendRootLease<u64> = handoff.lease()
    match current.holder {
        case Interpreter:
            if current.root != 11 { panic("old root replaced after failed publish") }
        case Residual: panic("holder changed after failed publish")
    }
}

[test]
micro successful_handoff_preserves_root_identity() {
    let mut handoff: LegendHandoff<u64> = LegendHandoff::new_interpreter(11)
    let publish: LegendRootPublish<u64> = ok_publish()

    match handoff.publish_to_residual(11, publish) {
        case Fine(lease):
            match lease.holder {
                case Residual:
                    if lease.root != 11 { panic("root identity lost on entry") }
                case Interpreter: panic("wrong holder after entry")
            }
        case Fail(_): panic("entry publish failed")
    }

    match handoff.publish_back_to_interpreter(11, publish) {
        case Fine(lease):
            match lease.holder {
                case Interpreter:
                    if lease.root != 11 { panic("root identity lost on return") }
                case Residual: panic("wrong holder after return")
            }
        case Fail(_): panic("return publish failed")
    }
}

[test]
micro return_without_residual_holder_is_rejected() {
    let mut handoff: LegendHandoff<u64> = LegendHandoff::new_interpreter(11)
    match handoff.publish_back_to_interpreter(11, ok_publish()) {
        case Fine(_): panic("return from interpreter side accepted")
        case Fail(error):
            match error {
                case UnexpectedHolder: ()
                else: panic("wrong holder error")
            }
    }
}
