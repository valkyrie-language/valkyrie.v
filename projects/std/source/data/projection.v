namespace std.data;

using std.primitive.{usize};

using std.text.{utf8};

# ── 对象投影（Project）与交换合同身份 ──────────────────────────────
#
# Project 与 Restore 是两个独立方向。本文件只声明与具体格式无关的合同身份、
# 版本、投影用途、字段呈现与投影能力，不引入具体格式、统一值树、全局注册表、
# 类型名字符串派发或按字段形状猜测。对象所属模块或外置适配模块实现
# `DataProjector<Projected>`；`Projected` 可以是记录、只读字段视图，也可以是
# 目标写入端的令牌，不要求建立中间对象。
#
# 映射策略跟随对象或适配器，不进入 std 核心；需要动态反射、派生或模式工具
# 的独立消费者自行按需引入。

# 合同身份由来源内序号标识，`label` 只用于展示，不参与身份比较；禁止用展示名
# 或类型名代替身份。
structure DataContractIdentity {
    serial: usize
    label: utf8
}

micro new_data_contract_identity(serial: usize, label: utf8) -> DataContractIdentity {
    return DataContractIdentity {
        serial: serial,
        label: label
    }
}

micro data_contract_identity_equal(left: DataContractIdentity, right: DataContractIdentity) -> bool {
    return left.serial == right.serial
}

# 需要的版本时声明合同身份与版本；简单标量或临时内部映射可不生成合同 ID。
structure DataContractVersion {
    identity: DataContractIdentity
    version: usize
}

micro new_data_contract_version(identity: DataContractIdentity, version: usize) -> DataContractVersion {
    return DataContractVersion {
        identity: identity,
        version: version
    }
}

# 版本支持按合同身份与版本同时判定；不支持时调用方必须拒绝，不得触发默认值填充。
micro data_contract_version_supported(declared: DataContractVersion, requested: DataContractVersion) -> bool {
    if !data_contract_identity_equal(declared.identity, requested.identity) {
        return false
    }
    return declared.version == requested.version
}

# 投影用途与目标合同显式选择；无歧义的唯一默认项可由对象合同省略，有歧义必须
# 明确选择。选择由显式参数完成，不查全局表。
structure DataProjectionRequest {
    contract: DataContractVersion
    purpose: utf8
}

micro new_data_projection_request(contract: DataContractVersion, purpose: utf8) -> DataProjectionRequest {
    return DataProjectionRequest {
        contract: contract,
        purpose: purpose
    }
}

# 字段在合同中的呈现状态：存在、显式 null、空集合、零值、合法缺席、本次未请求
# 读取、应有未得（缺失）与损坏各自可辨。默认值只在声明允许时生效；版本不支持、
# 损坏或越界不得触发缺省。
enums DataFieldPresence {
    Present
    ExplicitNull
    EmptyCollection
    ZeroValue
    Absent
    Unrequested
    Missing
    Damaged
}

micro data_field_presence_has_value(presence: DataFieldPresence) -> bool {
    match presence {
        case Present:
            return true
        case ExplicitNull:
            return true
        case EmptyCollection:
            return true
        case ZeroValue:
            return true
        case Absent:
            return false
        case Unrequested:
            return false
        case Missing:
            return false
        case Damaged:
            return false
    }
}

# 对象投影能力：接收稳定对象/读视图（实现者自身）与显式请求，交付投影产物。
# 同一对象可有多个实现模块（公开、持久化、管理、搜索、日志、网络消息、表格列），
# 每个用途独立；只实现本能力即可单独使用，不要求同时实现恢复。
trait DataProjector<Projected> {
    micro project(self, request: DataProjectionRequest) -> DataOutcome<Projected>
}