namespace std.data;

using std.primitive.{usize};

# ── 字段事实分轴（不冻结一个互斥万能枚举）────────────────────────────
#
# 观察、出现、有效性、对象要求与更新意图分别表达；实际值种类（null、0、
# 负零、false、空集合等）属于具体值域，不放进本层。只保留有证据的事实：
# 未扫完的流不能证明缺席；来源已折叠“未发送”和“显式零”时必须携带出现位/
# 更新掩码或拒绝依赖该区分的补丁；不跳过格式/安全/完整性验证。

enums DataFieldObservation {
    NotRequested
    Pending
    Observed
}

enums DataFieldOccurrence {
    Undetermined
    Absent
    Once
    Multiple
}

enums DataFieldValidity {
    Valid
    Undecodable
    Truncated
    ShadowedByNull
}

enums DataFieldRequirement {
    Optional
    Required
    DefaultAllowed
    Conflict
    Merged
}

# 更新意图只用于补丁/更新合同；普通恢复不得隐式带更新效果。
enums DataUpdateIntent {
    Keep
    Clear
    Assign
    Merge
}

# 字段事实快照：各轴分别保存，不强制每个字段常驻此结构；可单独查询各轴。
structure DataFieldFacts {
    observation: DataFieldObservation
    occurrence: DataFieldOccurrence
    occurrence_count: usize
    validity: DataFieldValidity
    requirement: DataFieldRequirement
    update_intent: DataUpdateIntent
}

micro new_data_field_facts(
    observation: DataFieldObservation,
    occurrence: DataFieldOccurrence,
    occurrence_count: usize,
    validity: DataFieldValidity,
    requirement: DataFieldRequirement,
    update_intent: DataUpdateIntent
) -> DataFieldFacts {
    return DataFieldFacts {
        observation: observation,
        occurrence: occurrence,
        occurrence_count: occurrence_count,
        validity: validity,
        requirement: requirement,
        update_intent: update_intent
    }
}

micro data_field_observation_is_observed(observation: DataFieldObservation) -> bool {
    match observation {
        case Observed: return true
        case NotRequested: return false
        case Pending: return false
    }
}

# 只有已观察到 Once/Multiple 才证明出现；流未闭合（Undetermined）不能宣称缺席。
micro data_field_occurrence_is_proven(occurrence: DataFieldOccurrence) -> bool {
    match occurrence {
        case Once: return true
        case Multiple: return true
        case Absent: return true
        case Undetermined: return false
    }
}

micro data_field_validity_is_usable(validity: DataFieldValidity) -> bool {
    match validity {
        case Valid: return true
        case Undecodable: return false
        case Truncated: return false
        case ShadowedByNull: return false
    }
}

# 默认值仅在“已观察、已证实缺席、有效、合同允许缺省”同时成立时可用。
micro data_field_facts_can_default(facts: DataFieldFacts) -> bool {
    if !data_field_observation_is_observed(facts.observation) {
        return false
    }
    match facts.occurrence {
        case Absent: ()
        case _: return false
    }
    if !data_field_validity_is_usable(facts.validity) {
        return false
    }
    match facts.requirement {
        case DefaultAllowed: return true
        case _: return false
    }
}

micro data_update_intent_is_noop(intent: DataUpdateIntent) -> bool {
    match intent {
        case Keep: return true
        case Clear: return false
        case Assign: return false
        case Merge: return false
    }
}