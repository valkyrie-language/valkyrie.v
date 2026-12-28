namespace nyar.language.valkyrie;

using nyar.language.valkyrie;

using std.collection::{ArrayList};
using std.io;
using std.types.{Option, Some, None};
using std.data.text.valkyrie;
using nyar.language.valkyrie.hir;
using nyar.language.valkyrie.type_table;

structure ValkyrieDefaultCandidate {
    proof: ValkyrieConstraintEvidence
    environment: ValkyrieInstanceBindings
}

structure ValkyrieBoundEvidence {
    bindings: [Option<TypeId>]
    proofs: [ValkyrieConstraintEvidence]
}

structure ValkyrieMemberCandidate {
    signature: ValkyrieFunctionSymbol
    inherited: Option<ValkyrieDefaultCandidate>
}

imply ValkyrieAnalyzer {
    micro trait_slot(mut self, spelling: utf8, scope: usize, parameters: [utf8]) -> i64 {
        let qualified: utf8 = self.qualify_type_identity(spelling, scope, parameters)
        let slot: i64 = self.declaration_slot(self.resolve_alias_in(qualified, scope), scope)
        if slot < 0 || !type_declaration_is_trait(self._type_entries⁅slot as usize⁆.kind) { return -1 }
        return slot
    }

    micro owner_binders(mut self, owner: utf8, module_index: usize) -> [utf8] {
        let arguments: [utf8] = valkyrie_owner_type_parameters(owner)
        if arguments.length() == 0 { return [] }
        let declared: [utf8] = self.owner_type_active_parameters(owner, module_index)
        let mut binders: ArrayList<utf8> = ArrayList::new(arguments.length())
        let mut index: usize = 0
        while index < arguments.length() {
            let name: utf8 = arguments⁅index⁆
            let pattern: utf8 = self.qualify_type_identity(name, module_index, declared)
            if valkan_string_list_index(declared, name) >= 0 || (self.type_shape_is_nominal(pattern)
                && valkyrie_type_base(pattern) == pattern && valkyrie_last_separator_index(valkyrie_normalize_separators(pattern)) < 0
                && self.declaration_slot(pattern, module_index) < 0) {
                binders.push(name)
            }
            index = index + 1
        }
        return binders.to_array()
    }

    micro trait_argument_positions(self, arguments: [ValkyrieBoundArgument], protocol: ValkyrieTrait) -> Option<[usize]> {
        let mut slots: ArrayList<usize> = ArrayList::new(arguments.length())
        let mut i: usize = 0
        let mut positional: usize = 0
        while i < arguments.length() {
            let argument: ValkyrieBoundArgument = arguments⁅i⁆
            let mut position: usize = positional + 1
            if argument.label.length() > 0 {
                let assoc: i32 = valkan_string_list_index(protocol.assoc_names, argument.label)
                if assoc < 0 { return None }
                let mut previous: usize = 0
                while previous < i {
                    if arguments⁅previous⁆.label == argument.label { return None }
                    previous = previous + 1
                }
                position = 1 + protocol.type_parameters.length() + assoc as usize
            }
            else {
                if positional >= protocol.type_parameters.length() { return None }
                positional = positional + 1
            }
            slots.push(position)
            i = i + 1
        }
        if positional != protocol.type_parameters.length() { return None }
        return Some(slots.to_array())
    }

    # Probe on a private copy: a rejected impl must not bind the next impl's parameters.
    micro match_trait_arguments(mut self, arguments: [ValkyrieBoundArgument], slot: i64, provided: BoundImplementation,
        scope: usize, params: [utf8], bindings: [Option<TypeId>], binder: u32) -> Option<[Option<TypeId>]> {
        let origin: ValkyrieTypeIndexEntry = self._type_entries⁅slot as usize⁆
        let protocol: ValkyrieTrait = self._modules⁅origin.module_index⁆.traits⁅origin.decl_index⁆
        let mut trial: [Option<TypeId>] = valkyrie_empty_type_slots(bindings.length())
        let mut i: usize = 0
        while i < bindings.length() {
            trial⁅i⁆ = bindings⁅i⁆
            i = i + 1
        }
        let slots: [usize] = match self.trait_argument_positions(arguments, protocol) {
            case Some(values): values
            case None: return None
        }
        let open: ValkyrieInstanceBindings = self.open_type_parameters(params, FunctionDeclaration, binder)
        i = 0
        while i < arguments.length() {
            let pattern: TypeId = self.bind_type_syntax(arguments⁅i⁆.ty, scope, Some(open))
            if !self.unify_signature(pattern, provided.arguments⁅slots⁅i⁆⁆, trial) { return None }
            i = i + 1
        }
        return Some(trial)
    }

    # Overload viability and specialization consume the same proof rule. Only the
    # committed call may diagnose; a rejected overload leaves no state behind.
    micro solve_call_bounds(mut self, symbol: ValkyrieFunctionSymbol, params: [utf8], arguments: [Option<TypeId>],
        diagnose: bool) -> Option<ValkyrieBoundEvidence> {
        let decl: ValkyrieFunction = self._modules⁅symbol.module_index⁆.functions⁅symbol.function_index⁆
        let mut bindings: [Option<TypeId>] = arguments
        let mut proofs: ArrayList<ValkyrieConstraintEvidence> = ArrayList::new(decl.bounds.length())
        let mut i: usize = 0
        while i < decl.bounds.length() {
            let bound: ValkyrieTypeBound = decl.bounds⁅i⁆
            let param: i32 = valkan_string_list_index(params, bound.parameter)
            if param < 0 || param as usize >= bindings.length() || bindings⁅param as usize⁆.is_none() { return None }
            let actual: TypeId = bindings⁅param as usize⁆.unwrap()
            if !type_table_is_closed(self._hir_types, actual) { return None }
            let part: utf8 = bound.trait_name
            let slot: i64 = self.trait_slot(part, symbol.module_index, params)
            if slot < 0 {
                if diagnose {
                    self.fail_at_with_arguments(Typecheck, "valkyrie.typecheck.unresolved_constraint_trait", "", [
                        DiagnosticArgument { name: "trait", value: part }
                    ], symbol.module_index, bound.span)
                }
                return None
            }
            let mut selected: i64 = -1
            let mut inferred: [Option<TypeId>] = []
            let mut cursor: i64 = self.impl_head(actual)
            while cursor >= 0 {
                let current: i64 = cursor
                cursor = self._impl_next⁅cursor as usize⁆
                let offered: BoundImplementation = match self.bind_implementation(current as usize, TypeDeclId { value: slot as u32 }, actual) {
                    case Some(map): map
                    case None: continue
                }
                let trial: [Option<TypeId>] = match self.match_trait_arguments(bound.arguments, slot, offered, symbol.module_index, params, bindings, symbol.declaration_id as u32) {
                    case Some(values): values
                    case None: continue
                }
                if selected >= 0 {
                    selected = -2
                    break
                }
                selected = current
                inferred = trial
            }
            if selected < 0 {
                if diagnose {
                    let code: utf8 = if selected == -2 { "valkyrie.typecheck.ambiguous_constraint" } else { "valkyrie.typecheck.unsatisfied_constraint" }
                    self.fail_at_with_arguments(Typecheck, code, "", [
                        DiagnosticArgument { name: "trait", value: part }, DiagnosticArgument { name: "type", value: type_table_display(self._hir_types, actual) }
                    ], symbol.module_index, bound.span)
                }
                return None
            }
            proofs.push(ValkyrieConstraintEvidence {
                parameter_index: param, trait_declaration: TypeDeclId { value: slot as u32 },
                implementation: self._impl_entries⁅selected as usize⁆.origin
            })
            bindings = inferred
            i = i + 1
        }
        return Some(ValkyrieBoundEvidence { bindings: bindings, proofs: proofs.to_array() })
    }

    micro protocol_environment(self, protocol: ValkyrieTrait, implementation: BoundImplementation) -> ValkyrieInstanceBindings {
        return self.protocol_scope(protocol, implementation.arguments, implementation.environment.receiver)
    }

    micro protocol_scope(self, protocol: ValkyrieTrait, arguments: [TypeId], receiver: Option<TypeId>) -> ValkyrieInstanceBindings {
        let mut names: ArrayList<utf8> = ArrayList::new(arguments.length())
        let mut values: ArrayList<TypeId> = ArrayList::new(arguments.length())
        names.push("Self")
        values.push(arguments⁅0⁆)
        let mut i: usize = 0
        while i < protocol.type_parameters.length() {
            names.push(protocol.type_parameters⁅i⁆)
            values.push(arguments⁅1 + i⁆)
            i = i + 1
        }
        i = 0
        while i < protocol.assoc_names.length() {
            let name: utf8 = protocol.assoc_names⁅i⁆
            let ty: TypeId = arguments⁅1 + protocol.type_parameters.length() + i⁆
            names.push(name)
            values.push(ty)
            names.push("Self." ++ name)
            values.push(ty)
            i = i + 1
        }
        return ValkyrieInstanceBindings { parameters: names.to_array(), arguments: values.to_array(), projection_owner: None, receiver: receiver }
    }

    micro extend_method_scope(self, method: ValkyrieInstanceBindings, outer: ValkyrieInstanceBindings) -> ValkyrieInstanceBindings {
        let mut names: ArrayList<utf8> = ArrayList::new(method.parameters.length() + outer.parameters.length())
        let mut values: ArrayList<TypeId> = ArrayList::new(method.parameters.length() + outer.parameters.length())
        let mut i: usize = 0
        while i < method.parameters.length() {
            names.push(method.parameters⁅i⁆)
            values.push(method.arguments⁅i⁆)
            i = i + 1
        }
        i = 0
        while i < outer.parameters.length() {
            names.push(outer.parameters⁅i⁆)
            values.push(outer.arguments⁅i⁆)
            i = i + 1
        }
        return ValkyrieInstanceBindings { parameters: names.to_array(), arguments: values.to_array(), projection_owner: outer.projection_owner, receiver: outer.receiver }
    }

    micro member_override(mut self, contract: ValkyrieFunctionSymbol, offered: ValkyrieFunctionSymbol,
        protocol: ValkyrieInstanceBindings, implementation: ValkyrieInstanceBindings) -> bool {
        if contract.name != offered.name || !offered.has_self || contract.param_types.length() != offered.param_types.length() { return false }
        let required: ValkyrieFunction = self._modules⁅contract.module_index⁆.functions⁅contract.function_index⁆
        let member: ValkyrieFunction = self._modules⁅offered.module_index⁆.functions⁅offered.function_index⁆
        if !valkyrie_function_form_matches(member.form, required.form) { return false }
        if required.type_parameters.length() != member.type_parameters.length() { return false }
        # Both method binders use the same fresh slots for alpha-equivalence.
        let open: ValkyrieInstanceBindings = self.open_type_parameters(required.type_parameters, FunctionDeclaration, contract.declaration_id as u32)
        let other: ValkyrieInstanceBindings = ValkyrieInstanceBindings { parameters: member.type_parameters, arguments: open.arguments, projection_owner: None, receiver: None }
        let left: ValkyrieInstanceBindings = self.extend_method_scope(open, protocol)
        let right: ValkyrieInstanceBindings = self.extend_method_scope(other, implementation)
        let mut i: usize = 0
        while i < contract.param_types.length() {
            if required.parameters⁅i⁆.is_mutable != member.parameters⁅i⁆.is_mutable { return false }
            let a: TypeId = self.bind_type_syntax(contract.param_types⁅i⁆, contract.module_index, Some(left))
            let b: TypeId = self.bind_type_syntax(offered.param_types⁅i⁆, offered.module_index, Some(right))
            if a.value != b.value { return false }
            i = i + 1
        }
        let expected: TypeId = self.bind_type_syntax(contract.return_type, contract.module_index, Some(left))
        let actual: TypeId = self.bind_type_syntax(offered.return_type, offered.module_index, Some(right))
        return expected.value == actual.value
    }

    # A body belongs to a particular trait proof. Only an override in that same
    # implementation, with its substituted signature and form, removes it.
    micro collect_trait_members(mut self, entry: ValkyrieTraitImplIndexEntry, slot: i64, method_name: utf8,
        arity: usize, bound: BoundImplementation, required_form: ValkyrieFunctionForm, include_overrides: bool,
        mut candidates: ArrayList<ValkyrieMemberCandidate>) -> unit {
        let implementation: ValkyrieTraitImpl = self._modules⁅entry.module_index⁆.trait_impls⁅entry.impl_index⁆
        let origin: ValkyrieTypeIndexEntry = self._type_entries⁅slot as usize⁆
        let module: ValkyrieModule = self._modules⁅origin.module_index⁆
        let protocol: ValkyrieTrait = module.traits⁅origin.decl_index⁆
        let environment: ValkyrieInstanceBindings = self.protocol_environment(protocol, bound)
        let mut index: usize = 0
        while index < protocol.members.length() {
            let function_index: usize = protocol.members⁅index⁆.index
            index = index + 1
            let member: ValkyrieFunction = module.functions⁅function_index⁆
            if member.name.name != method_name || member.parameters.length() != arity + 1 || !member.parameters⁅0⁆.is_self
                || !self.accepts_member_form(member, required_form) { continue }
            let id: i32 = self.find_symbol_by_origin(origin.module_index, function_index)
            if id < 0 || !self.symbol_visible_from(self._symbols⁅id as usize⁆, self._current_module) { continue }
            let mut signature: ValkyrieFunctionSymbol = self._symbols⁅id as usize⁆
            signature.type_parameters = member.type_parameters
            let mut overridden: bool = false
            let mut i: usize = 0
            while i < implementation.members.length() {
                let other: i32 = self.find_symbol_by_origin(entry.module_index, implementation.members⁅i⁆.index)
                i = i + 1
                if other < 0 { continue }
                let offered: ValkyrieFunctionSymbol = self._symbols⁅other as usize⁆
                if self.member_override(signature, offered, environment, bound.environment) {
                    overridden = true
                    if include_overrides && self.symbol_visible_from(offered, self._current_module) && self.method_candidate_has_form(offered, required_form) {
                        candidates.push(ValkyrieMemberCandidate { signature: offered, inherited: None })
                    }
                }
            }
            if overridden || !member.has_body || member.body_block < 0 { continue }
            let inherited: ValkyrieDefaultCandidate = ValkyrieDefaultCandidate {
                proof: ValkyrieConstraintEvidence {
                    parameter_index: 0, trait_declaration: TypeDeclId { value: slot as u32 }, implementation: entry
                },
                environment: environment
            }
            candidates.push(ValkyrieMemberCandidate { signature: signature, inherited: Some(inherited) })
        }
    }

    micro accepts_member_form(self, declaration: ValkyrieFunction, required_form: ValkyrieFunctionForm) -> bool {
        let arity: usize = declaration.parameters.length()
        match required_form {
            case OperatorMember:
                # The member lookup already checks actual argument count. Keep
                # ambiguous unary declarations in the same candidate set.
                match declaration.form {
                    case Prefix | Postfix | Infix: ()
                    else: return false
                }
            else:
                if !valkyrie_function_form_matches(declaration.form, required_form) { return false }
        }
        match declaration.form {
            case OperatorMember: return false
            case Ordinary: return true
            case Infix: return arity == 2 && declaration.parameters⁅0⁆.is_self
            case Prefix | Postfix: return arity == 1 && declaration.parameters⁅0⁆.is_self
            case Suffix: return arity > 0 && declaration.parameters⁅0⁆.is_self
        }
    }

    micro method_candidate_has_form(self, symbol: ValkyrieFunctionSymbol, required_form: ValkyrieFunctionForm) -> bool {
        let declaration: ValkyrieFunction = self._modules⁅symbol.module_index⁆.functions⁅symbol.function_index⁆
        if !self.accepts_member_form(declaration, required_form) { return false }
        if self.trait_member_template(symbol.module_index, symbol.function_index) { return false }
        return symbol.implementation.is_some()
    }

    micro receiver_form_visible(self, symbol: ValkyrieFunctionSymbol, arity: usize, form: ValkyrieFunctionForm) -> bool {
        if !symbol.has_self || symbol.param_types.length() != arity + 1 || !self.method_candidate_has_form(symbol, form) { return false }
        if symbol.owner_type.length() == 0 {
            return valkyrie_function_form_is_ordinary(form) && self.symbol_allowed_for_unqualified(symbol, self._current_module)
        }
        return self.symbol_visible_from(symbol, self._current_module)
    }

    micro visible_receiver_methods(mut self, identity: TypeId, method_name: utf8, arity: usize,
        form: ValkyrieFunctionForm) -> ArrayList<ValkyrieMemberCandidate> {
        if !self._body_costs.active { return self.visible_receiver_methods_inner(identity, method_name, arity, form) }
        let started: i64 = self._body_costs.start()
        let value: ArrayList<ValkyrieMemberCandidate> = self.visible_receiver_methods_inner(identity, method_name, arity, form)
        let elapsed: i64 = self._body_costs.finish(started)
        self._body_costs.lookup = self._body_costs.lookup + elapsed
        return value
    }

    micro visible_receiver_methods_inner(mut self, identity: TypeId, method_name: utf8, arity: usize,
        form: ValkyrieFunctionForm) -> ArrayList<ValkyrieMemberCandidate> {
        let mut candidates: ArrayList<ValkyrieMemberCandidate> = ArrayList::new(4)
        let mut cursor: i64 = self.method_candidates_head(identity, method_name)
        while cursor >= 0 {
            let method: IndexedMethod = self._method_entries⁅cursor as usize⁆
            let id: usize = method.declaration.index
            cursor = self._method_next⁅cursor as usize⁆
            self._prof_candidate_visits = self._prof_candidate_visits + 1
            let symbol: ValkyrieFunctionSymbol = self._symbols⁅id⁆
            if !self.receiver_form_visible(symbol, arity, form) { continue }
            if !self.match_receiver(symbol, method.owner, identity) { continue }
            candidates.push(ValkyrieMemberCandidate { signature: symbol, inherited: None })
            self._prof_candidate_hits = self._prof_candidate_hits + 1
        }
        if valkyrie_function_form_is_ordinary(form) {
            cursor = self._symbol_index.lookup(method_name)
            while cursor >= 0 {
                let symbol: ValkyrieFunctionSymbol = self._symbols⁅cursor as usize⁆
                cursor = self._symbol_next⁅cursor as usize⁆
                if symbol.owner_type.length() > 0 || !self.receiver_form_visible(symbol, arity, form) { continue }
                let pattern: TypeId = self.candidate_signature(symbol, None).parameters⁅0⁆
                if self.match_receiver(symbol, pattern, identity) { candidates.push(ValkyrieMemberCandidate { signature: symbol, inherited: None }) }
            }
        }
        cursor = self.impl_head(identity)
        while cursor >= 0 {
            let position: usize = cursor as usize
            let entry: IndexedImplementation = self._impl_entries⁅position⁆
            cursor = self._impl_next⁅position⁆
            if entry.protocol.is_none() { continue }
            let protocol: TypeDeclId = entry.protocol.unwrap()
            match self.bind_implementation(position, protocol, identity) {
                case Some(bound): self.collect_trait_members(entry.origin, protocol.value as i64, method_name, arity, bound, form, false, candidates)
                case None: ()
            }
        }
        return candidates
    }

    # A result can constrain a nested receiver only when its visible signature
    # preserves that receiver. Keep the identity in its original binding scope.
    micro receiver_result_hint(mut self, method_name: utf8, arity: usize, required_form: ValkyrieFunctionForm,
        projected: Option<TypeId>) -> Option<TypeId> {
        let actual: TypeId = match projected {
            case Some(id): id
            case None:
                if self._expected_type_hint.length() == 0 { return None }
                self.hir_type_id(self._expected_type_hint)
        }
        if !type_table_is_closed(self._hir_types, actual) { return None }
        let candidates: ArrayList<ValkyrieMemberCandidate> = self.visible_receiver_methods(actual, method_name, arity, required_form)
        if candidates.length() != 1 { return None }
        let symbol: ValkyrieFunctionSymbol = candidates⁅0⁆.signature
        let signature: OpenSignature = self.candidate_signature(symbol, candidates⁅0⁆.inherited)
        if signature.parameters⁅0⁆.value == signature.result.value { return Some(actual) }
        return None
    }

    # Probe identities only. A result constraint on the owner survives an
    # empty argument list, untyped siblings, and competing wider domains.
    # A different owner may be inferred from an informative argument or the
    # declaration's result, never solely from a matching method name.
    micro constrained_receiver(mut self, receiver_id: i32, method_name: utf8,
        form: ValkyrieFunctionForm, arguments: [ValkyrieCheckedType], span: ValkyrieSpan, projected: Option<TypeId>) -> ValkyrieCheckedType {
        let mut context: ValkyrieCheckedType = valkyrie_type_syntax("")
        let mut result: Option<TypeId> = projected
        if result.is_none() && self._expected_type_hint.length() > 0 {
            let expected: TypeId = self.hir_type_id(self._expected_type_hint)
            if type_table_is_closed(self._hir_types, expected) { result = Some(expected) }
        }
        if result.is_some() && self.literal_has_domain(receiver_id, result.unwrap()) {
            context = ValkyrieCheckedType { syntax: type_table_display(self._hir_types, result.unwrap()), identity: result }
        }
        let mut informed: bool = false
        let mut actual: ArrayList<Option<TypeId>> = ArrayList::new(arguments.length())
        let mut index: usize = 0
        while index < arguments.length() {
            let ty: ValkyrieCheckedType = arguments⁅index⁆
            if ty.identity.is_some() || ty.syntax.length() > 0 {
                actual.push(Some(self.checked_id(ty)))
                informed = true
            } else { actual.push(None) }
            index = index + 1
        }
        if !informed && result.is_none() { return context }
        let mut hint: ValkyrieCheckedType = valkyrie_type_syntax("")
        let mut candidates: ArrayList<ValkyrieMemberCandidate> = ArrayList::new(0)
        let mut has_defaults: bool = false
        let mut cursor: i64 = self._symbol_index.lookup(method_name)
        while cursor >= 0 {
            let symbol: ValkyrieFunctionSymbol = self._symbols⁅cursor as usize⁆
            cursor = self._symbol_next⁅cursor as usize⁆
            if self.trait_member_template(symbol.module_index, symbol.function_index) {
                let member: ValkyrieFunction = self._modules⁅symbol.module_index⁆.functions⁅symbol.function_index⁆
                if member.has_body && self.accepts_member_form(member, form) { has_defaults = true }
            }
            else if self.receiver_form_visible(symbol, arguments.length(), form) {
                candidates.push(ValkyrieMemberCandidate { signature: symbol, inherited: None })
            }
        }
        # A protocol body is a candidate only through a visible, applicable
        # implementation. Use the same override filter as ordinary lookup.
        if has_defaults {
            let mut position: usize = 0
            while position < self._model_impls.length() {
                let current: usize = self._model_impls⁅position⁆
                let entry: IndexedImplementation = self._impl_entries⁅current⁆
                position = position + 1
                if !self.literal_has_domain(receiver_id, entry.owner) { continue }
                let protocol: TypeDeclId = entry.protocol.unwrap()
                match self.bind_implementation(current, protocol, entry.owner) {
                    case Some(bound): self.collect_trait_members(entry.origin, protocol.value as i64, method_name, arguments.length(), bound, form, false, candidates)
                    case None: ()
                }
            }
        }
        let mut position: usize = 0
        while position < candidates.length() {
            let item: ValkyrieMemberCandidate = candidates⁅position⁆
            position = position + 1
            let candidate: ValkyrieFunctionSymbol = item.signature
            let signature: OpenSignature = self.candidate_signature(candidate, item.inherited)
            let mut slots: [Option<TypeId>] = valkyrie_empty_type_slots(candidate.type_parameters.length())
            if result.is_some() {
                let output: TypeId = signature.result
                if !informed && !type_table_is_closed(self._hir_types, output) { continue }
                if !self.unify_signature(output, result.unwrap(), slots) { continue }
            }
            let mut i: usize = 0
            while i < arguments.length() {
                if actual⁅i⁆.is_some() {
                    let param: TypeId = signature.parameters⁅i + 1⁆
                    if !self.unify_signature(param, actual⁅i⁆.unwrap(), slots) { break }
                }
                i = i + 1
            }
            if i < arguments.length() { continue }
            let owner: TypeId = match self.project_argument(signature.parameters⁅0⁆, candidate.declaration_id as u32, slots) {
                case Some(ty): ty
                case None: continue
            }
            if !self.literal_has_domain(receiver_id, owner) { continue }
            if hint.identity.is_some() && hint.identity.unwrap().value != owner.value {
                self.ambiguous_member(method_name, self._expected_type_hint, span)
                return valkyrie_type_syntax("")
            }
            if hint.identity.is_none() { hint = ValkyrieCheckedType { syntax: type_table_display(self._hir_types, owner), identity: Some(owner) } }
        }
        if hint.identity.is_some() { return hint }
        return context
    }

    micro check_member_call(
        mut self,
        call_expr_id: i32,
        callee_expr_id: i32,
        receiver_id: i32,
        method_name: utf8,
        argument_ids: [i32],
        span: ValkyrieSpan,
        required_form: ValkyrieFunctionForm,
        projected: Option<TypeId>
    ) -> utf8 {
        self._prof_method_count = self._prof_method_count + 1
        let mut receiver: ValkyrieCheckedType = valkyrie_type_syntax("")
        let mut checked: [ValkyrieCheckedType] = []
        if self.pending_number(receiver_id) {
            # A result constraint on a comparison does not constrain either
            # numeric operand. An informative sibling can constrain the owner.
            let mut inputs: ArrayList<ValkyrieCheckedType> = ArrayList::new(argument_ids.length())
            let mut i: usize = 0
            while i < argument_ids.length() {
                let argument: i32 = argument_ids⁅i⁆
                if self.pending_number(argument) { inputs.push(valkyrie_type_syntax("")) }
                else {
                    let syntax: utf8 = self.check_with_hint(argument, "")
                    if self._failed { return "" }
                    inputs.push(self.checked_result(argument, syntax))
                }
                i = i + 1
            }
            checked = inputs.to_array()
            receiver = self.constrained_receiver(receiver_id, method_name, required_form, checked, span, projected)
            if self._failed { return "" }
        }
        let deferred: bool = receiver.identity.is_some()
        if !deferred {
            let expected: Option<TypeId> = self.receiver_result_hint(method_name, argument_ids.length(), required_form, projected)
            let ty: utf8 = self.check_bound_argument(receiver_id, "", expected)
            if self._failed { return "" }
            receiver = self.checked_result(receiver_id, ty)
        }
        if valkyrie_function_form_is_ordinary(required_form) {
            match self.bind_struct_field(receiver, method_name) {
                case Some(bound):
                    let field_id: TypeId = self.checked_id(bound.field_type)
                    match type_table_function(self._hir_types, field_id) {
                        case Some(signature):
                            if deferred {
                                self.check_bound_argument(receiver_id, receiver.syntax, receiver.identity)
                                if self._failed { return "" }
                            }
                            self.record_field_projection(callee_expr_id, bound)
                            return self.check_indirect_call(call_expr_id, method_name, signature, argument_ids, checked)
                        case None: ()
                    }
                case None:
                    ()
            }
        }
        let binding: ValkyrieMemberBinding = match self.bind_member(receiver, method_name, required_form, argument_ids, checked, span) {
            case Some(bound): bound
            case None: return ""
        }
        # No evaluator has proved a replacement for this invocation. The
        # selected instance must receive a representable ordinary argument.
        if deferred {
            self.check_bound_argument(receiver_id, receiver.syntax, receiver.identity)
            if self._failed { return "" }
        }
        self.bind_call_declaration(call_expr_id as usize, binding.declaration.index as i32)
        self._method_receivers⁅call_expr_id as usize⁆ = receiver_id
        self.set_checked_type(call_expr_id, binding.result_type)
        return binding.result_type.syntax
    }

    micro ambiguous_member(mut self, method: utf8, receiver: utf8, span: ValkyrieSpan) -> unit {
        self.fail_at_with_arguments(Typecheck, "valkyrie.typecheck.ambiguous_method", "", [
            DiagnosticArgument { name: "receiver", value: receiver },
            DiagnosticArgument { name: "method", value: method }
        ], self._current_module, span)
    }

    # A checked operand has a type but need not occupy a syntax expression slot.
    micro bind_member(mut self, operand: ValkyrieCheckedType, method_name: utf8,
        required_form: ValkyrieFunctionForm, argument_ids: [i32], checked_types: [ValkyrieCheckedType], span: ValkyrieSpan
    ) -> Option<ValkyrieMemberBinding> {
        let receiver_type: utf8 = operand.syntax
        let identity: TypeId = self.checked_id(operand)
        let candidates: ArrayList<ValkyrieMemberCandidate> = self.visible_receiver_methods(identity, method_name, argument_ids.length(), required_form)
        if candidates.length() == 0 {
            self.fail_at_with_arguments(
                Typecheck,
                "valkyrie.typecheck.unresolved_method",
                "",
                [
                    DiagnosticArgument { name: "receiver", value: receiver_type },
                    DiagnosticArgument { name: "method", value: method_name }
                ],
                self._current_module,
                span
            )
            return None
        }
        if candidates.length() == 1 {
            let hint: ValkyrieFunctionSymbol = candidates⁅0⁆.signature
            let signature: OpenSignature = self.candidate_signature(hint, candidates⁅0⁆.inherited)
            self.check_call_arguments(argument_ids, checked_types, hint, signature, Some(identity), [], None)
        } else { self.check_overload_inputs(argument_ids, checked_types) }
        if self._failed { return None }
        let mut selected_operands: [TypeId] = []
        let mut selected_default: Option<ValkyrieDefaultCandidate> = None
        let mut selected: i32 = -1
        let mut selected_match: ValkyrieCandidateMatch = valkyrie_no_candidate()
        let mut candidate_pos: usize = 0
        while candidate_pos < candidates.length() {
            let candidate: ValkyrieMemberCandidate = candidates⁅candidate_pos⁆
            let operands: [TypeId] = match self.overload_operands(candidate.signature, candidate.inherited, Some(identity), argument_ids, checked_types, []) {
                case Some(values): values
                case None:
                    candidate_pos = candidate_pos + 1
                    continue
            }
            let outcome: ValkyrieCandidateMatch = self.match_candidate(candidate.signature, operands, None, [], candidates.length() == 1, candidate.inherited)
            if self._failed { return None }
            if outcome.ok {
                if selected < 0 {
                    selected_default = candidate.inherited
                    selected = candidate.signature.declaration_id
                    selected_match = outcome
                    selected_operands = operands
                }
                else {
                    self.ambiguous_member(method_name, receiver_type, span)
                    return None
                }
            }
            candidate_pos = candidate_pos + 1
        }
        if selected < 0 {
            self.fail_at_with_arguments(
                Typecheck,
                "valkyrie.typecheck.method_call_args",
                "",
                [
                    DiagnosticArgument { name: "receiver", value: receiver_type },
                    DiagnosticArgument { name: "method", value: method_name }
                ],
                self._current_module,
                span
            )
            return None
        }
        self.commit_numbers(argument_ids, selected_operands)
        if self._failed { return None }
        let chosen: ValkyrieFunctionSymbol = self._symbols⁅selected as usize⁆
        let method_declaration: i32 = self.close_member(chosen, identity, selected_default, selected_match)
        if method_declaration < 0 {
            self.fail_at_with_arguments(Typecheck, "valkyrie.typecheck.unresolved_method", "", [
                DiagnosticArgument { name: "receiver", value: receiver_type },
                DiagnosticArgument { name: "method", value: method_name }
            ], self._current_module, span)
            return None
        }
        return Some(ValkyrieMemberBinding {
            declaration: DeclarationId { index: method_declaration as usize },
            result_type: ValkyrieCheckedType { syntax: selected_match.return_type, identity: selected_match.result_identity }
        })
    }

    micro close_member(mut self, chosen: ValkyrieFunctionSymbol, identity: TypeId,
        inherited: Option<ValkyrieDefaultCandidate>, selected: ValkyrieCandidateMatch) -> i32 {
        match inherited {
            case Some(proof):
                let instance: ValkyrieSpecializedTarget = self.specialize_default_target(chosen, identity, proof, selected)
                return instance.declaration
            case None:
                if chosen.type_parameters.length() == 0 { return chosen.declaration_id }
                let instance: ValkyrieSpecializedTarget = self.specialize_target(chosen, Some(identity), selected)
                return instance.declaration
        }
    }

    micro try_associated_call(
        mut self,
        call_expr_id: i32,
        call_name: utf8,
        call_prefix: utf8,
        argument_ids: [i32],
        explicit_types: [utf8],
        projected: Option<TypeId>,
        span: ValkyrieSpan
    ) -> utf8 {
        if call_prefix.length() == 0 {
            return ""
        }
        let effective_prefix: utf8 = if valkyrie_type_is_self(call_prefix) && self._current_owner_type.length() > 0 {
            self._current_owner_type
        }
        else {
            call_prefix
        }
        let mut candidate_indices: ArrayList<i32> = ArrayList::new(4)
        let prefix_owner: TypeId = self.hir_type_id(effective_prefix)
        if !type_table_is_closed(self._hir_types, prefix_owner) { return "" }
        let mut method_cursor: i64 = self.method_candidates_head(prefix_owner, call_name)
        while method_cursor >= 0 {
            let symbol_index: usize = self._method_entries⁅method_cursor as usize⁆.declaration.index
            self._prof_candidate_visits = self._prof_candidate_visits + 1
            let symbol: ValkyrieFunctionSymbol = self._symbols⁅symbol_index⁆
            if symbol.param_types.length() == argument_ids.length() && self.method_candidate_has_form(symbol, Ordinary)
                && self.symbol_visible_from(symbol, self._current_module) {
                self._prof_candidate_hits = self._prof_candidate_hits + 1
                candidate_indices.push(symbol_index as i32)
            }
            method_cursor = self._method_next⁅method_cursor as usize⁆
        }
        if candidate_indices.length() == 0 {
            return ""
        }
        let argument_types: [utf8] = self.check_named_arguments(candidate_indices, argument_ids, explicit_types, projected)
        if self._failed { return "" }
        let mut expected: Option<TypeId> = projected
        if expected.is_none() && self._expected_type_hint.length() > 0 {
            expected = Some(self.hir_type_id(self._expected_type_hint))
        }
        let context: AssociatedCallContext = AssociatedCallContext { owner: prefix_owner, expected: expected }
        let mut selected_operands: [TypeId] = []
        let mut selected: i32 = -1
        let mut selected_match: ValkyrieCandidateMatch = valkyrie_no_candidate()
        let mut candidate_pos: usize = 0
        while candidate_pos < candidate_indices.length() {
            let candidate: ValkyrieFunctionSymbol = self._symbols⁅candidate_indices⁅candidate_pos⁆ as usize⁆
            let operands: [TypeId] = match self.overload_operands(candidate, None, None, argument_ids, [], explicit_types) {
                case Some(values): values
                case None:
                    candidate_pos = candidate_pos + 1
                    continue
            }
            let outcome: ValkyrieCandidateMatch = self.match_candidate(candidate, operands, Some(context), explicit_types, candidate_indices.length() == 1, None)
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
                        "valkyrie.typecheck.ambiguous_associated_call",
                        "",
                        [
                            DiagnosticArgument { name: "prefix", value: call_prefix },
                            DiagnosticArgument { name: "name", value: call_name }
                        ],
                        self._current_module,
                        span
                    )
                    return ""
                }
            }
            candidate_pos = candidate_pos + 1
        }
        if selected < 0 {
            self.fail_at_with_arguments(
                Typecheck,
                "valkyrie.typecheck.associated_call_args",
                "",
                [
                    DiagnosticArgument { name: "prefix", value: call_prefix },
                    DiagnosticArgument { name: "name", value: call_name }
                ],
                self._current_module,
                span
            )
            return ""
        }
        self.commit_numbers(argument_ids, selected_operands)
        if self._failed { return "" }
        let chosen: ValkyrieFunctionSymbol = self._symbols⁅selected as usize⁆
        let resolved_prefix: utf8 = effective_prefix
        let mut target_declaration: i32 = chosen.declaration_id
        if chosen.type_parameters.length() > 0 {
            let instance: ValkyrieSpecializedTarget = self.specialize_target(chosen, selected_match.owner_identity, selected_match)
            if instance.declaration < 0 {
                self.fail_at_with_arguments(Typecheck, "valkyrie.typecheck.generic_specialization_failed", "",
                    [DiagnosticArgument { name: "callee", value: chosen.symbol }], self._current_module, span)
                return ""
            }
            target_declaration = instance.declaration
        }
        self.bind_call_declaration(call_expr_id as usize, target_declaration)
        let return_type: utf8 = self.valkyrie_substitute_type(selected_match.return_type, ["Self"], [resolved_prefix])
        self.set_checked_type(call_expr_id, ValkyrieCheckedType { syntax: return_type, identity: selected_match.result_identity })
        return return_type
    }

}
