namespace nyar.language.valkyrie;

using nyar.language.valkyrie;
using nyar.language.valkyrie.type_table.{TypeDeclId, TypeRecord};
using std.collection.{ArrayList, HashMap};
using std.data.text.valkyrie;
using std.types.{Option, Some, None};

# Both IDs index the checked module set's type declarations. The site points
# at the attribute; DeclarationOrigins retains the corresponding declaration.
structure TypeHostContract {
    declaration: TypeDeclId
    arity: usize
    is_class: bool
    has_default: bool
    conditions: ProviderConditions
    origin: DeclarationSite
}

structure TypeHostCandidate {
    contract: TypeDeclId
    implementation: TypeDeclId
    parameter_positions: [usize]
    opaque: bool
    conditions: ProviderConditions
    origin: DeclarationSite
}

imply TypeHostCandidate {
    # The records must be nominal types from the same comparison environment.
    micro matches_types(self, required: TypeRecord, offered: TypeRecord) -> bool {
        if required.declaration.value != self.contract.value || offered.declaration.value != self.implementation.value
            || required.child_ids.length() != self.parameter_positions.length()
            || offered.child_ids.length() != self.parameter_positions.length() { return false }
        let mut i: usize = 0
        while i < self.parameter_positions.length() {
            let slot: usize = self.parameter_positions⁅i⁆
            if slot >= required.child_ids.length() || required.child_ids⁅slot⁆ != offered.child_ids⁅i⁆ { return false }
            i = i + 1
        }
        return true
    }
}

structure TypeHostDeclarations {
    contracts: [TypeHostContract]
    candidates: [TypeHostCandidate]
}

micro empty_type_host_declarations() -> TypeHostDeclarations {
    return TypeHostDeclarations { contracts: [], candidates: [] }
}

private structure PendingTypeHost {
    implementation: TypeDeclId
    path: utf8
    opaque: bool
    conditions: ProviderConditions
    origin: DeclarationSite
}

private micro host_role(attr: ValkyrieAttribute) -> bool {
    return attr.name == "host_contract" || attr.name == "host_provider"
}

private micro mark_host_roles(attributes: [ValkyrieAttribute], mut marked: HashMap<usize, bool>) -> unit {
    let mut i: usize = 0
    while i < attributes.length() {
        if host_role(attributes⁅i⁆) { marked.insert(attributes⁅i⁆.span.start, true) }
        i = i + 1
    }
}

# The parser retains attributes even where a declaration has no attribute field.
# Attribute offsets are local to this file and are never declaration identities.
private micro misplaced_host_role(module: ValkyrieModule) -> Option<ValkyrieSpan> {
    let mut first: usize = 0
    while first < module.attributes.length() && !host_role(module.attributes⁅first⁆) { first = first + 1 }
    if first == module.attributes.length() { return None }
    let mut marked: HashMap<usize, bool> = HashMap::new(0)
    let mut i: usize = 0
    while i < module.functions.length() {
        mark_host_roles(module.functions⁅i⁆.attributes, marked)
        i = i + 1
    }
    i = 0
    while i < module.structures.length() {
        let item: ValkyrieStructure = module.structures⁅i⁆
        if !item.is_alias { mark_host_roles(item.attributes, marked) }
        i = i + 1
    }
    i = first
    while i < module.attributes.length() {
        let attr: ValkyrieAttribute = module.attributes⁅i⁆
        if host_role(attr) && marked.get(attr.span.start).is_none() { return Some(attr.span) }
        i = i + 1
    }
    return None
}

private micro type_host_path(module: ValkyrieModule, attr: ValkyrieAttribute) -> utf8 {
    if attr.arguments.length() != 1 || attr.arguments⁅0⁆.label.length() != 0 { return "" }
    let path: utf8 = attribute_path(module, attr.arguments⁅0⁆.expression)
    if path != valkyrie_type_base_without_whitespace(path) { return "" }
    return path
}

imply ValkyrieAnalyzer {
    micro collect_type_hosts(mut self) -> unit {
        let mut source: usize = 0
        while source < self._modules.length() {
            match misplaced_host_role(self._modules⁅source⁆) {
                case Some(span):
                    self.fail_at_with_arguments(Bind, "valkyrie.bind.invalid_host_type_owner", "", [], source, span)
                    return
                case None: ()
            }
            source = source + 1
        }
        let mut contracts: ArrayList<TypeHostContract> = ArrayList::new(0)
        let mut by_declaration: HashMap<usize, usize> = HashMap::new(0)
        let mut pending: ArrayList<PendingTypeHost> = ArrayList::new(0)
        let mut slot: usize = 0
        while slot < self._type_entries.length() {
            let entry: ValkyrieTypeIndexEntry = self._type_entries⁅slot⁆
            let id: TypeDeclId = TypeDeclId { value: slot as u32 }
            slot = slot + 1
            if !type_declaration_is_structure(entry.kind) { continue }
            let module: ValkyrieModule = self._modules⁅entry.module_index⁆
            let item: ValkyrieStructure = module.structures⁅entry.decl_index⁆
            if item.is_alias || item.attributes.length() == 0 { continue }
            let mut role: Option<ValkyrieAttribute> = None
            let mut opaque: bool = false
            let mut i: usize = 0
            while i < item.attributes.length() {
                let attr: ValkyrieAttribute = item.attributes⁅i⁆
                if attr.name == "opaque" { opaque = true }
                if host_role(attr) {
                    if role.is_some() {
                        self.fail_at_with_arguments(Bind, "valkyrie.bind.duplicate_type_host", "", [], entry.module_index, attr.span)
                        return
                    }
                    role = Some(attr)
                }
                i = i + 1
            }
            if role.is_none() { continue }
            let attribute: ValkyrieAttribute = role.unwrap()
            let site: DeclarationSite = DeclarationSite { source: entry.module_index, span: attribute.span }
            let conditions: ProviderConditions = provider_attribute_conditions(module, item.attributes)
            if !conditions.valid {
                self.fail_at_with_arguments(Bind, "valkyrie.bind.invalid_type_host_condition", "", [], site.source, site.span)
                return
            }
            let params: [utf8] = item.type_parameters
            i = 0
            while i < params.length() {
                if valkan_string_list_index(params, params⁅i⁆) != i as i32 {
                    self.fail_at_with_arguments(Bind, "valkyrie.bind.duplicate_type_parameter", "", [], site.source, item.span)
                    return
                }
                i = i + 1
            }
            if attribute.name == "host_contract" {
                # Model binding has already rejected opaque declarations with fields.
                if attribute.arguments.length() != 0 || (!opaque && item.fields.length() == 0) {
                    self.fail_at_with_arguments(Bind, "valkyrie.bind.invalid_type_contract", "", [], site.source, site.span)
                    return
                }
                by_declaration.insert(id.value as usize, contracts.length())
                contracts.push(TypeHostContract { declaration: id, arity: params.length(), is_class: item.is_class,
                    has_default: !opaque, conditions: conditions, origin: site })
            } else {
                let path: utf8 = type_host_path(module, attribute)
                if path.length() == 0 {
                    self.fail_at_with_arguments(Bind, "valkyrie.bind.invalid_type_provider", "", [], site.source, site.span)
                    return
                }
                pending.push(PendingTypeHost { implementation: id, path: path, opaque: opaque, conditions: conditions, origin: site })
            }
        }
        let mut candidates: ArrayList<TypeHostCandidate> = ArrayList::new(pending.length())
        let mut index: usize = 0
        while index < pending.length() {
            let provider: PendingTypeHost = pending⁅index⁆
            let site: DeclarationSite = provider.origin
            let args: [DiagnosticArgument] = [DiagnosticArgument { name: "callee", value: provider.path }]
            let reference: TypeDeclarationLookup = self.lookup_type_declaration(provider.path, site.source)
            if reference.ambiguous || self.import_target(site.source, provider.path).ambiguous {
                self.fail_at_with_arguments(Bind, "valkyrie.bind.ambiguous_contract", "", args, site.source, site.span)
                return
            }
            if reference.slot < 0 || by_declaration.get(reference.slot as usize).is_none() {
                self.fail_at_with_arguments(Bind, "valkyrie.bind.unresolved_contract", "", args, site.source, site.span)
                return
            }
            let contract: TypeHostContract = contracts⁅by_declaration.get(reference.slot as usize).unwrap()⁆
            if !self.type_provider_signature_matches(contract, provider.implementation) {
                self.fail_at_with_arguments(Typecheck, "valkyrie.typecheck.type_provider_signature", "", args, site.source, site.span)
                return
            }
            let mut positions: ArrayList<usize> = ArrayList::new(contract.arity)
            while positions.length() < contract.arity { positions.push(positions.length()) }
            candidates.push(TypeHostCandidate { contract: contract.declaration, implementation: provider.implementation,
                parameter_positions: positions.to_array(), opaque: provider.opaque, conditions: provider.conditions, origin: site })
            index = index + 1
        }
        self._type_hosts = TypeHostDeclarations { contracts: contracts.to_array(), candidates: candidates.to_array() }
    }

    micro type_provider_signature_matches(mut self, contract: TypeHostContract, implementation: TypeDeclId) -> bool {
        let entry: ValkyrieTypeIndexEntry = self._type_entries⁅implementation.value as usize⁆
        let item: ValkyrieStructure = self._modules⁅entry.module_index⁆.structures⁅entry.decl_index⁆
        if item.is_class != contract.is_class || item.type_parameters.length() != contract.arity { return false }
        let left: TypeParameters = self._applications.declarations⁅contract.declaration.value as usize⁆
        let right: TypeParameters = self._applications.declarations⁅implementation.value as usize⁆
        let mut i: usize = 0
        while i < right.requirements.length() {
            let mut j: usize = 0
            while j < left.requirements.length() {
                if self.type_host_requirement_covers(left.requirements⁅j⁆, right.requirements⁅i⁆,
                    contract.origin.source, entry.module_index, left.names, right.names) { break }
                j = j + 1
            }
            if j == left.requirements.length() { return false }
            i = i + 1
        }
        return true
    }

    # A provider may require less but never more. Bind traits by identity and
    # compare associated arguments by their declared position, not source order.
    micro type_host_requirement_covers(mut self, offered: TypeRequirement, needed: TypeRequirement,
        left_scope: usize, right_scope: usize, left_names: [utf8], right_names: [utf8]) -> bool {
        if offered.parameter != needed.parameter || offered.protocol.value != needed.protocol.value { return false }
        let mut i: usize = 0
        while i < needed.positions.length() {
            let mut j: usize = 0
            while j < offered.positions.length() && offered.positions⁅j⁆ != needed.positions⁅i⁆ { j = j + 1 }
            if j == offered.positions.length() || !self.same_bound_type(offered.syntax.arguments⁅j⁆.ty,
                needed.syntax.arguments⁅i⁆.ty, left_scope, right_scope, left_names, right_names, "", "") { return false }
            i = i + 1
        }
        return true
    }
}
