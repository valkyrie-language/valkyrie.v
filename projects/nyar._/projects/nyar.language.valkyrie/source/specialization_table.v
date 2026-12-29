namespace nyar.language.valkyrie;

using nyar.language.valkyrie;

using std.collection::{ArrayList};
using std.types.{Option, Some, None};
using nyar.language.valkyrie.type_table;
using nyar.language.valkyrie.hir.{DeclarationId};

structure ItemInstanceId { index: usize }

structure SpecializationInstanceKey {
    declaration: DeclarationId
    receiver_type: Option<TypeId>
    argument_types: [TypeId]
    evidence: [ValkyrieConstraintEvidence]
}

# The interner owns semantic slots. Only the exported key uses linked MIR slots.
micro transfer_instance_key(mut mapping: TypeRemap, key: SpecializationInstanceKey) -> Option<SpecializationInstanceKey> {
    let mut receiver: Option<TypeId> = None
    match key.receiver_type {
        case Some(id):
            receiver = mapping.transfer_closed(id)
            if receiver.is_none() { return None }
        case None: ()
    }
    let arguments: Option<[TypeId]> = mapping.transfer_closed_arguments(key.argument_types)
    if arguments.is_none() { return None }
    return Some(SpecializationInstanceKey { declaration: key.declaration, receiver_type: receiver,
        argument_types: arguments.unwrap(), evidence: key.evidence })
}

micro same_instance_proof(a: ValkyrieConstraintEvidence, b: ValkyrieConstraintEvidence) -> bool {
    return a.parameter_index == b.parameter_index && a.trait_declaration.value == b.trait_declaration.value
        && a.implementation.module_index == b.implementation.module_index && a.implementation.impl_index == b.implementation.impl_index
}

micro specialization_evidence_equal(a: [ValkyrieConstraintEvidence], b: [ValkyrieConstraintEvidence]) -> bool {
    if a.length() != b.length() {
        return false
    }
    let mut index: usize = 0
    while index < a.length() {
        if !same_instance_proof(a⁅index⁆, b⁅index⁆) { return false }
        index = index + 1
    }
    return true
}

micro specialization_key_hash(key: SpecializationInstanceKey) -> usize {
    let mut hash: usize = 2166136261
    hash = (hash ^ key.declaration.index) * 16777619
    match key.receiver_type {
        case Some(receiver): hash = (hash ^ (receiver.value as usize + 1)) * 16777619
        case None: hash = hash * 16777619
    }
    hash = (hash ^ key.argument_types.length()) * 16777619
    let mut index: usize = 0
    while index < key.argument_types.length() {
        hash = (hash ^ (key.argument_types⁅index⁆.value as usize)) * 16777619
        index = index + 1
    }
    hash = (hash ^ key.evidence.length()) * 16777619
    index = 0
    while index < key.evidence.length() {
        let item: ValkyrieConstraintEvidence = key.evidence⁅index⁆
        hash = (hash ^ (item.parameter_index as usize)) * 16777619
        hash = (hash ^ (item.implementation.module_index as usize)) * 16777619
        hash = (hash ^ (item.implementation.impl_index as usize)) * 16777619
        hash = (hash ^ (item.trait_declaration.value as usize)) * 16777619
        index = index + 1
    }
    return hash
}

structure ValkyrieSpecializationRecord {
    instance: ItemInstanceId
    key: SpecializationInstanceKey
    body: DeclarationId
}

micro same_instance_substitution(a: SpecializationInstanceKey, b: SpecializationInstanceKey) -> bool {
    match a.receiver_type {
        case Some(left):
            match b.receiver_type {
                case Some(right): if left.value != right.value { return false }
                case None: return false
            }
        case None:
            if b.receiver_type.is_some() { return false }
    }
    if a.argument_types.length() != b.argument_types.length() {
        return false
    }
    let mut index: usize = 0
    while index < a.argument_types.length() {
        if a.argument_types⁅index⁆.value != b.argument_types⁅index⁆.value {
            return false
        }
        index = index + 1
    }
    return true
}

micro specialization_key_equal(a: SpecializationInstanceKey, b: SpecializationInstanceKey) -> bool {
    return a.declaration.index == b.declaration.index && same_instance_substitution(a, b)
        && specialization_evidence_equal(a.evidence, b.evidence)
}

# Per-analysis interner. Bucket capacity is storage policy and never limits
# which programs are accepted. The request supplies the work budget.
class SpecializationTable {
    records: ArrayList<ValkyrieSpecializationRecord>
    heads: [i64]
    next: ArrayList<i64>
    reused: usize
    touched_nodes: usize
    map_slots: usize
    limit: usize
}

imply SpecializationTable {
    micro new(limit: usize) -> Self {
        return SpecializationTable { records: ArrayList::new(0), heads: [], next: ArrayList::new(0),
            reused: 0, touched_nodes: 0, map_slots: 0, limit: limit }
    }

    # IDs refer to this analysis snapshot only. Do not probe the interner or
    # resolve additional declarations while reporting an exhausted budget.
    micro trace_limit(self, pending: SpecializationInstanceKey) -> unit {
        valkyrie_stage_trace("valkyrie.stage instance_limit limit={self.limit} allocated={self.records.length()} reused={self.reused}")
        let mut index: usize = 0
        while index < self.records.length() {
            let item: ValkyrieSpecializationRecord = self.records⁅index⁆
            self.trace_key(item.instance.index, item.key)
            index = index + 1
        }
        self.trace_key(index, pending)
    }

    private micro trace_key(self, index: usize, key: SpecializationInstanceKey) -> unit {
        let mut line: utf8 = "valkyrie.stage instance_key index={index} declaration={key.declaration.index}"
        match key.receiver_type {
            case Some(id): line = line ++ " receiver={id.value}"
            case None: ()
        }
        let mut i: usize = 0
        while i < key.argument_types.length() {
            let argument: TypeId = key.argument_types⁅i⁆
            line = line ++ " argument={argument.value}"
            i = i + 1
        }
        i = 0
        while i < key.evidence.length() {
            let proof: ValkyrieConstraintEvidence = key.evidence⁅i⁆
            line = line ++ " proof={proof.parameter_index}:{proof.trait_declaration.value}:{proof.implementation.module_index}:{proof.implementation.impl_index}"
            i = i + 1
        }
        valkyrie_stage_trace(line)
    }

    micro lookup(mut self, key: SpecializationInstanceKey) -> Option<ItemInstanceId> {
        if self.heads.length() == 0 { return None }
        let mut cursor: i64 = self.heads⁅specialization_key_hash(key) % self.heads.length()⁆
        while cursor >= 0 {
            let item: ValkyrieSpecializationRecord = self.records⁅cursor as usize⁆
            if specialization_key_equal(item.key, key) {
                self.reused = self.reused + 1
                return Some(item.instance)
            }
            cursor = self.next⁅cursor as usize⁆
        }
        return None
    }

    micro grow(mut self) -> unit {
        let capacity: usize = (self.records.length() + 1) * 2
        let mut heads: ArrayList<i64> = ArrayList::new(capacity)
        while heads.length() < capacity { heads.push(-1) }
        let mut i: usize = 0
        while i < self.records.length() {
            let slot: usize = specialization_key_hash(self.records⁅i⁆.key) % capacity
            self.next⁅i⁆ = heads⁅slot⁆
            heads⁅slot⁆ = i as i64
            i = i + 1
        }
        self.heads = heads.to_array()
    }

    micro intern(mut self, key: SpecializationInstanceKey, body: DeclarationId) -> ItemInstanceId {
        if self.records.length() == self.heads.length() { self.grow() }
        let slot: usize = specialization_key_hash(key) % self.heads.length()
        let id: ItemInstanceId = ItemInstanceId { index: self.records.length() }
        self.records.push(ValkyrieSpecializationRecord { instance: id, key: key, body: body })
        self.next.push(self.heads⁅slot⁆)
        self.heads⁅slot⁆ = id.index as i64
        return id
    }
}
