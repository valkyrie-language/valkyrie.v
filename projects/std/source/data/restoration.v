namespace std.data;

using std.primitive.{usize};

using std.text.{utf8};

# ── 对象恢复（Restore）与构造路径 ──────────────────────────────────
#
# 恢复不意味着把输入字段逐项填回对象内存。它先识别有效合同与版本，收集与转换
# 必要事实，核验跨字段关系，最后通过对象自己的构造器或工厂提交；失败时撤销
# 私有暂存，未完成对象不得泄漏。本文件只声明与格式无关的读取/恢复能力、构造
# 阶段和带对象路径的错误，不引入具体格式或反射。
#
# `Source` 可以是内存记录、JSON 成员视图、二进制受界记录或已校验协议消息载荷；
# 读取端必须满足恢复器的构造要求，静态可查的组合在编译时拒绝，依输入值或协商
# 版本的组合在读取时拒绝。缺能力不得自动 stringify、猜 tag 或先转 JSON。

# 恢复所处阶段：错误必须说明阶段、合同及版本、对象路径与格式/消息位置。
enums DataRestoreStage {
    IdentifyContract
    ReadFields
    TransformFields
    CheckInvariants
    Commit
}

# 对象路径的一段：字段名、数组/序列索引或联合分支。字段不存在时指向父容器与
# 预期位置，不伪造零偏移。
[tag(DataPathSegmentTag)]
unite DataPathSegment {
    Field { name: utf8 }
    Index { position: usize }
    Branch { tag: utf8 }
}

# 完整对象路径按声明顺序持有各段；空路径表示对象根。
structure DataRestorePath {
    segments: [DataPathSegment]
}

micro data_restore_path_root() -> DataRestorePath {
    return DataRestorePath {
        segments: []
    }
}

# 带对象路径的恢复错误；`origin` 指出格式位置或消息/帧身份，`code` 为领域码，
# `detail` 只作说明，不用于函数分派。
structure DataRestoreError {
    stage: DataRestoreStage
    contract: DataContractVersion
    path: DataRestorePath
    origin: DataOrigin
    code: utf8
    detail: utf8
}

micro new_data_restore_error(
    stage: DataRestoreStage,
    contract: DataContractVersion,
    path: DataRestorePath,
    origin: DataOrigin,
    code: utf8,
    detail: utf8
) -> DataRestoreError {
    return DataRestoreError {
        stage: stage,
        contract: contract,
        path: path,
        origin: origin,
        code: code,
        detail: detail
    }
}

# 对象恢复能力：接收数据视图 `Source` 与合同版本，经受检构造交付目标对象；
# 失败返回 DataOutcome 的 Failed 态（携带错误诊断/路径事实），不发布半成品。
# 允许另一模块为第三方类型提供显式恢复器，无需修改原类型，也不要求该类型
# 具有投影能力或默认构造。
trait DataRestorer<Source, Restored> {
    micro restore(self, source: Source, contract: DataContractVersion) -> DataOutcome<Restored>
}

# 恢复结果报告：提交成功才发布对象；批次逐项交付时返回已确认项数量与首个问题
# 索引，整批原子时提交前不对外发布任何成员。
structure DataRestoreReceipt {
    committed: usize
    problem_index: usize
    has_problem: bool
}

micro data_restore_receipt_complete(committed: usize) -> DataRestoreReceipt {
    return DataRestoreReceipt {
        committed: committed,
        problem_index: 0,
        has_problem: false
    }
}