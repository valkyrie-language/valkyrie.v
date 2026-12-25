namespace nyar.vm.odin_vm;

using nyar.vm.odin_vm;
using std.collection.{ArrayList};
using std.types.{Option, Some, None};

# 实例化期获取的每一类资源都登记进撤销台账；失败回滚与关闭都按获取的相反顺序释放。
# 句柄失效由实例代次递增承担：释放后旧槽位/任务/根句柄不能再当作有效身份使用。
unite OdinReleaseStep {
    HostSlot { slot: OdinHostSlot }
    GlobalSlot { slot: OdinGlobalSlot }
    TaskHandle { task: OdinTaskId }
    RootHandle { root: OdinRootHandle }
}

micro odin_ledger_new() -> ArrayList<OdinReleaseStep> {
    return ArrayList::new(0)
}

micro odin_ledger_record(mut ledger: ArrayList<OdinReleaseStep>, step: OdinReleaseStep) -> unit {
    ledger.push(step)
}

micro odin_ledger_length(ledger: ArrayList<OdinReleaseStep>) -> usize {
    return ledger.length()
}

# 逆序撤销：后获取的先释放，先获取的后释放。撤销完成后台账清空，
# 失败实例化不会留下已登记资源的半初始化状态。
# 各资源的实际释放副作用由平台在对应步骤上执行；本台账只固定顺序与归属。
micro odin_ledger_revoke(mut ledger: ArrayList<OdinReleaseStep>) -> usize {
    let mut revoked: usize = 0
    while ledger.length() > 0 {
        match ledger.pop() {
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
    return revoked
}
