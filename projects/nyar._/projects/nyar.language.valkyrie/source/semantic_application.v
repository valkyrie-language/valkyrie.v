namespace nyar.language.valkyrie;

using nyar.language.valkyrie;
using nyar.language.valkyrie.type_table;
using std.collection.{ArrayList};
using std.data.text.valkyrie;
using std.types.{Option, Some, None};

private micro same_application(item: TypeApplicationWork, scope: usize, declaration: TypeDeclId, args: [TypeId]) -> bool {
    if scope != item.scope || item.declaration.value != declaration.value || args.length() != item.arguments.length() { return false }
    let mut i: usize = 0
    while i < args.length() {
        if args⁅i⁆.value != item.arguments⁅i⁆.value { return false }
        i = i + 1
    }
    return true
}

imply ValkyrieAnalyzer {
    micro require_application(mut self, declaration: TypeDeclId, args: [TypeId], site: DeclarationSite) -> unit {
        let slot: usize = declaration.value as usize
        let params: TypeParameters = self._applications.declarations⁅slot⁆
        if self._failed { return }
        if args.length() != params.names.length() {
            self.fail_at_with_arguments(Typecheck, "valkyrie.typecheck.invalid_type_application", "", [], site.source, site.span)
            return
        }
        if args.length() == 0 { return }
        let mut i: usize = 0
        let mut open: bool = false
        while i < args.length() {
            if !type_table_is_closed(self._hir_types, args⁅i⁆) {
                if !self.valid_open_argument(args⁅i⁆) {
                    self.fail_at_with_arguments(Typecheck, "valkyrie.typecheck.invalid_type_application", "", [], site.source, site.span)
                    return
                }
                open = true
            }
            i = i + 1
        }
        if open { return }
        i = 0
        while i < self._applications.work.length() {
            if same_application(self._applications.work⁅i⁆, self._current_module, declaration, args) {
                self.record_application_dependency(i)
                return
            }
            i = i + 1
        }
        if self._applications.work.length() >= self._applications.limit {
            self.fail_at_with_arguments(Typecheck, "valkyrie.typecheck.type_application_limit", "", [
                DiagnosticArgument { name: "symbol", value: self._type_entries⁅slot⁆.name }
            ], site.source, site.span)
            return
        }
        self._applications.work.push(TypeApplicationWork { declaration: declaration, arguments: args, scope: self._current_module, site: site })
        self._applications.dependencies.push(ArrayList::new(0))
        self.record_application_dependency(self._applications.work.length() - 1)
    }

    micro solve_application(mut self, item: TypeApplicationWork, params: TypeParameters, env: ValkyrieInstanceBindings) -> unit {
        if params.requirements.length() == 0 { return }
        let origin: usize = self._type_entries⁅item.declaration.value as usize⁆.module_index
        let mut proofs: ArrayList<ValkyrieConstraintEvidence> = ArrayList::new(params.requirements.length())
        let mut i: usize = 0
        while i < params.requirements.length() {
            match self.prove_type_requirement(params.requirements⁅i⁆, env, origin, item.site) {
                case Some(proof): proofs.push(proof)
                case None: return
            }
            i = i + 1
        }
        self._applications.resolved.push(TypeApplicationEvidence {
            declaration: item.declaration, arguments: item.arguments, scope: item.scope, proofs: proofs.to_array()
        })
    }

    micro valid_open_argument(self, id: TypeId) -> bool {
        let record: TypeRecord = self._hir_types.records⁅id.value as usize⁆
        match record.kind {
            case Error: return false
            case Unknown: return false
            else: ()
        }
        let mut i: usize = 0
        while i < record.child_ids.length() {
            if !self.valid_open_argument(TypeId { value: record.child_ids⁅i⁆ }) { return false }
            i = i + 1
        }
        return true
    }

    micro check_applied_identity(mut self, id: TypeId, site: DeclarationSite) -> unit {
        if self._failed || !self._applications.constrained { return }
        let record: TypeRecord = self._hir_types.records⁅id.value as usize⁆
        let mut args: ArrayList<TypeId> = ArrayList::new(record.child_ids.length())
        let mut i: usize = 0
        while i < record.child_ids.length() {
            let child: TypeId = TypeId { value: record.child_ids⁅i⁆ }
            self.check_applied_identity(child, site)
            args.push(child)
            i = i + 1
        }
        match record.kind {
            case Nominal: self.require_application(record.declaration, args.to_array(), site)
            else: ()
        }
    }

    # Alias requirements apply even to discarded arguments. Inspect the original
    # syntax before binding the transparent target, in its declaration scope.
    micro check_alias_uses(mut self, syntax: utf8, scope: usize, env: Option<ValkyrieInstanceBindings>, site: DeclarationSite) -> unit {
        if self._failed || syntax.length() == 0 || self._aliases.definitions.length() == 0 { return }
        if env.is_some() && valkan_string_list_index(env.unwrap().parameters, syntax) >= 0 { return }
        let node: ValkyrieTypeNode = valkyrie_type_node(syntax)
        if !valkyrie_node_is_nominal(node) {
            if node.inner.length() > 0 && !valkyrie_node_is_function(node) { self.check_alias_uses(node.inner, scope, env, site) }
            let mut i: usize = 0
            while i < node.parameters.length() {
                let part: utf8 = node.parameters⁅i⁆
                let ty: utf8 = if valkyrie_node_is_function(node) { valkyrie_strip_mut_prefix(part) } else { valkyrie_type_element_type(part) }
                self.check_alias_uses(ty, scope, env, site)
                i = i + 1
            }
            if node.return_type.length() > 0 { self.check_alias_uses(node.return_type, scope, env, site) }
            return
        }
        let parts: [utf8] = valkyrie_type_arguments(syntax)
        let alias: i64 = self.alias_slot(syntax, scope)
        let mut ids: ArrayList<TypeId> = ArrayList::new(parts.length())
        let mut i: usize = 0
        while i < parts.length() {
            self.check_alias_uses(parts⁅i⁆, scope, env, site)
            if alias >= 0 {
                let id: TypeId = self.bind_type_syntax(parts⁅i⁆, scope, env)
                self.check_applied_identity(id, site)
                ids.push(id)
            }
            i = i + 1
        }
        if alias < 0 || self._failed { return }
        let def: AliasDefinition = self._aliases.definitions⁅alias as usize⁆
        let args: [TypeId] = ids.to_array()
        self.require_application(def.identity, args, site)
        if args.length() != def.declaration.type_parameters.length() || self._failed { return }
        let applied: ValkyrieInstanceBindings = ValkyrieInstanceBindings {
            parameters: def.declaration.type_parameters, arguments: args, projection_owner: None, receiver: None
        }
        self.check_alias_uses(def.target, def.module_index, Some(applied), site)
    }

    micro check_application_syntax(mut self, raw: utf8, scope: usize, env: Option<ValkyrieInstanceBindings>, span: ValkyrieSpan) -> unit {
        if self._failed || !self._applications.constrained || raw.length() == 0 { return }
        let syntax: utf8 = valkyrie_type_canonical(valkyrie_trim_type_text(raw))
        let site: DeclarationSite = DeclarationSite { source: scope, span: span }
        self.check_alias_uses(syntax, scope, env, site)
        let id: TypeId = self.bind_type_syntax(syntax, scope, env)
        self.check_applied_identity(id, site)
    }

    micro check_value_application(mut self, value: ValkyrieCheckedType, span: ValkyrieSpan) -> unit {
        if self._failed || !self._applications.constrained { return }
        match value.identity {
            case Some(id): self.check_applied_identity(id, DeclarationSite { source: self._current_module, span: span })
            case None: self.check_application_syntax(value.syntax, self._current_module, self._substitution, span)
        }
    }
}

imply ValkyrieAnalyzer {
    micro check_signature_applications(mut self, decl: ValkyrieFunction, scope: usize, bindings: ValkyrieInstanceBindings) -> unit {
        let mut env: ValkyrieInstanceBindings = bindings
        if env.receiver.is_none() && decl.owner_type.length() > 0 {
            let owner: TypeId = self.bind_type_syntax(decl.owner_type, scope, Some(bindings))
            env.receiver = Some(owner)
        }
        let mut i: usize = 0
        while i < decl.parameters.length() && !self._failed {
            let param: ValkyrieParameter = decl.parameters⁅i⁆
            self.check_application_syntax(param.ty, scope, Some(env), param.span)
            i = i + 1
        }
        self.check_application_syntax(decl.return_type, scope, Some(env), decl.span)
    }

    micro check_protocol_signatures(mut self, identity: TypeDeclId, entry: ValkyrieTypeIndexEntry, params: ValkyrieInstanceBindings) -> unit {
        let module: ValkyrieModule = self._modules⁅entry.module_index⁆
        let protocol: ValkyrieTrait = module.traits⁅entry.decl_index⁆
        let mut names: ArrayList<utf8> = ArrayList::new(protocol.assoc_names.length() + 1)
        names.push("Self")
        let mut i: usize = 0
        while i < protocol.assoc_names.length() {
            names.push(protocol.assoc_names⁅i⁆)
            i = i + 1
        }
        let implicit: ValkyrieInstanceBindings = self.open_type_parameters(names.to_array(), ProtocolMember, identity.value)
        let mut args: ArrayList<TypeId> = ArrayList::new(implicit.arguments.length() + params.arguments.length())
        args.push(implicit.arguments⁅0⁆)
        i = 0
        while i < params.arguments.length() {
            args.push(params.arguments⁅i⁆)
            i = i + 1
        }
        i = 1
        while i < implicit.arguments.length() {
            args.push(implicit.arguments⁅i⁆)
            i = i + 1
        }
        let outer: ValkyrieInstanceBindings = self.protocol_scope(protocol, args.to_array(), Some(implicit.arguments⁅0⁆))
        i = 0
        while i < protocol.members.length() && !self._failed {
            let index: usize = protocol.members⁅i⁆.index
            let member: ValkyrieFunction = module.functions⁅index⁆
            let symbol: i32 = self.find_symbol_by_origin(entry.module_index, index)
            if symbol < 0 {
                self.fail_at_with_arguments(Bind, "valkyrie.bind.invalid_type_requirement", "", [], entry.module_index, member.span)
                return
            }
            let method: ValkyrieInstanceBindings = self.open_type_parameters(member.type_parameters, FunctionDeclaration, symbol as u32)
            self.check_signature_applications(member, entry.module_index, self.extend_method_scope(method, outer))
            i = i + 1
        }
    }

    micro check_declared_applications(mut self) -> unit {
        if !self._applications.constrained { return }
        let saved: usize = self._current_module
        let mut i: usize = 0
        while i < self._type_entries.length() && !self._failed {
            let entry: ValkyrieTypeIndexEntry = self._type_entries⁅i⁆
            let identity: TypeDeclId = TypeDeclId { value: i as u32 }
            self._current_module = entry.module_index
            let names: [utf8] = self._applications.declarations⁅i⁆.names
            let env: ValkyrieInstanceBindings = self.open_type_parameters(names, TypeDeclaration, i as u32)
            self.check_application_members(identity, env)
            if type_declaration_is_trait(entry.kind) {
                self.check_protocol_signatures(identity, entry, env)
            }
            i = i + 1
        }
        i = 0
        while i < self._impl_entries.length() && !self._failed {
            let indexed: IndexedImplementation = self._impl_entries⁅i⁆
            let entry: ValkyrieTraitImplIndexEntry = indexed.origin
            let offered: ValkyrieTraitImpl = self._modules⁅entry.module_index⁆.trait_impls⁅entry.impl_index⁆
            self._current_module = entry.module_index
            let mut env: ValkyrieInstanceBindings = self.open_type_parameters(indexed.parameters, Implementation, i as u32)
            let pattern: TypeId = indexed.owner
            env.projection_owner = Some(pattern)
            env.receiver = Some(pattern)
            self.check_application_syntax(offered.owner_type, entry.module_index, Some(env), offered.span)
            self.check_application_syntax(offered.trait_name, entry.module_index, Some(env), offered.span)
            let mut j: usize = 0
            while j < offered.assoc_types.length() && !self._failed {
                self.check_application_syntax(offered.assoc_types⁅j⁆, entry.module_index, Some(env), offered.span)
                j = j + 1
            }
            i = i + 1
        }
        i = 0
        while i < self._symbols.length() && !self._failed {
            let symbol: ValkyrieFunctionSymbol = self._symbols⁅i⁆
            self._current_module = symbol.module_index
            let decl: ValkyrieFunction = self._modules⁅symbol.module_index⁆.functions⁅symbol.function_index⁆
            if !decl.is_lambda && !self.trait_member_template(symbol.module_index, symbol.function_index) {
                let env: ValkyrieInstanceBindings = self.open_type_parameters(symbol.type_parameters, FunctionDeclaration, i as u32)
                self.check_signature_applications(decl, symbol.module_index, env)
            }
            i = i + 1
        }
        self._current_module = saved
    }

    # Expand closed field types once per application, including recursive references.
    micro check_application_fields(mut self) -> unit {
        let saved: usize = self._current_module
        let mut i: usize = 0
        while i < self._applications.work.length() && !self._failed {
            let item: TypeApplicationWork = self._applications.work⁅i⁆
            let params: TypeParameters = self._applications.declarations⁅item.declaration.value as usize⁆
            self._current_module = item.scope
            let env: ValkyrieInstanceBindings = ValkyrieInstanceBindings {
                parameters: params.names, arguments: item.arguments, projection_owner: None, receiver: None
            }
            self._applications.solving = Some(i)
            self.solve_application(item, params, env)
            self._applications.solving = None
            if !self._failed { self.check_application_members(item.declaration, env) }
            i = i + 1
        }
        self._current_module = saved
        if !self._failed { self.verify_application_dependencies() }
    }

    micro check_application_members(mut self, declaration: TypeDeclId, env: ValkyrieInstanceBindings) -> unit {
        let entry: ValkyrieTypeIndexEntry = self._type_entries⁅declaration.value as usize⁆
        let module: ValkyrieModule = self._modules⁅entry.module_index⁆
        if type_declaration_is_structure(entry.kind) {
            self.check_field_applications(module.structures⁅entry.decl_index⁆.fields, entry.module_index, env)
        } else if type_declaration_is_unite(entry.kind) {
            let variants: [ValkyrieVariant] = module.unites⁅entry.decl_index⁆.variants
            let mut v: usize = 0
            while v < variants.length() {
                self.check_field_applications(variants⁅v⁆.fields, entry.module_index, env)
                v = v + 1
            }
        }
    }

    micro check_field_applications(mut self, fields: [ValkyrieField], origin: usize, env: ValkyrieInstanceBindings) -> unit {
        let mut i: usize = 0
        while i < fields.length() && !self._failed {
            self.check_application_syntax(fields⁅i⁆.ty, origin, Some(env), fields⁅i⁆.span)
            i = i + 1
        }
    }
}
