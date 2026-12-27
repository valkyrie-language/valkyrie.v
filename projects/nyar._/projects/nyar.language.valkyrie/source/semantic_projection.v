namespace nyar.language.valkyrie;

using nyar.language.valkyrie;
using nyar.language.valkyrie.type_table;
using std.collection::{ArrayList};
using std.types.{Option, Some, None};
using std.data.text.valkyrie;

micro valkyrie_empty_type_slots(count: usize) -> [Option<TypeId>] {
    let mut slots: ArrayList<Option<TypeId>> = ArrayList::new(count)
    while slots.length() < count { slots.push(None) }
    return slots.to_array()
}

micro valkyrie_no_candidate() -> ValkyrieCandidateMatch {
    let empty: utf8 = ""
    return ValkyrieCandidateMatch { ok: false, bindings: [], return_type: empty, bound_types: [], result_identity: None, owner_identity: None }
}

imply ValkyrieAnalyzer {
    micro operand_types(mut self, expressions: [i32]) -> [TypeId] {
        let mut ids: ArrayList<TypeId> = ArrayList::new(expressions.length())
        let mut i: usize = 0
        while i < expressions.length() {
            ids.push(self.checked_id(self.checked_expr(expressions⁅i⁆)))
            i = i + 1
        }
        return ids.to_array()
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
                kind: Parameter, child_ids: [], tuple_labels: [], mutable: false, parameter_index: i as u32,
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

    micro match_receiver(mut self, symbol: ValkyrieFunctionSymbol, pattern: utf8, id: TypeId) -> bool {
        let mut slots: [Option<TypeId>] = valkyrie_empty_type_slots(symbol.type_parameters.length())
        let declared: TypeId = self.signature_pattern(symbol, symbol.module_index, pattern)
        return self.unify_signature(declared, id, slots)
    }
}
