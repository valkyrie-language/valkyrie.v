namespace std.data;

using std.primitive.{usize};

using std.text.{utf8};

using std.types.{Result};

# ── 执行形态独立维度 ────────────────────────────────────────────────
#
# 单次、逐项流式、批量、借用视图与可暂停推进按需实现，不强制普通整数投影
# 携带异步状态机。暂缺与背压不是 Partial，取消不是格式错误；每次操作的状态
# 由本次操作持有，恢复不重新调用已有副作用的取值逻辑，不重发已发布事件。
# 资源合同随数据跨层传递，子层只能收紧不能重置。

enums DataWaitKind {
    Input
    OutputSpace
    Event
    None
}

# 一次推进报告：分别记录已接纳输入、实际观察工作量、已交付项数、等待原因
# 与终态/取消。零进展必须给出等待原因或终态，不得忙等。
structure DataAdvanceReport {
    accepted_input: usize
    observed_work: usize
    produced_items: usize
    waiting: DataWaitKind
    finished: bool
    cancelled: bool
}

micro new_data_advance_report(
    accepted_input: usize,
    observed_work: usize,
    produced_items: usize,
    waiting: DataWaitKind,
    finished: bool,
    cancelled: bool
) -> DataAdvanceReport {
    return DataAdvanceReport {
        accepted_input: accepted_input,
        observed_work: observed_work,
        produced_items: produced_items,
        waiting: waiting,
        finished: finished,
        cancelled: cancelled
    }
}

micro data_wait_kind_is_none(waiting: DataWaitKind) -> bool {
    match waiting {
        case None: return true
        case Input: return false
        case OutputSpace: return false
        case Event: return false
    }
}

# 借用视图：只在 lease 声明的窗口/有效期内成立；释放方由 owner 指定，最后使用点
# 之后不得再读；跨窗口由调用者选择持有（复制）或拒绝，不隐式退回分配。
structure DataBorrowLease {
    owner: usize
    window: usize
}

micro new_data_borrow_lease(owner: usize, window: usize) -> DataBorrowLease {
    return DataBorrowLease {
        owner: owner,
        window: window
    }
}

# 逐项流式推进会话：接受有限输入与输出容量上限，报告等待/背压或已交付。
# 同一实例只能终结一次；取消后事件不得触发重复提交。
trait DataAdvanceSession<Input> {
    micro advance(mut self, input: Input, output_capacity: usize, budget: usize) -> DataOutcome<DataAdvanceReport>
}

# 流式投影：直接交由真实目标或有约束交付机制消费，不把“写入令牌”当作已交付。
trait DataStreamProjector<Input> {
    micro project_next(mut self, input: Input, output_capacity: usize, budget: usize) -> DataOutcome<DataAdvanceReport>
}

# 流式恢复：逐项提交后报告已发布边界；尾部失败可与已发布项同时成立。
trait DataStreamRestorer<Input> {
    micro restore_next(mut self, input: Input, output_capacity: usize, budget: usize) -> DataOutcome<DataAdvanceReport>
}

# 借用投影：View 只在 lease 有效窗口内可用，超期拒绝而非静默复制。
trait DataBorrowingProjector<View> {
    micro project_borrowed(self, request: DataProjectionRequest, lease: DataBorrowLease) -> DataOutcome<View>
}

# 批量投影：交付合同与回执语义使用 restoration.v 的 DataBatchReceipt。
trait DataBatchProjector<Input> {
    micro project_batch(self, inputs: [Input], request: DataProjectionRequest, delivery: DataBatchDelivery) -> DataOutcome<DataBatchReceipt>
}