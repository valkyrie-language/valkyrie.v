namespace std.data;

using std.collection.{ArrayList};

using std.primitive.{usize};

using std.text.{utf8};

using std.types.{Result};

# ── 对象恢复（Restore）：结构化错误直返与批次交付合同 ────────────────
#
# 恢复先识别有效合同与版本，收集/转换字段，核验跨字段关系，最后通过对象自己
# 的构造器或工厂提交；失败撤销私有暂存，不发布半成品。入口直接返回
# `Result<Restored, DataRestoreError>`，错误携带逻辑路径、关联路径与零或一或
# 多个实际来源位置；没有物理位置时不伪造文件或 0..0。展示诊断由上层从结构化
# 事实单向生成，不靠解析 message 或全局最后错误。

enums DataRestoreStage {
    IdentifyContract
    ReadFields
    TransformFields
    CheckInvariants
    Commit
}

enums DataMappingFailure {
    MissingRequired
    UndecodableValue
    Truncated
    OutOfRange
    DuplicateConflict
    UnknownDiscriminant
    VersionUnsupported
    MigrationRequired
    CrossFieldInvariant
    ReferenceUnresolved
    ResourceLimit
}

[tag(DataPathSegmentTag)]
unite DataPathSegment {
    Field { name: utf8 }
    Index { position: usize }
    Branch { tag: utf8 }
}

structure DataRestorePath {
    segments: [DataPathSegment]
}

micro data_restore_path_root() -> DataRestorePath {
    return DataRestorePath {
        segments: []
    }
}

# 错误位置：可为零个（纯内存无物理位置的跨字段错误）、一个或多个（跨字段冲突
# 两处、重复出现多处）。`Physical` 用真实 DataOrigin；`Message` 指协议消息身份；
# `Memory` 指内存记录；不要求必须存在格式位置。
[tag(DataErrorLocationTag)]
unite DataErrorLocation {
    Physical { origin: DataOrigin }
    Message { identity: usize }
    Memory { label: utf8 }
}

structure DataRestoreError {
    direction: DataMappingDirection
    binding: DataMappingBinding
    stage: DataRestoreStage
    path: DataRestorePath
    related_paths: [DataRestorePath]
    locations: [DataErrorLocation]
    failure: DataMappingFailure
    detail: utf8
}

micro new_data_restore_error(
    direction: DataMappingDirection,
    binding: DataMappingBinding,
    stage: DataRestoreStage,
    path: DataRestorePath,
    related_paths: [DataRestorePath],
    locations: [DataErrorLocation],
    failure: DataMappingFailure,
    detail: utf8
) -> DataRestoreError {
    return DataRestoreError {
        direction: direction,
        binding: binding,
        stage: stage,
        path: path,
        related_paths: related_paths,
        locations: locations,
        failure: failure,
        detail: detail
    }
}

structure DataRestoreRequest {
    binding: DataMappingBinding
}

micro new_data_restore_request(binding: DataMappingBinding) -> DataRestoreRequest {
    return DataRestoreRequest {
        binding: binding
    }
}

# 单次恢复：调用者直接取得结构化映射错误与可选来源；不经过 DataOutcome 的
# Diagnostic 分支，不丢对象路径。
trait DataRestorer<Source, Restored> {
    micro restore(self, source: Source, request: DataRestoreRequest) -> Result<Restored, DataRestoreError>
}

# 批次交付合同：分别声明，不允许用“提交数量+首错”冒充所有模式。
# - PrefixOnly：只允许连续前缀提交，prefix_count 才是完整已提交范围；
# - PerItem / Unordered：必须保留准确已提交集合（含身份）与问题集合；
# - Atomic：失败对外零发布（committed 为空）。
enums DataBatchDelivery {
    PrefixOnly
    PerItem
    Unordered
    Atomic
}

enums DataBatchTerminal {
    Complete
    Failed
    Cancelled
    Truncated
}

structure DataCommittedItem {
    index: usize
    has_identity: bool
    identity: usize
}

structure DataItemProblem {
    index: usize
    error: DataRestoreError
}

structure DataBatchReceipt {
    delivery: DataBatchDelivery
    committed: [DataCommittedItem]
    problems: [DataItemProblem]
    terminal: DataBatchTerminal
    terminal_index: usize
    prefix_count: usize
}

micro data_batch_receipt_prefix(prefix_count: usize, terminal: DataBatchTerminal, terminal_index: usize) -> DataBatchReceipt {
    let mut committed: ArrayList<DataCommittedItem> = ArrayList::new(prefix_count)
    let mut i: usize = 0
    while i < prefix_count {
        committed.push(DataCommittedItem {
            index: i,
            has_identity: false,
            identity: 0
        })
        i = i + 1
    }
    return DataBatchReceipt {
        delivery: PrefixOnly,
        committed: committed.to_array(),
        problems: [],
        terminal: terminal,
        terminal_index: terminal_index,
        prefix_count: prefix_count
    }
}

micro data_batch_receipt_atomic_failed(problem_index: usize, error: DataRestoreError) -> DataBatchReceipt {
    let mut problems: ArrayList<DataItemProblem> = ArrayList::new(1)
    problems.push(DataItemProblem {
        index: problem_index,
        error: error
    })
    return DataBatchReceipt {
        delivery: Atomic,
        committed: [],
        problems: problems.to_array(),
        terminal: Failed,
        terminal_index: problem_index,
        prefix_count: 0
    }
}

micro data_batch_receipt_per_item(committed: [DataCommittedItem], problems: [DataItemProblem], delivery: DataBatchDelivery, terminal: DataBatchTerminal, terminal_index: usize) -> DataBatchReceipt {
    return DataBatchReceipt {
        delivery: delivery,
        committed: committed,
        problems: problems,
        terminal: terminal,
        terminal_index: terminal_index,
        prefix_count: 0
    }
}

# 批量恢复：交付模式由请求显式选择，回执按该模式报告准确已提交集合或前缀。
trait DataBatchRestorer<Input> {
    micro restore_batch(self, inputs: [Input], request: DataRestoreRequest, delivery: DataBatchDelivery) -> DataOutcome<DataBatchReceipt>
}