namespace nyar.language.valkyrie;

using nyar.language.valkyrie;
using nyar.language.valkyrie.hir.{DeclarationId};
using nyar.language.valkyrie.mir.{MirModule};
using nyar.language.valkyrie.type_table.{TypeTable, type_table_is_closed};
using std.collection.{HashMap};
using std.types.{Option, Some, None};

# Materialized callables and source declarations have different identities.
# An ambiguous body cannot be treated as an ordinary non-generic declaration.
structure CallableInstances {
    types: Option<TypeTable>
    records: [ValkyrieSpecializationRecord]
    bodies: HashMap<usize, Option<ItemInstanceId>>
}

private micro closed_substitution(table: TypeTable, key: SpecializationInstanceKey) -> bool {
    if key.receiver_type.is_some() && !type_table_is_closed(table, key.receiver_type.unwrap()) { return false }
    let mut i: usize = 0
    while i < key.argument_types.length() {
        if !type_table_is_closed(table, key.argument_types⁅i⁆) { return false }
        i = i + 1
    }
    return true
}

micro index_callable_instances(records: [ValkyrieSpecializationRecord], modules: [MirModule]) -> CallableInstances {
    let mut bodies: HashMap<usize, Option<ItemInstanceId>> = HashMap::new(records.length())
    let mut i: usize = 0
    while i < records.length() {
        let item: ValkyrieSpecializationRecord = records⁅i⁆
        if item.instance.index != i || bodies.get(item.body.index).is_some() {
            bodies.insert(item.body.index, None)
        } else { bodies.insert(item.body.index, Some(item.instance)) }
        i = i + 1
    }
    let types: Option<TypeTable> = if modules.length() == 0 { None } else { Some(modules⁅0⁆.type_table) }
    return CallableInstances { records: records, bodies: bodies, types: types }
}

imply CallableInstances {
    micro identifies(self, body: DeclarationId, id: ItemInstanceId) -> bool {
        match self.bodies.get(body.index) {
            case None: return false
            case Some(entry): return entry.is_some() && entry.unwrap().index == id.index
        }
    }

    micro supports_provider(self, candidate: ValkyrieProviderCandidate) -> bool {
        match candidate.instances {
            case None:
                return self.bodies.get(candidate.contract_id.index).is_none()
                    && self.bodies.get(candidate.implementation_id.index).is_none()
            case Some(pair):
                if !self.identifies(candidate.contract_id, pair.contract)
                    || !self.identifies(candidate.implementation_id, pair.implementation) { return false }
                let contract: SpecializationInstanceKey = self.records⁅pair.contract.index⁆.key
                let provider: SpecializationInstanceKey = self.records⁅pair.implementation.index⁆.key
                if contract.declaration.index == provider.declaration.index || !same_instance_substitution(contract, provider) { return false }
                # Both keys now have the same receiver and arguments. Validate that
                # substitution only for a reachable candidate with matching conditions.
                if self.types.is_none() || !closed_substitution(self.types.unwrap(), contract) { return false }
                # The provider may require a reordered subset of the contract proofs.
                let mut i: usize = 0
                while i < provider.evidence.length() {
                    let proof: ValkyrieConstraintEvidence = provider.evidence⁅i⁆
                    if proof.parameter_index < 0 || proof.parameter_index as usize >= provider.argument_types.length() { return false }
                    let mut j: usize = 0
                    while j < contract.evidence.length() && !same_instance_proof(proof, contract.evidence⁅j⁆) { j = j + 1 }
                    if j == contract.evidence.length() { return false }
                    i = i + 1
                }
                return true
        }
    }
}
