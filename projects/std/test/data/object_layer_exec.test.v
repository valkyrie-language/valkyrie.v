namespace std.data.test;

using std.primitive;
using std.data;

structure TestAdvanceSession {
    side_effects: usize
    finished: bool
    cancelled: bool
}

imply TestAdvanceSession: DataAdvanceSession<usize> {
    micro advance(mut self, input: usize, output_capacity: usize, budget: usize) -> DataOutcome<DataAdvanceReport> {
        if self.cancelled {
            return Fine { value: new_data_advance_report(0, 0, 0, None, false, true) }
        }
        if self.finished {
            return Fine { value: new_data_advance_report(0, 0, 0, None, true, false) }
        }
        if output_capacity == 0 {
            return Fine { value: new_data_advance_report(0, 0, 0, OutputSpace, false, false) }
        }
        if budget == 0 {
            return Fine { value: new_data_advance_report(0, 0, 0, Event, false, false) }
        }
        self.side_effects = self.side_effects + 1
        self.finished = true
        return Fine { value: new_data_advance_report(1, 1, 1, None, true, false) }
    }
}

[test]
micro local_scope_identity_and_versioned_contract_compatibility() -> bool {
    let scope = new_data_local_scope(1, "orders")
    let scope_same_owner = new_data_local_scope(1, "renamed")
    let scope_other = new_data_local_scope(2, "orders")
    if !data_local_scope_equal(scope, scope_same_owner) {
        return false
    }
    if data_local_scope_equal(scope, scope_other) {
        return false
    }
    let handle = new_data_local_handle(scope, 7)
    let handle_same = new_data_local_handle(scope_same_owner, 7)
    let handle_other_scope = new_data_local_handle(scope_other, 7)
    let handle_other_index = new_data_local_handle(scope, 8)
    if !data_local_handle_equal(handle, handle_same) {
        return false
    }
    if data_local_handle_equal(handle, handle_other_scope) {
        return false
    }
    if data_local_handle_equal(handle, handle_other_index) {
        return false
    }

    let identity = new_data_stable_identity(10, 100, "Order")
    let identity_alias = new_data_stable_identity(10, 100, "RenamedOrder")
    let identity_other_authority = new_data_stable_identity(11, 100, "Order")
    if !data_stable_identity_equal(identity, identity_alias) {
        return false
    }
    if data_stable_identity_equal(identity, identity_other_authority) {
        return false
    }

    let v1 = new_data_contract_version(identity, 1)
    let v1_alias = new_data_contract_version(identity_alias, 1)
    let v2 = new_data_contract_version(identity, 2)
    let v3 = new_data_contract_version(identity, 3)
    let v4 = new_data_contract_version(identity, 4)
    let foreign_v1 = new_data_contract_version(identity_other_authority, 1)
    if !data_contract_version_equal(v1, v1_alias) {
        return false
    }
    if data_contract_version_equal(v1, v2) {
        return false
    }
    if data_contract_version_equal(v1, foreign_v1) {
        return false
    }

    let exact_policy = DataVersionReadPolicy { allow_exact: true, allow_migration: false, allow_extensions: false, max_migration_steps: 0 }
    let migration_policy = DataVersionReadPolicy { allow_exact: false, allow_migration: true, allow_extensions: false, max_migration_steps: 2 }
    let extension_policy = DataVersionReadPolicy { allow_exact: false, allow_migration: false, allow_extensions: true, max_migration_steps: 0 }
    let no_policy = DataVersionReadPolicy { allow_exact: false, allow_migration: false, allow_extensions: false, max_migration_steps: 0 }
    let no_budget_migration = DataVersionReadPolicy { allow_exact: false, allow_migration: true, allow_extensions: false, max_migration_steps: 0 }

    match data_contract_version_match(v1, v1_alias, exact_policy) {
        case Exact: ()
        case _: return false
    }
    match data_contract_version_match(v1, v1, no_policy) {
        case Incompatible: ()
        case _: return false
    }
    match data_contract_version_match(v1, v2, migration_policy) {
        case ReadableWithMigration: ()
        case _: return false
    }
    match data_contract_version_match(v1, v2, no_policy) {
        case Incompatible: ()
        case _: return false
    }
    match data_contract_version_match(v1, v2, no_budget_migration) {
        case Incompatible: ()
        case _: return false
    }
    match data_contract_version_match(v2, v1, extension_policy) {
        case ReadableWithExtensions: ()
        case _: return false
    }
    match data_contract_version_match(v2, v1, exact_policy) {
        case Incompatible: ()
        case _: return false
    }
    match data_contract_version_match(foreign_v1, v1, exact_policy) {
        case Incompatible: ()
        case _: return false
    }

    let step12 = DataMigrationStep { from: v1, to: v2, mapper: 1 }
    let step23 = DataMigrationStep { from: v2, to: v3, mapper: 2 }
    let step34 = DataMigrationStep { from: v3, to: v4, mapper: 3 }
    let back21 = DataMigrationStep { from: v2, to: v1, mapper: 4 }
    let back31 = DataMigrationStep { from: v3, to: v1, mapper: 5 }
    let self_loop = DataMigrationStep { from: v1, to: v1, mapper: 6 }
    let chain: [DataMigrationStep] = [step12, step23]
    if !data_migration_chain_is_bounded(chain, 2) {
        return false
    }
    if data_migration_chain_is_bounded(chain, 1) {
        return false
    }
    let empty_chain: [DataMigrationStep] = []
    if data_migration_chain_is_bounded(empty_chain, 2) {
        return false
    }
    let gap_chain: [DataMigrationStep] = [step12, step34]
    if data_migration_chain_is_bounded(gap_chain, 2) {
        return false
    }
    let self_chain: [DataMigrationStep] = [self_loop]
    if data_migration_chain_is_bounded(self_chain, 1) {
        return false
    }
    let back_chain: [DataMigrationStep] = [step12, back21]
    if data_migration_chain_is_bounded(back_chain, 2) {
        return false
    }
    let cycle_chain: [DataMigrationStep] = [step12, step23, back31]
    if data_migration_chain_is_bounded(cycle_chain, 3) {
        return false
    }

    let ambiguous: [DataBindingCandidate] = [
        DataBindingCandidate { mapper: 1, priority: 5 },
        DataBindingCandidate { mapper: 2, priority: 5 }
    ]
    if !data_binding_has_ambiguity(ambiguous) {
        return false
    }
    let clear: [DataBindingCandidate] = [
        DataBindingCandidate { mapper: 1, priority: 5 },
        DataBindingCandidate { mapper: 2, priority: 3 }
    ]
    if data_binding_has_ambiguity(clear) {
        return false
    }
    let no_candidates: [DataBindingCandidate] = []
    if data_binding_has_ambiguity(no_candidates) {
        return false
    }
    return true
}

[test]
micro field_set_subset_and_projection_binding_identity() -> bool {
    let scope = new_data_local_scope(1, "projection")
    let foreign_scope = new_data_local_scope(2, "projection")
    let field_a = new_data_local_handle(scope, 1)
    let field_b = new_data_local_handle(scope, 2)
    let field_c = new_data_local_handle(scope, 3)
    let foreign_a = new_data_local_handle(foreign_scope, 1)

    let allowed_fields: [DataLocalHandle] = [field_a, field_b]
    let allowed = DataFieldSet { fields: allowed_fields }
    let request_fields: [DataLocalHandle] = [field_b, field_a]
    let requested = DataFieldSet { fields: request_fields }

    if !data_field_set_contains(allowed, field_a) {
        return false
    }
    if data_field_set_contains(allowed, field_c) {
        return false
    }
    if data_field_set_contains(allowed, foreign_a) {
        return false
    }
    if !data_field_set_is_subset(requested, allowed) {
        return false
    }
    let leak_fields: [DataLocalHandle] = [field_a, foreign_a]
    let leak_request = DataFieldSet { fields: leak_fields }
    if data_field_set_is_subset(leak_request, allowed) {
        return false
    }
    let missing_fields: [DataLocalHandle] = [field_a, field_c]
    let missing_request = DataFieldSet { fields: missing_fields }
    if data_field_set_is_subset(missing_request, allowed) {
        return false
    }
    let empty_fields: [DataLocalHandle] = []
    let empty_request = DataFieldSet { fields: empty_fields }
    if !data_field_set_is_subset(empty_request, allowed) {
        return false
    }

    let purpose = new_data_stable_identity(20, 200, "read")
    let contract = new_data_stable_identity(20, 201, "record")
    let source = new_data_contract_version(contract, 1)
    let target = new_data_contract_version(contract, 2)
    let binding = new_data_mapping_binding(purpose, Projection, source, target, 7, 0)
    let request = new_data_projection_request(binding)
    match request.binding.direction {
        case Projection: ()
        case _: return false
    }
    if !data_stable_identity_equal(request.binding.purpose, purpose) {
        return false
    }
    if !data_contract_version_equal(request.binding.source_contract, source) {
        return false
    }
    if !data_contract_version_equal(request.binding.target_contract, target) {
        return false
    }
    if request.binding.mapper != 7 || request.binding.config != 0 {
        return false
    }
    return true
}

[test]
micro field_facts_presence_validity_and_update_axes() -> bool {
    if !data_field_observation_is_observed(Observed) {
        return false
    }
    if data_field_observation_is_observed(NotRequested) || data_field_observation_is_observed(Pending) {
        return false
    }
    if data_field_occurrence_is_proven(Undetermined) {
        return false
    }
    if !data_field_occurrence_is_proven(Absent) || !data_field_occurrence_is_proven(Once) || !data_field_occurrence_is_proven(Multiple) {
        return false
    }
    if !data_field_validity_is_usable(Valid) {
        return false
    }
    if data_field_validity_is_usable(Undecodable) || data_field_validity_is_usable(Truncated) || data_field_validity_is_usable(ShadowedByNull) {
        return false
    }
    if !data_update_intent_is_noop(Keep) {
        return false
    }
    if data_update_intent_is_noop(Clear) || data_update_intent_is_noop(Assign) || data_update_intent_is_noop(Merge) {
        return false
    }

    let good = new_data_field_facts(Observed, Absent, 0, Valid, DefaultAllowed, Keep)
    if !data_field_facts_can_default(good) {
        return false
    }
    let not_requested = new_data_field_facts(NotRequested, Absent, 0, Valid, DefaultAllowed, Keep)
    let pending = new_data_field_facts(Pending, Absent, 0, Valid, DefaultAllowed, Keep)
    let once = new_data_field_facts(Observed, Once, 1, Valid, DefaultAllowed, Keep)
    let multiple = new_data_field_facts(Observed, Multiple, 2, Valid, DefaultAllowed, Keep)
    let undetermined = new_data_field_facts(Observed, Undetermined, 0, Valid, DefaultAllowed, Keep)
    let undecodable = new_data_field_facts(Observed, Absent, 0, Undecodable, DefaultAllowed, Keep)
    let truncated = new_data_field_facts(Observed, Absent, 0, Truncated, DefaultAllowed, Keep)
    let shadowed = new_data_field_facts(Observed, Absent, 0, ShadowedByNull, DefaultAllowed, Keep)
    let optional = new_data_field_facts(Observed, Absent, 0, Valid, Optional, Keep)
    let required = new_data_field_facts(Observed, Absent, 0, Valid, Required, Keep)
    let conflict = new_data_field_facts(Observed, Absent, 0, Valid, Conflict, Keep)
    let merged = new_data_field_facts(Observed, Absent, 0, Valid, Merged, Keep)
    if data_field_facts_can_default(not_requested) || data_field_facts_can_default(pending) {
        return false
    }
    if data_field_facts_can_default(once) || data_field_facts_can_default(multiple) || data_field_facts_can_default(undetermined) {
        return false
    }
    if data_field_facts_can_default(undecodable) || data_field_facts_can_default(truncated) || data_field_facts_can_default(shadowed) {
        return false
    }
    if data_field_facts_can_default(optional) || data_field_facts_can_default(required) || data_field_facts_can_default(conflict) || data_field_facts_can_default(merged) {
        return false
    }
    return true
}

[test]
micro data_advance_backpressure_budget_and_cancellation() -> bool {
    let mut session = TestAdvanceSession { side_effects: 0, finished: false, cancelled: false }
    let blocked = session.advance(7, 0, 1)
    match blocked {
        case Fine(report):
            if report.accepted_input != 0 || report.produced_items != 0 {
                return false
            }
            match report.waiting {
                case OutputSpace: ()
                case _: return false
            }
        case _: return false
    }
    if session.side_effects != 0 {
        return false
    }
    let no_budget = session.advance(7, 1, 0)
    match no_budget {
        case Fine(report):
            if report.accepted_input != 0 || report.produced_items != 0 {
                return false
            }
            match report.waiting {
                case Event: ()
                case _: return false
            }
        case _: return false
    }
    if session.side_effects != 0 {
        return false
    }
    let resumed = session.advance(7, 1, 1)
    match resumed {
        case Fine(report):
            if report.accepted_input != 1 || report.observed_work != 1 || report.produced_items != 1 {
                return false
            }
            if !report.finished || report.cancelled {
                return false
            }
            match report.waiting {
                case None: ()
                case _: return false
            }
        case _: return false
    }
    if session.side_effects != 1 {
        return false
    }
    let repeated = session.advance(7, 1, 1)
    match repeated {
        case Fine(report):
            if report.accepted_input != 0 || report.produced_items != 0 {
                return false
            }
            if !report.finished {
                return false
            }
        case _: return false
    }
    if session.side_effects != 1 {
        return false
    }

    let mut cancelled_session = TestAdvanceSession { side_effects: 0, finished: false, cancelled: true }
    let cancelled = cancelled_session.advance(9, 1, 1)
    match cancelled {
        case Fine(report):
            if report.accepted_input != 0 || report.produced_items != 0 {
                return false
            }
            if !report.cancelled || report.finished {
                return false
            }
        case _: return false
    }
    if cancelled_session.side_effects != 0 {
        return false
    }
    if !data_wait_kind_is_none(None) {
        return false
    }
    if data_wait_kind_is_none(Input) || data_wait_kind_is_none(OutputSpace) || data_wait_kind_is_none(Event) {
        return false
    }
    return true
}

micro test_restore_error() -> DataRestoreError {
    let purpose = new_data_stable_identity(30, 300, "restore")
    let contract = new_data_stable_identity(30, 301, "record")
    let version = new_data_contract_version(contract, 1)
    let binding = new_data_mapping_binding(purpose, Restore, version, version, 11, 0)
    let related_paths: [DataRestorePath] = []
    let locations: [DataErrorLocation] = []
    return new_data_restore_error(
        Restore,
        binding,
        ReadFields,
        data_restore_path_root(),
        related_paths,
        locations,
        DuplicateConflict,
        "duplicate key in memory record"
    )
}

[test]
micro batch_receipt_prefix_atomic_and_per_item_identity() -> bool {
    let prefix_receipt = data_batch_receipt_prefix(2, Truncated, 3)
    match prefix_receipt.delivery {
        case PrefixOnly: ()
        case _: return false
    }
    match prefix_receipt.terminal {
        case Truncated: ()
        case _: return false
    }
    if prefix_receipt.prefix_count != 2 || prefix_receipt.terminal_index != 3 {
        return false
    }
    if prefix_receipt.committed.length() != 2 || prefix_receipt.problems.length() != 0 {
        return false
    }
    if prefix_receipt.committed⁅0⁆.index != 0 || prefix_receipt.committed⁅1⁆.index != 1 {
        return false
    }
    if prefix_receipt.committed⁅0⁆.has_identity || prefix_receipt.committed⁅1⁆.has_identity {
        return false
    }

    let error = test_restore_error()
    if error.locations.length != 0 || error.related_paths.length != 0 {
        return false
    }
    match error.failure {
        case DuplicateConflict: ()
        case _: return false
    }
    let atomic_receipt = data_batch_receipt_atomic_failed(1, error)
    match atomic_receipt.delivery {
        case Atomic: ()
        case _: return false
    }
    match atomic_receipt.terminal {
        case Failed: ()
        case _: return false
    }
    if atomic_receipt.committed.length != 0 {
        return false
    }
    if atomic_receipt.prefix_count != 0 || atomic_receipt.terminal_index != 1 {
        return false
    }
    if atomic_receipt.problems.length != 1 {
        return false
    }
    if atomic_receipt.problems⁅0⁆.index != 1 {
        return false
    }
    if atomic_receipt.problems⁅0⁆.error.locations.length != 0 {
        return false
    }

    let committed_02: [DataCommittedItem] = [
        DataCommittedItem { index: 0, has_identity: true, identity: 50 },
        DataCommittedItem { index: 2, has_identity: false, identity: 0 }
    ]
    let committed_03: [DataCommittedItem] = [
        DataCommittedItem { index: 0, has_identity: true, identity: 50 },
        DataCommittedItem { index: 3, has_identity: false, identity: 0 }
    ]
    let no_problems: [DataItemProblem] = []
    let receipt_02 = data_batch_receipt_per_item(committed_02, no_problems, PerItem, Complete, 2)
    let receipt_03 = data_batch_receipt_per_item(committed_03, no_problems, PerItem, Complete, 2)
    match receipt_02.delivery {
        case PerItem: ()
        case _: return false
    }
    if receipt_02.committed.length() != 2 || receipt_02.prefix_count != 0 {
        return false
    }
    if receipt_02.committed⁅0⁆.index != 0 || receipt_02.committed⁅1⁆.index != 2 {
        return false
    }
    if !receipt_02.committed⁅0⁆.has_identity || receipt_02.committed⁅0⁆.identity != 50 {
        return false
    }
    if receipt_03.committed⁅1⁆.index != 3 {
        return false
    }
    if receipt_02.committed⁅1⁆.index == receipt_03.committed⁅1⁆.index {
        return false
    }
    return true
}