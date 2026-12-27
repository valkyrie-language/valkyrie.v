namespace nyar.language.valkyrie;

using nyar.language.valkyrie;

using std.collection::{ArrayList};
using std.io;
using std.types.{Option, Some, None};
using nyar.language.valkyrie.type_table;
using std.data.text.valkyrie;
using nyar.language.valkyrie.hir;

structure AssociatedCallContext {
    owner: TypeId
    expected: Option<TypeId>
}

imply ValkyrieAnalyzer {
    # Local values, projected fields and returned functions all consume the
    # same closed signature. Parameter and result ids belong to this table.
    micro check_indirect_call(mut self, call_expr_id: i32, name: utf8, signature: TypeRecord,
        arguments: [i32], checked: [ValkyrieCheckedType]) -> utf8 {
        if signature.child_ids.length() != arguments.length() + 1 {
            self.fail_at_with_arguments(Typecheck, "valkyrie.typecheck.function_value_call_arity", "",
                [DiagnosticArgument { name: "symbol", value: name }], self._current_module, self.span_of_expr(call_expr_id))
            return ""
        }
        let mut index: usize = 0
        while index < arguments.length() {
            let id: i32 = arguments⁅index⁆
            let expected: TypeId = TypeId { value: signature.child_ids⁅index⁆ }
            let mut actual: ValkyrieCheckedType = valkyrie_type_syntax("")
            if index < checked.length() { actual = checked⁅index⁆ }
            if actual.identity.is_none() && actual.syntax.length() == 0 {
                let syntax: utf8 = self.check_bound_argument(id, "", Some(expected))
                if self._failed { return "" }
                actual = self.checked_result(id, syntax)
            }
            if self.checked_id(actual).value != expected.value {
                self.fail_at_with_arguments(Typecheck, "valkyrie.typecheck.function_value_call_args", "",
                    [DiagnosticArgument { name: "symbol", value: name }], self._current_module, self.span_of_expr(id))
                return ""
            }
            index = index + 1
        }
        let result: TypeId = TypeId { value: signature.child_ids⁅index⁆ }
        let display: utf8 = type_table_display(self._hir_types, result)
        self._indirect_calls⁅call_expr_id as usize⁆ = true
        self.set_checked_type(call_expr_id, ValkyrieCheckedType { syntax: display, identity: Some(result) })
        return display
    }

    micro check_value_call(mut self, call_expr_id: i32, callee: i32, name: utf8, arguments: [i32]) -> utf8 {
        let syntax: utf8 = self.check_with_hint(callee, "")
        if self._failed { return "" }
        let id: TypeId = self.checked_id(self.checked_result(callee, syntax))
        match type_table_function(self._hir_types, id) {
            case Some(signature): return self.check_indirect_call(call_expr_id, name, signature, arguments, [])
            case None:
                self.fail_at_with_arguments(Typecheck, "valkyrie.typecheck.call_target_invalid", "", [], self._current_module, self.span_of_expr(callee))
                return ""
        }
    }

    # Read already bound operands and nonliteral arguments before defaulting
    # pending numbers. Argument order in HIR remains the original source order.
    micro check_call_arguments(mut self, ids: [i32], checked: [ValkyrieCheckedType], patterns: [utf8],
        params: [utf8], explicit: [utf8], result: utf8, bound_hints: [Option<TypeId>], projections: [Option<TypeId>]) -> [utf8] {
        let mut types: [utf8] = valkan_empty_strings(ids.length())
        let mut slots: [utf8] = valkan_empty_strings(params.length())
        let mut i: usize = 0
        while i < explicit.length() && i < params.length() {
            slots⁅i⁆ = explicit⁅i⁆
            i = i + 1
        }
        if result.length() > 0 && params.length() > 0 && self._expected_type_hint.length() > 0 {
            let constraint: ValkyrieBindOutcome = self.bind_generic_pattern(result, self._expected_type_hint, params, slots)
            if constraint.ok { slots = constraint.bindings }
        }
        let mut pass: usize = 0
        while pass < 2 {
            i = 0
            while i < ids.length() && !self._failed {
                let id: i32 = ids⁅i⁆
                if i < checked.length() && (checked⁅i⁆.identity.is_some() || checked⁅i⁆.syntax.length() > 0) {
                    types⁅i⁆ = checked⁅i⁆.syntax
                }
                else if types⁅i⁆.length() == 0 && (pass > 0 || !self.pending_number(id)) {
                    let mut hint: utf8 = ""
                    if i < patterns.length() {
                        hint = patterns⁅i⁆
                        let mut j: usize = 0
                        while j < params.length() {
                            if slots⁅j⁆.length() > 0 { hint = self.valkyrie_substitute_type(hint, [params⁅j⁆], [slots⁅j⁆]) }
                            j = j + 1
                        }
                    }
                    let slot: i32 = valkan_string_list_index(params, hint)
                    let mut identity: Option<TypeId> = if slot >= 0 && (slot as usize) < bound_hints.length() { bound_hints⁅slot as usize⁆ } else { None }
                    if i < projections.length() && projections⁅i⁆.is_some() { identity = projections⁅i⁆ }
                    types⁅i⁆ = self.check_bound_argument(id, hint, identity)
                }
                if pass == 0 && params.length() > 0 && i < patterns.length() && types⁅i⁆.length() > 0 {
                    let constraint: ValkyrieBindOutcome = self.bind_generic_pattern(patterns⁅i⁆, types⁅i⁆, params, slots)
                    if constraint.ok { slots = constraint.bindings }
                }
                i = i + 1
            }
            pass = pass + 1
        }
        return types
    }

    micro check_overload_inputs(mut self, ids: [i32], checked: [ValkyrieCheckedType]) -> [utf8] {
        let mut types: [utf8] = valkan_empty_strings(ids.length())
        let mut i: usize = 0
        while i < ids.length() && !self._failed {
            if i < checked.length() && checked⁅i⁆.identity.is_some() { types⁅i⁆ = checked⁅i⁆.syntax }
            else if !self.pending_number(ids⁅i⁆) { types⁅i⁆ = self.check_with_hint(ids⁅i⁆, "") }
            i = i + 1
        }
        return types
    }

    micro check_named_arguments(mut self, candidates: ArrayList<i32>, ids: [i32], explicit: [utf8]) -> [utf8] {
        if candidates.length() != 1 { return self.check_overload_inputs(ids, []) }
        let symbol: ValkyrieFunctionSymbol = self._symbols⁅candidates⁅0⁆ as usize⁆
        let env: ValkyrieInstanceBindings = self.candidate_environment(symbol, None)
        let mut projections: [Option<TypeId>] = valkyrie_empty_type_slots(ids.length())
        let mut i: usize = 0
        while i < ids.length() {
            let pattern: TypeId = self.bind_type_syntax(symbol.param_types⁅i⁆, symbol.module_index, Some(env))
            if type_table_is_closed(self._hir_types, pattern) { projections⁅i⁆ = Some(pattern) }
            i = i + 1
        }
        return self.check_call_arguments(ids, [], symbol.param_types, symbol.type_parameters, explicit, symbol.return_type, [], projections)
    }

    micro check_call(mut self, call_expr_id: i32, callee_expr_id: i32, argument_ids: [i32], projected: Option<TypeId>) -> utf8 {
        self._prof_call_count = self._prof_call_count + 1
        return self.check_call_impl(call_expr_id, callee_expr_id, argument_ids, projected)
    }

    micro check_call_impl(mut self, call_expr_id: i32, callee_expr_id: i32, argument_ids: [i32], projected: Option<TypeId>) -> utf8 {
        let mut explicit_type_args: [utf8] = []
        let module: ValkyrieBodySyntax = self._body
        if callee_expr_id >= 0 && callee_expr_id < module.expressions.length() as i32 {
            let callee_expr: ValkyrieExpression = module.expressions⁅callee_expr_id as usize⁆
            match callee_expr.kind {
                case Name { path, applied_types }:
                    let local: bool = self.find_local(path) >= 0
                    if !valkyrie_function_form_is_ordinary(callee_expr.form) || (local && applied_types.length() > 0) {
                        self.fail_at_with_arguments(Typecheck, "valkyrie.typecheck.call_target_invalid", "", [], self._current_module, callee_expr.span)
                        return ""
                    }
                    if local {
                        return self.check_value_call(call_expr_id, callee_expr_id, path, argument_ids)
                    }
                    if applied_types.length() > 0 {
                        let mut types: ArrayList<utf8> = ArrayList::new(applied_types.length())
                        let mut arg_index: usize = 0
                        while arg_index < applied_types.length() {
                            let ty: utf8 = applied_types⁅arg_index⁆.text
                            if !self.type_is_known(ty) {
                                self.fail_at_with_arguments(Typecheck, "valkyrie.typecheck.unknown_type", "",
                                    [DiagnosticArgument { name: "type", value: ty }], self._current_module, callee_expr.span)
                                return ""
                            }
                            types.push(ty)
                            arg_index = arg_index + 1
                        }
                        explicit_type_args = types.to_array()
                    }
                case Field { object, field }:
                    # An explicit operator always has a value receiver. A path-shaped value
                    # (such as an enum variant) must not enter ordinary qualified lookup.
                    if !valkyrie_function_form_is_ordinary(callee_expr.form) || self.expr_is_value_receiver(module, object) {
                        return self.check_member_call(call_expr_id, callee_expr_id, object, field, argument_ids, callee_expr.span, callee_expr.form, projected)
                    }
                else:
                    return self.check_value_call(call_expr_id, callee_expr_id, "", argument_ids)
            }
        }
        let callee_text: utf8 = valkyrie_expr_path_text(module, callee_expr_id)
        if callee_text.length() == 0 {
            self.fail_at_with_arguments(
                Typecheck,
                "valkyrie.typecheck.call_target_invalid",
                "",
                [],
                self._current_module,
                self.span_of_expr(call_expr_id)
            )
            return ""
        }
        let lookup_text: utf8 = valkyrie_normalize_separators(callee_text)
        let sep: i32 = valkyrie_last_separator_index(lookup_text)
        let mut call_name: utf8 = if sep >= 0 { lookup_text.slice(sep as usize + 1, lookup_text.length() - sep as usize - 1) } else { lookup_text }
        let call_prefix: utf8 = if sep > 0 { lookup_text.slice(0, sep as usize) } else { "" }
        if explicit_type_args.length() == 0 && self._variant_index.lookup(call_name) >= 0 {
            let constructed: utf8 = self.try_construct_variant(call_expr_id, call_name, call_prefix, PositionalVariant, [], argument_ids, projected)
            if self._failed || constructed.length() > 0 { return constructed }
        }
        let mut candidate_indices: ArrayList<i32> = ArrayList::new(4)
        let mut symbol_cursor: i64 = self._symbol_index.lookup(call_name)
        while symbol_cursor >= 0 {
            let symbol_index: usize = symbol_cursor as usize
            self._prof_candidate_visits = self._prof_candidate_visits + 1
            let symbol: ValkyrieFunctionSymbol = self._symbols⁅symbol_index⁆
            if symbol.owner_type.length() == 0 && symbol.name == call_name && symbol.param_types.length() == argument_ids.length()
                && (explicit_type_args.length() == 0 || explicit_type_args.length() == symbol.type_parameters.length())
                && self.method_candidate_has_form(symbol, Ordinary) {
                let allowed: bool = if call_prefix.length() > 0 {
                    self.symbol_allowed_for_qualified(symbol, self._current_module, call_prefix)
                }
                else {
                    self.symbol_allowed_for_unqualified(symbol, self._current_module)
                }
                if allowed {
                    self._prof_candidate_hits = self._prof_candidate_hits + 1
                    candidate_indices.push(symbol_index as i32)
                }
            }
            symbol_cursor = self._symbol_next⁅symbol_index⁆
        }
        if candidate_indices.length() > 1 {
            let mut local_indices: ArrayList<i32> = ArrayList::new(candidate_indices.length())
            let mut local_scan: usize = 0
            while local_scan < candidate_indices.length() {
                let candidate_index: i32 = candidate_indices⁅local_scan⁆
                if self.same_package(self._symbols⁅candidate_index as usize⁆.module_index, self._current_module) {
                    local_indices.push(candidate_index)
                }
                local_scan = local_scan + 1
            }
            if local_indices.length() > 0 {
                candidate_indices = local_indices
            }
        }
        if candidate_indices.length() == 0 {
            let associated_type: utf8 = self.try_associated_call(
                call_expr_id, call_name, call_prefix, argument_ids, explicit_type_args, projected, self.span_of_expr(call_expr_id))
            if self._failed {
                return ""
            }
            if associated_type.length() > 0 {
                return associated_type
            }
            self.fail_at_with_arguments(
                Typecheck,
                "valkyrie.typecheck.unresolved_call",
                "",
                [DiagnosticArgument { name: "callee", value: callee_text }],
                self._current_module,
                self.span_of_expr(call_expr_id)
            )
            return ""
        }

        let argument_types: [utf8] = self.check_named_arguments(candidate_indices, argument_ids, explicit_type_args)
        if self._failed { return "" }
        let mut selected_operands: [TypeId] = []
        let mut selected: i32 = -1
        let mut selected_match: ValkyrieCandidateMatch = valkyrie_no_candidate()
        let mut candidate_pos: usize = 0
        while candidate_pos < candidate_indices.length() {
            let candidate: ValkyrieFunctionSymbol = self._symbols⁅candidate_indices⁅candidate_pos⁆ as usize⁆
            let operands: [TypeId] = match self.overload_operands(candidate, None, None, argument_ids, [], explicit_type_args) {
                case Some(values): values
                case None:
                    candidate_pos = candidate_pos + 1
                    continue
            }
            let outcome: ValkyrieCandidateMatch = self.match_candidate(candidate, operands, None, explicit_type_args, candidate_indices.length() == 1, None)
            if self._failed { return "" }
            if outcome.ok {
                if selected < 0 {
                    selected = candidate_indices⁅candidate_pos⁆
                    selected_match = outcome
                    selected_operands = operands
                }
                else {
                    self.fail_at_with_arguments(
                        Typecheck,
                        "valkyrie.typecheck.ambiguous_call",
                        "",
                        [DiagnosticArgument { name: "callee", value: callee_text }],
                        self._current_module,
                        self.span_of_expr(call_expr_id)
                    )
                    return ""
                }
            }
            candidate_pos = candidate_pos + 1
        }
        if selected < 0 {
            let mut detail: utf8 = callee_text ++ "("
            let mut d_index: usize = 0
            while d_index < argument_types.length() {
                if d_index > 0 {
                    detail = detail ++ ", "
                }
                detail = detail ++ argument_types⁅d_index⁆
                d_index = d_index + 1
            }
            detail = detail ++ ")"
            self.fail_at_with_arguments(
                Typecheck,
                "valkyrie.typecheck.call_args",
                "",
                [DiagnosticArgument { name: "detail", value: detail }],
                self._current_module,
                self.span_of_expr(call_expr_id)
            )
            return ""
        }

        self.commit_numbers(argument_ids, selected_operands)
        if self._failed { return "" }
        let chosen: ValkyrieFunctionSymbol = self._symbols⁅selected as usize⁆
        let mut free_declaration: i32 = chosen.declaration_id
        let specialized_free: ValkyrieSpecializedTarget = self.specialize_free_target(chosen, selected_match)
        if specialized_free.declaration < 0 && (chosen.type_parameters.length() > 0 || explicit_type_args.length() > 0) {
            self.fail_at_with_arguments(
                Typecheck,
                "valkyrie.typecheck.generic_specialization_failed",
                "",
                [DiagnosticArgument { name: "callee", value: chosen.symbol }],
                self._current_module,
                self.span_of_expr(call_expr_id)
            )
            return ""
        }
        if specialized_free.declaration >= 0 {
            free_declaration = specialized_free.declaration
        }
        self.bind_call_declaration(call_expr_id as usize, free_declaration)
        self.set_checked_type(call_expr_id, ValkyrieCheckedType { syntax: selected_match.return_type, identity: selected_match.result_identity })
        return selected_match.return_type
    }

    micro variant_prefix_allows(self, prefix: utf8, item: ValkyrieUnite, scope: usize) -> bool {
        if self.type_declaration_matches_key(prefix, scope, item.name.name) { return true }
        let target: ImportTarget = self.import_target(self._current_module, prefix)
        return self.import_selects(self._current_module, target, scope)
            && valkyrie_namespace_path_equal(item.namespace_path, target.path)
    }

    micro variant_has_constructor(self, variant: ValkyrieVariant) -> bool {
        let mut index: usize = 0
        while index < variant.attributes.length() {
            if variant.attributes⁅index⁆.name == "constructor" {
                return true
            }
            index = index + 1
        }
        return false
    }

    micro bind_generic_pattern(self, declared: utf8, actual: utf8, type_params: [utf8], bindings: [utf8]) -> ValkyrieBindOutcome {
        return self.bind_pattern_in(declared, actual, type_params, bindings, self._current_module)
    }

    micro bind_pattern_in(self, declared: utf8, actual: utf8, type_params: [utf8], bindings: [utf8], scope: usize) -> ValkyrieBindOutcome {
        let rejected: ValkyrieBindOutcome = ValkyrieBindOutcome { ok: false, bindings: bindings }
        if type_params.length() == 0 {
            if !self.same_bound_type(declared, actual, scope, self._current_module, [], self._current_type_parameters,
                "", self._current_owner_type) { return rejected }
            return ValkyrieBindOutcome { ok: true, bindings: bindings }
        }
        let mut updated: [utf8] = bindings
        let slot: i32 = valkan_string_list_index(type_params, declared)
        if slot >= 0 {
            let bound: utf8 = updated⁅slot as usize⁆
            if bound.length() == 0 { updated⁅slot as usize⁆ = actual }
            else if !self.types_compatible(bound, actual) { return rejected }
            return ValkyrieBindOutcome { ok: true, bindings: updated }
        }
        let left: utf8 = self.canonical_bound_type(declared, scope)
        let right: utf8 = self.canonical_bound_type(actual, self._current_module)
        let a: ValkyrieTypeRecord = self._type_store.records⁅self.type_id_of(self.array_sugar_in(left, scope)) as usize⁆
        let b: ValkyrieTypeRecord = self._type_store.records⁅self.type_id_of(self.canonical_array_sugar(right)) as usize⁆
        if a.children.length() != b.children.length() || !self.same_type_head(a, b, scope, self._current_module) {
            return rejected
        }
        let mut i: usize = 0
        while i < a.children.length() {
            let pattern: utf8 = valkyrie_type_store_display(self._type_store, a.children⁅i⁆)
            let value: utf8 = valkyrie_type_store_display(self._type_store, b.children⁅i⁆)
            let child: ValkyrieBindOutcome = self.bind_pattern_in(pattern, value, type_params, updated, scope)
            if !child.ok { return rejected }
            updated = child.bindings
            i = i + 1
        }
        return ValkyrieBindOutcome { ok: true, bindings: updated }
    }

    micro candidate_environment(mut self, symbol: ValkyrieFunctionSymbol, inherited: Option<ValkyrieDefaultCandidate>) -> ValkyrieInstanceBindings {
        let open: ValkyrieInstanceBindings = self.open_type_parameters(symbol.type_parameters, FunctionDeclaration, symbol.declaration_id as u32)
        match inherited {
            case Some(candidate): return self.extend_method_scope(open, candidate.environment)
            case None: return open
        }
    }

    micro match_candidate(mut self, symbol: ValkyrieFunctionSymbol, identities: [TypeId], associated: Option<AssociatedCallContext>, explicit_types: [utf8], diagnose: bool, inherited: Option<ValkyrieDefaultCandidate>) -> ValkyrieCandidateMatch {
        if identities.length() != symbol.param_types.length() { return valkyrie_no_candidate() }
        let scope: usize = symbol.module_index
        let environment: ValkyrieInstanceBindings = self.candidate_environment(symbol, inherited)
        if explicit_types.length() > 0 && explicit_types.length() != symbol.type_parameters.length() {
            return valkyrie_no_candidate()
        }
        let mut bindings: [utf8] = valkan_empty_strings(symbol.type_parameters.length())
        let mut explicit_index: usize = 0
        while explicit_index < explicit_types.length() {
            bindings⁅explicit_index⁆ = explicit_types⁅explicit_index⁆
            explicit_index = explicit_index + 1
        }
        let mut bound_types: [Option<TypeId>] = valkyrie_empty_type_slots(symbol.type_parameters.length())
        let mut typed: bool = associated.is_some()
        match associated {
            case Some(context):
                let owner: TypeId = context.owner
                let pattern: TypeId = self.bind_type_syntax(symbol.owner_type, scope, Some(environment))
                let target: TypeRecord = self._hir_types.records⁅owner.value as usize⁆
                if type_table_kind_is_nominal(self._hir_types, owner) && target.child_ids.length() == 0 {
                    if !type_table_kind_is_nominal(self._hir_types, pattern)
                        || self._hir_types.records⁅pattern.value as usize⁆.declaration.value != target.declaration.value { return valkyrie_no_candidate() }
                } else if !self.unify_signature(pattern, owner, bound_types) { return valkyrie_no_candidate() }
            case None: ()
        }
        let mut index: usize = 0
        while index < symbol.param_types.length() {
            let declared: utf8 = symbol.param_types⁅index⁆
            let identity: TypeId = identities⁅index⁆
            let pattern: TypeId = self.bind_type_syntax(declared, scope, Some(environment))
            if !self.unify_signature(pattern, identity, bound_types) { return valkyrie_no_candidate() }
            typed = true
            index = index + 1
        }
        # The declared result is a pattern, not necessarily the owner or in its parameter order.
        if associated.is_some() && associated.unwrap().expected.is_some() {
            let output: TypeId = self.bind_type_syntax(symbol.return_type, scope, Some(environment))
            if !type_table_is_closed(self._hir_types, output) {
                let expected: TypeId = associated.unwrap().expected.unwrap()
                if !self.unify_signature(output, expected, bound_types) { return valkyrie_no_candidate() }
            }
        }
        let mut supplied: usize = 0
        while supplied < bindings.length() {
            if bindings⁅supplied⁆.length() > 0 {
                let source: TypeId = self.hir_type_id(bindings⁅supplied⁆)
                let previous: Option<TypeId> = bound_types⁅supplied⁆
                if previous.is_some() && source.value != previous.unwrap().value { return valkyrie_no_candidate() }
                bound_types⁅supplied⁆ = Some(source)
            }
            supplied = supplied + 1
        }
        if self._modules⁅symbol.module_index⁆.functions⁅symbol.function_index⁆.bounds.length() > 0 {
            match self.solve_call_bounds(symbol, symbol.type_parameters, bound_types, diagnose) {
                case Some(evidence): bound_types = evidence.bindings
                case None: return valkyrie_no_candidate()
            }
            typed = true
        }
        let mut owner_identity: Option<TypeId> = None
        let mut result_identity: Option<TypeId> = None
        if typed {
            let mut ids: ArrayList<TypeId> = ArrayList::new(symbol.type_parameters.length())
            let mut slot: usize = 0
            while slot < symbol.type_parameters.length() {
                let bound: Option<TypeId> = bound_types⁅slot⁆
                if bound.is_none() || !type_table_is_closed(self._hir_types, bound.unwrap()) { return valkyrie_no_candidate() }
                ids.push(bound.unwrap())
                slot = slot + 1
            }
            let receiver: Option<TypeId> = if symbol.has_self && identities.length() > 0 { Some(identities⁅0⁆) } else { None }
            let mut substitution: ValkyrieInstanceBindings = ValkyrieInstanceBindings {
                parameters: symbol.type_parameters, arguments: ids.to_array(), projection_owner: None, receiver: receiver
            }
            match inherited {
                case Some(candidate): substitution = self.extend_method_scope(substitution, candidate.environment)
                case None: ()
            }
            if associated.is_some() {
                let owner: TypeId = self.bind_type_syntax(symbol.owner_type, scope, Some(substitution))
                if !type_table_is_closed(self._hir_types, owner) { return valkyrie_no_candidate() }
                owner_identity = Some(owner)
                substitution.receiver = owner_identity
            }
            let result: TypeId = self.bind_type_syntax(symbol.return_type, scope, Some(substitution))
            if !type_table_is_closed(self._hir_types, result) { return valkyrie_no_candidate() }
            result_identity = Some(result)
        } else { bound_types = [] }
        # Preserve the instantiated source signature for enclosing constraint
        # environments. The closed result identity remains authoritative.
        let mut return_type: utf8 = symbol.return_type
        let generic_return: i32 = valkan_string_list_index(symbol.type_parameters, return_type)
        if generic_return >= 0 {
            let bound_return: utf8 = bindings⁅generic_return as usize⁆
            if bound_return.length() > 0 { return_type = bound_return }
            else if result_identity.is_none() { return valkyrie_no_candidate() }
        }
        else {
            let mut used_params: ArrayList<utf8> = ArrayList::new(symbol.type_parameters.length())
            let mut used_args: ArrayList<utf8> = ArrayList::new(symbol.type_parameters.length())
            let mut tp_index: usize = 0
            while tp_index < symbol.type_parameters.length() {
                let bound: utf8 = bindings⁅tp_index⁆
                if bound.length() > 0 {
                    used_params.push(symbol.type_parameters⁅tp_index⁆)
                    used_args.push(bound)
                }
                tp_index = tp_index + 1
            }
            if used_params.length() > 0 {
                return_type = self.valkyrie_substitute_type(return_type, used_params.to_array(), used_args.to_array())
            }
        }
        return ValkyrieCandidateMatch {
            ok: true,
            return_type: return_type,
            bound_types: bound_types, result_identity: result_identity, owner_identity: owner_identity,
            bindings: bindings
        }
    }
}
