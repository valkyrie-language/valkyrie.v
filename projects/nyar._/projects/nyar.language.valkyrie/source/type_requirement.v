namespace nyar.language.valkyrie;

using nyar.language.valkyrie;
using nyar.language.valkyrie.type_table;
using std.collection.{ArrayList};
using std.data.text.valkyrie;
using std.types.{Option, Some, None};

structure BoundImplementation {
    environment: ValkyrieInstanceBindings
    arguments: [TypeId]
    associated: [utf8]
}
imply BoundImplementation {
    micro associated_type(self, name: utf8) -> Option<TypeId> {
        let position: i32 = valkan_string_list_index(self.associated, name)
        if position < 0 || self.associated.length() > self.arguments.length() { return None }
        let start: usize = self.arguments.length() - self.associated.length()
        return Some(self.arguments⁅start + position as usize⁆)
    }
}

imply ValkyrieAnalyzer {
    # Match the owner in the implementation's environment, never by the display
    # of a receiver imported from another package or an earlier substitution.
    micro bind_implementation(mut self, candidate: usize, trait_id: TypeDeclId, actual: TypeId) -> Option<BoundImplementation> {
        let entry: ValkyrieTraitImplIndexEntry = self._impl_entries⁅candidate⁆
        let scope: usize = entry.module_index
        if !self.package_target_allowed(self._current_module, scope) { return None }
        let offered: ValkyrieTraitImpl = self._modules⁅scope⁆.trait_impls⁅entry.impl_index⁆
        let names: [utf8] = self.owner_binders(offered.owner_type, scope)
        if self.trait_slot(offered.trait_name, scope, names) != trait_id.value as i64 { return None }
        let open: ValkyrieInstanceBindings = self.open_type_parameters(names, Implementation, candidate as u32)
        let pattern: TypeId = self.bind_type_syntax(offered.owner_type, scope, Some(open))
        let mut slots: [Option<TypeId>] = valkyrie_empty_type_slots(names.length())
        if !self.unify_signature(pattern, actual, slots) { return None }
        let mut ids: ArrayList<TypeId> = ArrayList::new(names.length())
        let mut i: usize = 0
        while i < slots.length() {
            if slots⁅i⁆.is_none() { return None }
            ids.push(slots⁅i⁆.unwrap())
            i = i + 1
        }
        let bound: ValkyrieInstanceBindings = ValkyrieInstanceBindings {
            parameters: names, arguments: ids.to_array(), projection_owner: Some(pattern), receiver: Some(actual)
        }
        let origin: ValkyrieTypeIndexEntry = self._type_entries⁅trait_id.value as usize⁆
        let protocol: ValkyrieTrait = self._modules⁅origin.module_index⁆.traits⁅origin.decl_index⁆
        let positional: [utf8] = valkyrie_type_arguments(self.resolve_alias_in(offered.trait_name, scope))
        if positional.length() != protocol.type_parameters.length() || offered.assoc_names.length() != protocol.assoc_names.length() { return None }
        let mut values: ArrayList<TypeId> = ArrayList::new(1 + positional.length() + protocol.assoc_names.length())
        values.push(actual)
        i = 0
        while i < positional.length() {
            let arg: TypeId = self.bind_type_syntax(positional⁅i⁆, scope, Some(bound))
            if !type_table_is_closed(self._hir_types, arg) { return None }
            values.push(arg)
            i = i + 1
        }
        i = 0
        while i < protocol.assoc_names.length() {
            let j: i32 = valkan_string_list_index(offered.assoc_names, protocol.assoc_names⁅i⁆)
            if j < 0 || j as usize >= offered.assoc_types.length() { return None }
            let arg: TypeId = self.bind_type_syntax(offered.assoc_types⁅j as usize⁆, scope, Some(bound))
            if !type_table_is_closed(self._hir_types, arg) { return None }
            values.push(arg)
            i = i + 1
        }
        return Some(BoundImplementation { environment: bound, arguments: values.to_array(), associated: protocol.assoc_names })
    }

    micro match_type_requirement(mut self, candidate: usize, requirement: TypeRequirement,
        actual: TypeId, expected: [TypeId]) -> Option<BoundImplementation> {
        let proof: BoundImplementation = match self.bind_implementation(candidate, requirement.protocol, actual) {
            case Some(value): value
            case None: return None
        }
        let mut i: usize = 0
        while i < expected.length() {
            let position: usize = requirement.positions⁅i⁆
            if proof.arguments⁅position⁆.value != expected⁅i⁆.value { return None }
            i = i + 1
        }
        return Some(proof)
    }

    micro prove_type_requirement(mut self, requirement: TypeRequirement, environment: ValkyrieInstanceBindings,
        origin: usize, span: ValkyrieSpan) -> Option<ValkyrieConstraintEvidence> {
        let actual: TypeId = environment.arguments⁅requirement.parameter⁆
        let mut args: ArrayList<TypeId> = ArrayList::new(requirement.syntax.arguments.length())
        let mut i: usize = 0
        while i < requirement.syntax.arguments.length() {
            let arg: TypeId = self.bind_type_syntax(requirement.syntax.arguments⁅i⁆.ty, origin, Some(environment))
            if !type_table_is_closed(self._hir_types, arg) {
                self.fail_at_with_arguments(Bind, "valkyrie.bind.invalid_type_requirement", "", [], origin, requirement.syntax.span)
                return None
            }
            args.push(arg)
            i = i + 1
        }
        let expected: [TypeId] = args.to_array()
        let mut selected: Option<ValkyrieTraitImplIndexEntry> = None
        let mut chosen: Option<ValkyrieInstanceBindings> = None
        let mut cursor: i64 = self.impl_head(actual)
        while cursor >= 0 {
            i = cursor as usize
            cursor = self._impl_next⁅i⁆
            match self.match_type_requirement(i, requirement, actual, expected) {
                case Some(bound):
                    if selected.is_some() {
                        self.application_failure("valkyrie.typecheck.ambiguous_constraint", requirement, actual, span)
                        return None
                    }
                    selected = Some(self._impl_entries⁅i⁆)
                    chosen = Some(bound.environment)
                case None: ()
            }
        }
        if selected.is_none() {
            self.application_failure("valkyrie.typecheck.unsatisfied_constraint", requirement, actual, span)
            return None
        }
        let entry: ValkyrieTraitImplIndexEntry = selected.unwrap()
        let offered: ValkyrieTraitImpl = self._modules⁅entry.module_index⁆.trait_impls⁅entry.impl_index⁆
        self.check_application_syntax(offered.trait_name, entry.module_index, chosen, span)
        i = 0
        while i < offered.assoc_types.length() && !self._failed {
            self.check_application_syntax(offered.assoc_types⁅i⁆, entry.module_index, chosen, span)
            i = i + 1
        }
        if self._failed { return None }
        return Some(ValkyrieConstraintEvidence {
            parameter_index: requirement.parameter as i32, trait_declaration: requirement.protocol, implementation: selected.unwrap()
        })
    }

    micro application_failure(mut self, code: utf8, requirement: TypeRequirement, actual: TypeId, span: ValkyrieSpan) -> unit {
        self.fail_at_with_arguments(Typecheck, code, "", [
            DiagnosticArgument { name: "trait", value: requirement.syntax.trait_name },
            DiagnosticArgument { name: "type", value: type_table_display(self._hir_types, actual) }
        ], self._current_module, span)
    }
}
