namespace nyar.language.valkyrie;

using nyar.language.valkyrie;
using nyar.language.valkyrie.type_table;
using std.collection::{ArrayList};
using std.types.{Option, Some, None};
using std.data.text.valkyrie;

# The analysis type table owns these patterns. Inference slots and implementation
# evidence are local to the call, never part of a declaration's signature.
structure OpenSignature {
    parameters: [TypeId]
    result: TypeId
}

private micro reusable_pattern(table: TypeTable, id: TypeId, binder: u32) -> bool {
    let record: TypeRecord = table.records⁅id.value as usize⁆
    match record.kind {
        case Unknown | Error | AssociatedProjection: return false
        case Parameter: return type_binder_kind_equal(record.binder_kind, FunctionDeclaration) && record.binder_id == binder
        else: ()
    }
    let mut i: usize = 0
    while i < record.child_ids.length() {
        if !reusable_pattern(table, TypeId { value: record.child_ids⁅i⁆ }, binder) { return false }
        i = i + 1
    }
    return true
}

micro valkyrie_empty_type_slots(count: usize) -> [Option<TypeId>] {
    let mut slots: ArrayList<Option<TypeId>> = ArrayList::new(count)
    while slots.length() < count { slots.push(None) }
    return slots.to_array()
}

micro valkyrie_no_candidate() -> ValkyrieCandidateMatch {
    let empty: utf8 = ""
    return ValkyrieCandidateMatch { ok: false, proofs: [], return_type: empty, arguments: [], result_identity: None, owner_identity: None }
}

imply ValkyrieAnalyzer {
    micro candidate_signature(mut self, symbol: ValkyrieFunctionSymbol, inherited: Option<ValkyrieDefaultCandidate>) -> OpenSignature {
        let key: usize = symbol.declaration_id as usize
        if inherited.is_none() {
            match self._open_signatures.get(key) {
                case Some(found): return found
                case None: ()
            }
        }
        let env: ValkyrieInstanceBindings = self.candidate_environment(symbol, inherited)
        let mut parameters: ArrayList<TypeId> = ArrayList::new(symbol.param_types.length())
        let mut reusable: bool = inherited.is_none()
        let mut i: usize = 0
        while i < symbol.param_types.length() {
            let parameter: TypeId = self.bind_type_syntax(symbol.param_types⁅i⁆, symbol.module_index, Some(env))
            parameters.push(parameter)
            if reusable && !reusable_pattern(self._hir_types, parameter, key as u32) { reusable = false }
            i = i + 1
        }
        let result: TypeId = self.bind_type_syntax(symbol.return_type, symbol.module_index, Some(env))
        let signature: OpenSignature = OpenSignature { parameters: parameters.to_array(), result: result }
        if reusable && !self._failed && reusable_pattern(self._hir_types, result, key as u32) {
            self._open_signatures.insert(key, signature)
        }
        return signature
    }

    # Probe each overloaded signature in its declaration scope. Do not put a
    # literal into the expression table until one complete candidate survives.
    micro overload_operands(mut self, symbol: ValkyrieFunctionSymbol, inherited: Option<ValkyrieDefaultCandidate>,
        receiver: Option<TypeId>, ids: [i32], checked: [ValkyrieCheckedType], explicit: [utf8]) -> Option<[TypeId]> {
        let mut deferred: bool = false
        let mut scan: usize = 0
        while scan < ids.length() {
            if self.pending_number(ids⁅scan⁆) { deferred = true }
            scan = scan + 1
        }
        if !deferred {
            let mut resolved: ArrayList<TypeId> = ArrayList::new(symbol.param_types.length())
            if receiver.is_some() { resolved.push(receiver.unwrap()) }
            scan = 0
            while scan < ids.length() {
                if scan < checked.length() && checked⁅scan⁆.identity.is_some() { resolved.push(checked⁅scan⁆.identity.unwrap()) }
                else { resolved.push(self.checked_id(self.checked_expr(ids⁅scan⁆))) }
                scan = scan + 1
            }
            return Some(resolved.to_array())
        }
        let signature: OpenSignature = self.candidate_signature(symbol, inherited)
        let mut slots: [Option<TypeId>] = valkyrie_empty_type_slots(symbol.type_parameters.length())
        if explicit.length() > slots.length() { return None }
        let mut i: usize = 0
        while i < explicit.length() {
            slots⁅i⁆ = Some(self.hir_type_id(explicit⁅i⁆))
            i = i + 1
        }
        let mut operands: ArrayList<TypeId> = ArrayList::new(symbol.param_types.length())
        match receiver {
            case Some(actual):
                let owner: TypeId = signature.parameters⁅0⁆
                if !self.unify_signature(owner, actual, slots) { return None }
                operands.push(actual)
            case None: ()
        }
        let offset: usize = operands.length()
        i = 0
        while i < ids.length() {
            let pattern: TypeId = signature.parameters⁅i + offset⁆
            if self.pending_number(ids⁅i⁆) { operands.push(pattern) }
            else {
                let mut value: ValkyrieCheckedType = self.checked_expr(ids⁅i⁆)
                if i < checked.length() && checked⁅i⁆.identity.is_some() { value = checked⁅i⁆ }
                let actual: TypeId = self.checked_id(value)
                if !self.unify_signature(pattern, actual, slots) { return None }
                operands.push(actual)
            }
            i = i + 1
        }
        let mut types: [TypeId] = operands.to_array()
        i = 0
        while i < ids.length() {
            let id: i32 = ids⁅i⁆
            if self.pending_number(id) {
                let pattern: TypeId = types⁅i + offset⁆
                let record: TypeRecord = self._hir_types.records⁅pattern.value as usize⁆
                match record.kind {
                    case Parameter:
                        let index: usize = record.parameter_index as usize
                        if index >= slots.length() { return None }
                        if slots⁅index⁆.is_none() { slots⁅index⁆ = self.default_number_type(id) }
                        if slots⁅index⁆.is_none() { return None }
                        types⁅i + offset⁆ = slots⁅index⁆.unwrap()
                    else: ()
                }
                if !self.literal_fits(id, types⁅i + offset⁆) { return None }
            }
            i = i + 1
        }
        return Some(types)
    }

    micro commit_numbers(mut self, ids: [i32], operands: [TypeId]) -> unit {
        let offset: usize = operands.length() - ids.length()
        let mut i: usize = 0
        while i < ids.length() && !self._failed {
            if self.pending_number(ids⁅i⁆) { self.check_bound_argument(ids⁅i⁆, "", Some(operands⁅offset + i⁆)) }
            i = i + 1
        }
    }

    # Open signature slots are owned by the candidate declaration. Matching
    # walks the interned tree; no name is manufactured for an anonymous child.
    micro signature_pattern(mut self, symbol: ValkyrieFunctionSymbol, scope: usize, syntax: utf8) -> TypeId {
        let env: ValkyrieInstanceBindings = self.open_type_parameters(symbol.type_parameters, FunctionDeclaration, symbol.declaration_id as u32)
        return self.bind_type_syntax(syntax, scope, Some(env))
    }

    micro open_type_parameters(mut self, names: [utf8], kind: TypeBinderKind, binder: u32) -> ValkyrieInstanceBindings {
        let mut parameters: ArrayList<TypeId> = ArrayList::new(names.length())
        let mut i: usize = 0
        while i < names.length() {
            parameters.push(type_table_intern(self._hir_types, TypeRecord {
                kind: Parameter, child_ids: [], writable_params: [], tuple_labels: [], mutable: false, parameter_index: i as u32,
                binder_kind: kind, binder_id: binder,
                unknown_token: 0, declaration: TypeDeclId { value: 0 }, display: names⁅i⁆
            }))
            i = i + 1
        }
        return ValkyrieInstanceBindings { parameters: names, arguments: parameters.to_array(), projection_owner: None, receiver: None }
    }

    micro unify_signature(self, pattern: TypeId, actual: TypeId, mut slots: [Option<TypeId>]) -> bool {
        let mut expected: TypeRecord = self._hir_types.records⁅pattern.value as usize⁆
        match expected.kind {
            case Parameter:
                let index: usize = expected.parameter_index as usize
                if index >= slots.length() { return false }
                match slots⁅index⁆ {
                    case Some(bound): return bound.value == actual.value
                    case None: slots⁅index⁆ = Some(actual)
                }
                return true
            else: ()
        }
        let offered: TypeRecord = self._hir_types.records⁅actual.value as usize⁆
        let children: [u32] = expected.child_ids
        if children.length() != offered.child_ids.length() { return false }
        # Check the exact constructor, declaration, labels and permissions first.
        expected.child_ids = offered.child_ids
        if !type_record_equal(expected, offered) { return false }
        let mut i: usize = 0
        while i < children.length() {
            if !self.unify_signature(TypeId { value: children⁅i⁆ }, TypeId { value: offered.child_ids⁅i⁆ }, slots) { return false }
            i = i + 1
        }
        return true
    }

    # A failed partial match must not seed a later literal or sibling.
    micro refine_argument_slots(self, pattern: TypeId, actual: TypeId, slots: [Option<TypeId>]) -> [Option<TypeId>] {
        if slots.length() == 0 || !type_table_is_closed(self._hir_types, actual) { return slots }
        let mut trial: [Option<TypeId>] = valkyrie_empty_type_slots(slots.length())
        let mut i: usize = 0
        while i < slots.length() {
            trial⁅i⁆ = slots⁅i⁆
            i = i + 1
        }
        if self.unify_signature(pattern, actual, trial) { return trial }
        return slots
    }

    # Project a declaration pattern into the current analysis table. An open
    # child leaves the entire hint unresolved; it never supplies a default.
    micro project_argument(mut self, pattern: TypeId, binder: u32, slots: [Option<TypeId>]) -> Option<TypeId> {
        if type_table_is_closed(self._hir_types, pattern) { return Some(pattern) }
        let mut record: TypeRecord = self._hir_types.records⁅pattern.value as usize⁆
        match record.kind {
            case Parameter:
                let i: usize = record.parameter_index as usize
                if !type_binder_kind_equal(record.binder_kind, FunctionDeclaration) || record.binder_id != binder || i >= slots.length() { return None }
                return slots⁅i⁆
            case Unknown | Error | AssociatedProjection: return None
            else: ()
        }
        let mut children: ArrayList<u32> = ArrayList::new(record.child_ids.length())
        let mut index: usize = 0
        while index < record.child_ids.length() {
            let child: TypeId = TypeId { value: record.child_ids⁅index⁆ }
            match self.project_argument(child, binder, slots) {
                case Some(id): children.push(id.value)
                case None: return None
            }
            index = index + 1
        }
        record.child_ids = children.to_array()
        match record.kind {
            case Optional:
                let child: TypeId = TypeId { value: record.child_ids⁅0⁆ }
                if self.optional_collapses(child) { return Some(child) }
            else: ()
        }
        return Some(type_table_intern(self._hir_types, record))
    }

    micro check_bound_argument(mut self, expression: i32, hint: utf8, expected: Option<TypeId>) -> utf8 {
        if expected.is_none() { return self.check_with_hint(expression, hint) }
        if !self.pending_number(expression) {
            let saved: utf8 = self._expected_type_hint
            self.clear_expected_type_hint()
            let result: utf8 = self.check_expr_expected(expression, expected)
            self._expected_type_hint = saved
            return result
        }
        if !self.literal_has_domain(expression, expected.unwrap()) { return self.check_with_hint(expression, "") }
        let operand: ValkyrieExpression = self._body.expressions⁅expression as usize⁆
        match operand.kind {
            case IntegerLiteral { value }:
                return self.check_integer_literal(expression, value, operand.span, type_table_display(self._hir_types, expected.unwrap()), expected)
            case FloatLiteral { value }:
                return self.check_float_literal(expression, value, operand.span, type_table_display(self._hir_types, expected.unwrap()), expected)
            else: return self.check_with_hint(expression, "")
        }
    }

    micro match_receiver(self, symbol: ValkyrieFunctionSymbol, declared: TypeId, id: TypeId) -> bool {
        let mut slots: [Option<TypeId>] = valkyrie_empty_type_slots(symbol.type_parameters.length())
        return self.unify_signature(declared, id, slots)
    }
}
