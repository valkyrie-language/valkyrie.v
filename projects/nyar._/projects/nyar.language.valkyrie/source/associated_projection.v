namespace nyar.language.valkyrie;

using nyar.language.valkyrie;
using nyar.language.valkyrie.type_table;
using std.collection.{ArrayList};
using std.data.text.valkyrie;
using std.types.{Option, Some, None};

structure ProjectionObligation {
    owner: TypeId
    requirement: usize
    member: usize
}

imply ValkyrieAnalyzer {
    # The implementation may rename or permute the owner's type parameters.
    # Only the parameter in the bound owner pattern identifies a requirement.
    micro bind_associated_path(mut self, syntax: utf8, env: ValkyrieInstanceBindings) -> Option<TypeId> {
        let path: utf8 = valkyrie_normalize_separators(syntax)
        let split: i32 = valkyrie_last_separator_index(path)
        if split <= 0 { return None }
        let parameter: i32 = valkan_string_list_index(env.parameters, path.slice(0, split as usize))
        if parameter < 0 { return None }
        let name: utf8 = valkyrie_type_last_segment(path)
        let pattern: TypeRecord = self._hir_types.records⁅env.projection_owner.unwrap().value as usize⁆
        match pattern.kind {
            case Nominal: ()
            else: return Some(type_table_error(self._hir_types, syntax))
        }
        let params: TypeParameters = self._applications.declarations⁅pattern.declaration.value as usize⁆
        let receiver: TypeId = env.receiver.unwrap()
        let actual: TypeRecord = self._hir_types.records⁅receiver.value as usize⁆
        if pattern.child_ids.length() != params.names.length() || actual.child_ids.length() != params.names.length() {
            return Some(type_table_error(self._hir_types, syntax))
        }
        let mut selected: Option<ProjectionObligation> = None
        let mut i: usize = 0
        while i < params.requirements.length() {
            let requirement: TypeRequirement = params.requirements⁅i⁆
            let subject: TypeRecord = self._hir_types.records⁅pattern.child_ids⁅requirement.parameter⁆ as usize⁆
            match subject.kind {
                case Parameter:
                    if subject.parameter_index == parameter as u32 {
                        let entry: ValkyrieTypeIndexEntry = self._type_entries⁅requirement.protocol.value as usize⁆
                        let protocol: ValkyrieTrait = self._modules⁅entry.module_index⁆.traits⁅entry.decl_index⁆
                        let slot: i32 = valkan_string_list_index(protocol.assoc_names, name)
                        if slot >= 0 {
                            if selected.is_some() { return Some(type_table_error(self._hir_types, syntax)) }
                            selected = Some(ProjectionObligation { owner: receiver, requirement: i, member: slot as usize })
                        }
                    }
                else: ()
            }
            i = i + 1
        }
        if selected.is_none() { return Some(type_table_error(self._hir_types, syntax)) }
        let key: ProjectionObligation = selected.unwrap()
        let requirement: TypeRequirement = params.requirements⁅key.requirement⁆
        if !type_table_is_closed(self._hir_types, receiver) {
            let children: [u32] = [receiver.value]
            let record: TypeRecord = TypeRecord {
                kind: TypeKind::AssociatedProjection, declaration: requirement.protocol,
                child_ids: children, parameter_index: key.member as u32,
                binder_kind: TypeBinderKind::Implementation, binder_id: key.requirement as u32,
                mutable: false, writable_params: [], tuple_labels: [], unknown_token: 0, display: syntax
            }
            let projected: TypeId = type_table_intern(self._hir_types, record)
            return Some(projected)
        }
        let depth: usize = self._applications.projections.length()
        i = 0
        while i < depth {
            let active: ProjectionObligation = self._applications.projections⁅i⁆
            if active.owner.value == receiver.value && active.requirement == key.requirement && active.member == key.member {
                return Some(type_table_error(self._hir_types, syntax))
            }
            i = i + 1
        }
        self._applications.projections.push(key)
        let result: Option<TypeId> = self.project_associated_type(actual, params, requirement, name)
        self._applications.projections.truncate(depth)
        if result.is_none() { return Some(type_table_error(self._hir_types, syntax)) }
        return result
    }

    micro project_associated_type(mut self, owner: TypeRecord, params: TypeParameters,
        requirement: TypeRequirement, name: utf8) -> Option<TypeId> {
        let mut args: ArrayList<TypeId> = ArrayList::new(owner.child_ids.length())
        let mut i: usize = 0
        while i < owner.child_ids.length() {
            args.push(TypeId { value: owner.child_ids⁅i⁆ })
            i = i + 1
        }
        let scope: usize = self._type_entries⁅owner.declaration.value as usize⁆.module_index
        let env: ValkyrieInstanceBindings = ValkyrieInstanceBindings {
            parameters: params.names, arguments: args.to_array(), projection_owner: None, receiver: None
        }
        let subject: TypeId = env.arguments⁅requirement.parameter⁆
        let mut expected: ArrayList<TypeId> = ArrayList::new(requirement.syntax.arguments.length())
        i = 0
        while i < requirement.syntax.arguments.length() {
            let arg: TypeId = self.bind_type_syntax(requirement.syntax.arguments⁅i⁆.ty, scope, Some(env))
            if !type_table_is_closed(self._hir_types, arg) { return None }
            expected.push(arg)
            i = i + 1
        }
        let mut selected: Option<BoundImplementation> = None
        let mut cursor: i64 = self.impl_head(subject)
        while cursor >= 0 {
            let candidate: usize = cursor as usize
            cursor = self._impl_next⁅candidate⁆
            match self.match_type_requirement(candidate, requirement, subject, expected.to_array()) {
                case Some(proof):
                    if selected.is_some() { return None }
                    selected = Some(proof)
                case None: ()
            }
        }
        if selected.is_none() { return None }
        return selected.unwrap().associated_type(name)
    }
}
