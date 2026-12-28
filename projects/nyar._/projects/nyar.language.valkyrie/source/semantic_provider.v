namespace nyar.language.valkyrie;

using nyar.language.valkyrie;
using nyar.language.valkyrie.hir.{DeclarationId};
using nyar.language.valkyrie.type_table;
using std.collection.{ArrayList};
using std.data.text.valkyrie;
using std.types.{Option, Some, None};

# The parser preserves :: inside a Name and uses Field for a dotted selection.
# Read only name segments. Calls, instantiation and arbitrary receivers are invalid.
micro declaration_reference(module: ValkyrieModule, expression: i32) -> [utf8] {
    if expression < 0 || expression as usize >= module.expressions.length() { return [] }
    let node: ValkyrieExpression = module.expressions⁅expression as usize⁆
    if !valkyrie_function_form_is_ordinary(node.form) { return [] }
    match node.kind {
        case Name { path, applied_types }:
            if applied_types.length() != 0 || path.length() == 0 { return [] }
            return path.split("::")
        case Field { object, field }:
            let parts: [utf8] = declaration_reference(module, object)
            if parts.length() == 0 || field.length() == 0 { return [] }
            let mut result: ArrayList<utf8> = ArrayList::new(parts.length() + 1)
            let mut i: usize = 0
            while i < parts.length() {
                result.push(parts⁅i⁆)
                i = i + 1
            }
            result.push(field)
            return result.to_array()
        else: return []
    }
}

imply ValkyrieAnalyzer {
    micro contract_in_scope(self, origin: usize, scope: ReferenceScope, parts: [utf8], item: ValkyrieFunctionSymbol) -> bool {
        if parts.length() == 1 { return item.owner_type.length() == 0 && self.symbol_allowed_for_unqualified(item, origin) }
        if !self.package_target_allowed(origin, item.module_index) { return false }
        let ns: [utf8] = item.namespace_name.split(".")
        let mut start: usize = 0
        if scope.consumed > 0 {
            if scope.package_id != self._unit_package_ids⁅item.module_index⁆ { return false }
            let owner_parts: [utf8] = item.package_name.split(".")
            if owner_parts.length() > ns.length() { return false }
            while start < owner_parts.length() {
                if owner_parts⁅start⁆ != ns⁅start⁆ { return false }
                start = start + 1
            }
        }
        let mut pos: usize = scope.consumed
        while start < ns.length() {
            if pos + 1 >= parts.length() || ns⁅start⁆ != parts⁅pos⁆ { return false }
            pos = pos + 1
            start = start + 1
        }
        let decl: ValkyrieFunction = self._modules⁅item.module_index⁆.functions⁅item.function_index⁆
        if decl.owner_type.length() == 0 { return pos + 1 == parts.length() }
        return pos + 2 == parts.length() && valkyrie_type_base(decl.owner_type) == parts⁅pos⁆
    }

    micro bind_provider(mut self, parts: [utf8], implementation: i32, span: ValkyrieSpan) -> unit {
        let provider: ValkyrieFunctionSymbol = self._symbols⁅implementation as usize⁆
        let origin: usize = provider.module_index
        let scope: ReferenceScope = self.reference_scope(origin, parts, parts.length() - 1)
        let name: utf8 = parts⁅parts.length() - 1⁆
        let mut cursor: i64 = self._symbol_index.lookup(name)
        let mut selected: Option<i32> = None
        let mut representations: [ProviderSlotRepresentation] = []
        let mut found: bool = false
        let mut ambiguous: bool = scope.ambiguous
        while cursor >= 0 && !ambiguous {
            let item: ValkyrieFunctionSymbol = self._symbols⁅cursor as usize⁆
            cursor = self._symbol_next⁅cursor as usize⁆
            if item.implementation.is_none() || !item.implementation.unwrap().is_contract()
                || !self.contract_in_scope(origin, scope, parts, item) { continue }
            found = true
            let signature: Option<[ProviderSlotRepresentation]> = self.provider_representation_signature(item, provider)
            if signature.is_none() { continue }
            if selected.is_some() { ambiguous = true }
            else {
                selected = Some(item.declaration_id)
                representations = signature.unwrap()
            }
        }
        let args: [DiagnosticArgument] = [DiagnosticArgument { name: "callee", value: name }]
        if ambiguous {
            self.fail_at_with_arguments(Bind, "valkyrie.bind.ambiguous_contract", "", args, origin, span)
        }
        else if !found {
            self.fail_at_with_arguments(Bind, "valkyrie.bind.unresolved_contract", "", args, origin, span)
        }
        else if selected.is_none() {
            self.fail_at_with_arguments(Typecheck, "valkyrie.typecheck.provider_signature", "", args, origin, span)
        }
        else {
            let implementation_decl: ValkyrieFunction = self._modules⁅origin⁆.functions⁅provider.function_index⁆
            let mut bound_index: usize = 0
            while bound_index < implementation_decl.bounds.length() {
                if valkan_string_list_index(provider.type_parameters, implementation_decl.bounds⁅bound_index⁆.parameter) < 0 {
                    self.fail_at_with_arguments(Typecheck, "valkyrie.typecheck.provider_signature", "", args, origin, span)
                    return
                }
                bound_index = bound_index + 1
            }
            let contract: DeclarationId = DeclarationId { index: selected.unwrap() as usize }
            self._demand.add_provider(contract, self._provider_candidates.length())
            self._provider_candidates.push(ProviderCandidate { contract: selected.unwrap(), implementation: implementation,
                origin: span, representations: representations })
        }
    }

    micro provider_representation_signature(mut self, contract: ValkyrieFunctionSymbol,
        provider: ValkyrieFunctionSymbol) -> Option<[ProviderSlotRepresentation]> {
        if self.provider_signature_matches(contract, provider) { return Some([]) }
        if self._type_hosts.candidates.length() == 0 || contract.type_parameters.length() != provider.type_parameters.length()
            || contract.owner_type.length() != 0 || provider.owner_type.length() != 0
            || contract.param_types.length() != provider.param_types.length() { return None }
        if provider.implementation.is_none() || !provider.implementation.unwrap().has_body() { return None }
        let required: ValkyrieFunction = self._modules⁅contract.module_index⁆.functions⁅contract.function_index⁆
        let offered: ValkyrieFunction = self._modules⁅provider.module_index⁆.functions⁅provider.function_index⁆
        # Compare bound signatures in one parameter environment. Both names at
        # position i refer to the contract binder's slot i in this comparison.
        let mut slots: ArrayList<TypeId> = ArrayList::new(contract.type_parameters.length())
        while slots.length() < contract.type_parameters.length() {
            let position: usize = slots.length()
            slots.push(type_table_intern(self._hir_types, TypeRecord {
                kind: Parameter, child_ids: [], writable_params: [], tuple_labels: [], mutable: false,
                parameter_index: position as u32, binder_kind: FunctionDeclaration,
                binder_id: contract.declaration_id as u32, unknown_token: 0,
                declaration: TypeDeclId { value: 0 }, display: contract.type_parameters⁅position⁆
            }))
        }
        let arguments: [TypeId] = slots.to_array()
        let required_scope: ValkyrieInstanceBindings = ValkyrieInstanceBindings {
            parameters: contract.type_parameters, arguments: arguments, projection_owner: None, receiver: None
        }
        let offered_scope: ValkyrieInstanceBindings = ValkyrieInstanceBindings {
            parameters: provider.type_parameters, arguments: arguments, projection_owner: None, receiver: None
        }
        let mut witnesses: ArrayList<ProviderSlotRepresentation> = ArrayList::new(0)
        let mut i: usize = 0
        while i <= contract.param_types.length() {
            let result_slot: bool = i == contract.param_types.length()
            let left: utf8 = if result_slot { contract.return_type } else { contract.param_types⁅i⁆ }
            let right: utf8 = if result_slot { provider.return_type } else { provider.param_types⁅i⁆ }
            let mutable: bool = !result_slot && required.parameters⁅i⁆.is_mutable
            if !result_slot && mutable != offered.parameters⁅i⁆.is_mutable { return None }
            if !self.same_signature_type(left, right, contract, provider) {
                if mutable || valkyrie_strip_mut_prefix(left) != valkyrie_trim_type_text(left)
                    || valkyrie_strip_mut_prefix(right) != valkyrie_trim_type_text(right) { return None }
                let a: TypeId = self.bind_type_syntax(left, contract.module_index, Some(required_scope))
                let b: TypeId = self.bind_type_syntax(right, provider.module_index, Some(offered_scope))
                if !type_table_kind_is_nominal(self._hir_types, a) || !type_table_kind_is_nominal(self._hir_types, b) { return None }
                let left_type: TypeRecord = self._hir_types.records⁅a.value as usize⁆
                let right_type: TypeRecord = self._hir_types.records⁅b.value as usize⁆
                let mut j: usize = 0
                while j < self._type_hosts.candidates.length() {
                    let item: TypeHostCandidate = self._type_hosts.candidates⁅j⁆
                    if item.matches_types(left_type, right_type) { break }
                    j = j + 1
                }
                if j >= self._type_hosts.candidates.length() || self._type_hosts.candidates⁅j⁆.opaque { return None }
                let shape: Option<ProductShape> = self._hir_types.products⁅right_type.declaration.value as usize⁆
                if shape.is_none() || shape.unwrap().is_class || shape.unwrap().field_count == 0 { return None }
                witnesses.push(ProviderSlotRepresentation { position: i, type_candidate: j })
            }
            i = i + 1
        }
        if witnesses.length() == 0 { return None }
        return Some(witnesses.to_array())
    }

    # FullCheck has no work queue. Each non-generic relation is already closed.
    micro publish_full_check_providers(mut self) -> unit {
        if self._demand.root.is_some() { return }
        let mut index: usize = 0
        while index < self._provider_candidates.length() && !self._failed {
            let relation: ProviderCandidate = self._provider_candidates⁅index⁆
            let contract: DeclarationId = DeclarationId { index: relation.contract as usize }
            if self._symbols⁅contract.index⁆.type_parameters.length() == 0 {
                self.publish_provider_candidate(relation, contract, None)
            }
            index = index + 1
        }
    }

    micro publish_provider_candidates(mut self, contract: DeclarationId, instance: Option<ItemInstanceId>) -> unit {
        let template: DeclarationId = match instance {
            case Some(id): self._instances.records⁅id.index⁆.key.declaration
            case None: contract
        }
        let slots: ArrayList<usize> = match self._demand.providers.get(template.index) {
            case Some(entries): entries
            case None: return
        }
        let mut i: usize = 0
        while i < slots.length() && !self._failed {
            self.publish_provider_candidate(self._provider_candidates⁅slots⁅i⁆⁆, contract, instance)
            i = i + 1
        }
    }

    # Project only the proofs required by this declaration. Equal spelling is
    # insufficient: the binder, trait declaration and its arguments must agree.
    micro provider_evidence(mut self, provider: ValkyrieFunctionSymbol, key: SpecializationInstanceKey) -> Option<[ValkyrieConstraintEvidence]> {
        let bounds: [ValkyrieTypeBound] = self._modules⁅provider.module_index⁆.functions⁅provider.function_index⁆.bounds
        let mut result: ArrayList<ValkyrieConstraintEvidence> = ArrayList::new(bounds.length())
        let mut i: usize = 0
        while i < bounds.length() {
            let param: i32 = valkan_string_list_index(provider.type_parameters, bounds⁅i⁆.parameter)
            if param < 0 { return None }
            match self.contract_proof(key, provider, param, bounds⁅i⁆) {
                case Some(proof): result.push(proof)
                case None: return None
            }
            i = i + 1
        }
        return Some(result.to_array())
    }

    # Positional arguments retain order; associated types are keyed by label.
    micro same_bound_arguments(mut self, left: [ValkyrieBoundArgument], right: [ValkyrieBoundArgument],
        contract: ValkyrieFunctionSymbol, provider: ValkyrieFunctionSymbol) -> bool {
        if left.length() != right.length() { return false }
        let mut positional: usize = 0
        let mut i: usize = 0
        while i < right.length() {
            let arg: ValkyrieBoundArgument = right⁅i⁆
            let mut at: usize = 0
            if arg.label.length() == 0 {
                at = positional
                while at < left.length() && left⁅at⁆.label.length() != 0 { at = at + 1 }
                positional = at + 1
            }
            else {
                let mut earlier: usize = 0
                while earlier < i {
                    if right⁅earlier⁆.label == arg.label { return false }
                    earlier = earlier + 1
                }
                while at < left.length() && left⁅at⁆.label != arg.label { at = at + 1 }
            }
            if at == left.length() || !self.same_signature_type(left⁅at⁆.ty, arg.ty, contract, provider) { return false }
            i = i + 1
        }
        return true
    }

    micro contract_proof(mut self, key: SpecializationInstanceKey, provider: ValkyrieFunctionSymbol,
        param: i32, requirement: ValkyrieTypeBound) -> Option<ValkyrieConstraintEvidence> {
        let contract: ValkyrieFunctionSymbol = self._symbols⁅key.declaration.index⁆
        let bounds: [ValkyrieTypeBound] = self._modules⁅contract.module_index⁆.functions⁅contract.function_index⁆.bounds
        let slot: i64 = self.trait_slot(requirement.trait_name, provider.module_index, provider.type_parameters)
        if slot < 0 { return None }
        # The trailing proofs correspond one-to-one to the declared bounds.
        if key.evidence.length() < bounds.length() { return None }
        let first: usize = key.evidence.length() - bounds.length()
        let mut i: usize = 0
        while i < bounds.length() {
            let proof: ValkyrieConstraintEvidence = key.evidence⁅first + i⁆
            if proof.parameter_index == param && proof.trait_declaration.value == slot as u32
                && self.same_bound_arguments(bounds⁅i⁆.arguments, requirement.arguments, contract, provider) { return Some(proof) }
            i = i + 1
        }
        return None
    }

    micro publish_provider_candidate(mut self, relation: ProviderCandidate, contract: DeclarationId,
        instance: Option<ItemInstanceId>) -> unit {
        let provider: ValkyrieFunctionSymbol = self._symbols⁅relation.implementation as usize⁆
        let mut implementation: DeclarationId = DeclarationId { index: relation.implementation as usize }
        let mut instances: Option<ProviderInstances> = None
        let conditions: ProviderConditions = self.provider_conditions(provider)
        if self._failed { return }
        # Keep the original declaration and conditions for link diagnostics.
        # Without an observed demand, do not reserve a callable or charge a
        # specialization. An unbound template cannot satisfy an active edge.
        if !self._demand.provider_required(conditions) {
            self._closed_providers.push(ValkyrieProviderCandidate {
                contract_id: contract, implementation_id: implementation, instances: None, origin: relation.origin,
                conditions: conditions, representations: relation.representations
            })
            return
        }
        match instance {
            case Some(id):
                let key: SpecializationInstanceKey = self._instances.records⁅id.index⁆.key
                # The declaration pair has already passed positional signature
                # binding. Transfer its closed arguments, not the caller's names.
                let proofs: [ValkyrieConstraintEvidence] = match self.provider_evidence(provider, key) {
                    case Some(verified): verified
                    case None:
                        self.fail_at_with_arguments(Typecheck, "valkyrie.typecheck.provider_signature", "",
                            [DiagnosticArgument { name: "callee", value: provider.symbol }], provider.module_index, relation.origin)
                        return
                }
                let provider_key: SpecializationInstanceKey = SpecializationInstanceKey {
                    declaration: implementation, receiver_type: key.receiver_type,
                    argument_types: key.argument_types, evidence: proofs
                }
                let closed: ValkyrieSpecializedTarget = self.intern_closed_function(provider, provider.type_parameters, provider_key)
                if closed.declaration < 0 || closed.instance.is_none() {
                    if !self._failed {
                        self.fail_at_with_arguments(Typecheck, "valkyrie.typecheck.generic_specialization_failed", "",
                            [DiagnosticArgument { name: "callee", value: provider.symbol }], provider.module_index, relation.origin)
                    }
                    return
                }
                implementation = DeclarationId { index: closed.declaration as usize }
                instances = Some(ProviderInstances { contract: id, implementation: closed.instance.unwrap() })
            case None: ()
        }
        self._closed_providers.push(ValkyrieProviderCandidate {
            contract_id: contract, implementation_id: implementation, instances: instances, origin: relation.origin,
            conditions: conditions, representations: relation.representations
        })
        let mut i: usize = 0
        while i < relation.representations.length() {
            let candidate: TypeHostCandidate = self._type_hosts.candidates⁅relation.representations⁅i⁆.type_candidate⁆
            if !self._demand.provider_required(candidate.conditions) { return }
            let mut j: usize = 0
            while j < self._type_hosts.contracts.length() {
                let item: TypeHostContract = self._type_hosts.contracts⁅j⁆
                if item.declaration.value == candidate.contract.value {
                    if !self._demand.provider_required(item.conditions) { return }
                    break
                }
                j = j + 1
            }
            i = i + 1
        }
        self._demand.request(implementation)
    }
}
