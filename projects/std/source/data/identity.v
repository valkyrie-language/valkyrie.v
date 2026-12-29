namespace std.data;

using std.primitive.{usize};

using std.text.{utf8};

# ── 身份三义：本地句柄、交换合同、绑定选择 ──────────────────────────
#
# 1. 本地句柄：只在所属表、会话或封闭静态作用域内有效。两个表各自分配编号 7
#    不是同一合同；判等必须证明同一作用域（scope.owner 相同）。
# 2. 交换合同：独立参与方约定的稳定身份。authority 是受信任的解析域标识，
#    number 是该域内永不复用的合同号；外部重载由调用方按受信任集合解析回同一
#    (authority, number)，禁止按运行时类名、展示名或字符串自动派发。
# 3. 绑定选择：一次映射的用途、方向、源/目标合同、所选映射及影响结果的配置。
#    目的也是稳定身份（authority+number），不用裸展示字符串做规则。
# 标签（label）只展示，不参与任何身份比较；简单/临时映射不强制申请交换 ID。

structure DataLocalScope {
    owner: usize
    label: utf8
}

micro new_data_local_scope(owner: usize, label: utf8) -> DataLocalScope {
    return DataLocalScope {
        owner: owner,
        label: label
    }
}

structure DataLocalHandle {
    scope: DataLocalScope
    index: usize
}

micro new_data_local_handle(scope: DataLocalScope, index: usize) -> DataLocalHandle {
    return DataLocalHandle {
        scope: scope,
        index: index
    }
}

micro data_local_scope_equal(left: DataLocalScope, right: DataLocalScope) -> bool {
    return left.owner == right.owner
}

# 跨作用域的编号即使相同也不相等，不冲突；只有同一作用域内同号才是同一句柄。
micro data_local_handle_equal(left: DataLocalHandle, right: DataLocalHandle) -> bool {
    if !data_local_scope_equal(left.scope, right.scope) {
        return false
    }
    return left.index == right.index
}

structure DataStableIdentity {
    authority: usize
    number: usize
    label: utf8
}

micro new_data_stable_identity(authority: usize, number: usize, label: utf8) -> DataStableIdentity {
    return DataStableIdentity {
        authority: authority,
        number: number,
        label: label
    }
}

micro data_stable_identity_equal(left: DataStableIdentity, right: DataStableIdentity) -> bool {
    return left.authority == right.authority && left.number == right.number
}

# 交换合同身份 + 版本；不同 authority 的同号合同绝不相等。
structure DataContractVersion {
    contract: DataStableIdentity
    version: usize
}

micro new_data_contract_version(contract: DataStableIdentity, version: usize) -> DataContractVersion {
    return DataContractVersion {
        contract: contract,
        version: version
    }
}

micro data_contract_version_equal(left: DataContractVersion, right: DataContractVersion) -> bool {
    if !data_stable_identity_equal(left.contract, right.contract) {
        return false
    }
    return left.version == right.version
}

# 迁移步骤：一声明的有向边；链由调用方显式列出并核验无环与上限。
structure DataMigrationStep {
    from: DataContractVersion
    to: DataContractVersion
    mapper: usize
}

enums DataMappingDirection {
    Projection
    Restore
}

# 绑定选择的全部输入；同优先级候选存在时必须拒绝，不得试运行多个带效果
# 构造器。mapper/config 为声明实现身份；config=0 表示无额外配置。
structure DataMappingBinding {
    purpose: DataStableIdentity
    direction: DataMappingDirection
    source_contract: DataContractVersion
    target_contract: DataContractVersion
    mapper: usize
    config: usize
}

micro new_data_mapping_binding(
    purpose: DataStableIdentity,
    direction: DataMappingDirection,
    source_contract: DataContractVersion,
    target_contract: DataContractVersion,
    mapper: usize,
    config: usize
) -> DataMappingBinding {
    return DataMappingBinding {
        purpose: purpose,
        direction: direction,
        source_contract: source_contract,
        target_contract: target_contract,
        mapper: mapper,
        config: config
    }
}

structure DataBindingCandidate {
    mapper: usize
    priority: usize
}

# 投影可见字段集合：只接受已声明允许集合内的字段本地句柄；请求集合只能是
# 允许集合的子集，嵌套/复用分支不能借父投影扩大私有字段可见性。
structure DataFieldSet {
    fields: [DataLocalHandle]
}

micro data_field_set_contains(set: DataFieldSet, candidate: DataLocalHandle) -> bool {
    let mut i: usize = 0
    while i < set.fields.length {
        if data_local_handle_equal(set.fields⁅i⁆, candidate) {
            return true
        }
        i = i + 1
    }
    return false
}

micro data_field_set_is_subset(requested: DataFieldSet, allowed: DataFieldSet) -> bool {
    let mut i: usize = 0
    while i < requested.fields.length {
        if !data_field_set_contains(allowed, requested.fields⁅i⁆) {
            return false
        }
        i = i + 1
    }
    return true
}

# 同优先级出现多个候选即歧义；无候选也拒绝（由调用方把 0 候选判为未绑定）。
micro data_binding_has_ambiguity(candidates: [DataBindingCandidate]) -> bool {
    if candidates.length == 0 {
        return false
    }
    let mut best: usize = candidates⁅0⁆.priority
    let mut i: usize = 1
    while i < candidates.length {
        if candidates⁅i⁆.priority > best {
            best = candidates⁅i⁆.priority
        }
        i = i + 1
    }
    let mut top_count: usize = 0
    let mut j: usize = 0
    while j < candidates.length {
        if candidates⁅j⁆.priority == best {
            top_count = top_count + 1
        }
        j = j + 1
    }
    return top_count > 1
}

# 版本匹配策略：分别声明是否接受精确、旧写方→新读方迁移、新写方→旧读方
# 扩展容忍；不提供“版本号相等就算同合同”的捷径。
structure DataVersionReadPolicy {
    allow_exact: bool
    allow_migration: bool
    allow_extensions: bool
    max_migration_steps: usize
}

enums DataVersionMatch {
    Exact
    ReadableWithMigration
    ReadableWithExtensions
    Incompatible
}

# 有方向匹配：writer 是数据实际写方合同版本，reader 是读方要求的合同版本。
# 合同身份不同直接 Incompatible；不推断迁移传递性，不把可读当可回写。
micro data_contract_version_match(writer: DataContractVersion, reader_request: DataContractVersion, policy: DataVersionReadPolicy) -> DataVersionMatch {
    if !data_stable_identity_equal(writer.contract, reader_request.contract) {
        return Incompatible
    }
    if writer.version == reader_request.version {
        if policy.allow_exact {
            return Exact
        }
        return Incompatible
    }
    if writer.version < reader_request.version {
        if policy.allow_migration && policy.max_migration_steps > 0 {
            return ReadableWithMigration
        }
        return Incompatible
    }
    if writer.version > reader_request.version {
        if policy.allow_extensions {
            return ReadableWithExtensions
        }
        return Incompatible
    }
    return Incompatible
}

# 迁移链：从首步起连续、无环、长度不超过上限，才可作为有界迁移声明。
# 不自证明业务兼容；调用方仍须按实际写入内容核验。
micro data_migration_chain_is_bounded(steps: [DataMigrationStep], limit: usize) -> bool {
    if steps.length == 0 || steps.length > limit {
        return false
    }
    let mut i: usize = 0
    while i < steps.length {
        if data_contract_version_equal(steps⁅i⁆.from, steps⁅i⁆.to) {
            return false
        }
        let mut j: usize = i + 1
        while j < steps.length {
            if !data_contract_version_equal(steps⁅i⁆.to, steps⁅j⁆.from) {
                return false
            }
            if data_contract_version_equal(steps⁅j⁆.to, steps⁅i⁆.from) {
                return false
            }
            j = j + 1
        }
        i = i + 1
    }
    return true
}