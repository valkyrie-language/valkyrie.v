namespace nyar.language.valkyrie;

using nyar.language.valkyrie;
using nyar.language.valkyrie.type_table;
using std.collection.{ArrayList, HashMap};
using std.data.text.valkyrie;
using std.types.{Option, Some, None, Result, Fine, Fail};

imply ValkyrieAnalyzer {
    micro nominal_type(mut self, id: TypeDeclId, arguments: [u32]) -> ValkyrieCheckedType {
        let entry: ValkyrieTypeIndexEntry = self._type_entries⁅id.value as usize⁆
        let mut name: utf8 = self.module_namespace(entry.module_index) ++ "." ++ entry.name
        if arguments.length() > 0 {
            name = name ++ "<"
            let mut i: usize = 0
            while i < arguments.length() {
                if i > 0 { name = name ++ ", " }
                name = name ++ type_table_display(self._hir_types, TypeId { value: arguments⁅i⁆ })
                i = i + 1
            }
            name = name ++ ">"
        }
        let concrete: TypeId = type_table_intern(self._hir_types, TypeRecord {
            kind: Nominal, declaration: id, child_ids: arguments, writable_params: [], tuple_labels: [], mutable: false,
            parameter_index: 0, binder_kind: TypeDeclaration, binder_id: 0, unknown_token: 0, display: name
        })
        return ValkyrieCheckedType { syntax: name, identity: Some(concrete) }
    }

    micro record_construction(mut self, expression: i32, binding: BoundConstruction, result: ValkyrieCheckedType) -> unit {
        let mut entries: HashMap<i32, BoundConstruction> = match self._constructions {
            case Some(existing): existing
            case None: HashMap::new(0)
        }
        let previous: Option<BoundConstruction> = entries.insert(expression, binding)
        self._constructions = Some(entries)
        self.set_checked_type(expression, result)
    }

    micro expected_nominal(mut self, projected: Option<TypeId>) -> Option<TypeId> {
        let mut context: Option<TypeId> = projected
        if context.is_none() && self._expected_type_hint.length() > 0 {
            let syntax: utf8 = self.variant_expected_type()
            context = Some(self.hir_type_id(syntax))
        }
        if context.is_none() { return None }
        let id: TypeId = context.unwrap()
        if !type_table_is_closed(self._hir_types, id) || !type_table_kind_is_nominal(self._hir_types, id) { return None }
        return context
    }

    micro variant_field_id(self, variant: TypeVariantId, name: utf8) -> Result<VariantFieldId, utf8> {
        if variant.declaration.value as usize >= self._type_entries.length() { return Fail("unbound variant owner") }
        let entry: ValkyrieTypeIndexEntry = self._type_entries⁅variant.declaration.value as usize⁆
        if !type_declaration_is_unite(entry.kind) { return Fail("invalid variant owner") }
        let item: ValkyrieUnite = self._modules⁅entry.module_index⁆.unites⁅entry.decl_index⁆
        if variant.index as usize >= item.variants.length() { return Fail("invalid variant index") }
        let fields: [ValkyrieField] = item.variants⁅variant.index as usize⁆.fields
        let mut selected: Option<VariantFieldId> = None
        let mut i: usize = 0
        while i < fields.length() {
            if fields⁅i⁆.name == name {
                if selected.is_some() { return Fail("ambiguous variant field") }
                selected = Some(VariantFieldId { declaration: variant.declaration, variant: variant.index, field: i as u32 })
            }
            i = i + 1
        }
        if selected.is_none() { return Fail("unbound variant field") }
        return Fine(selected.unwrap())
    }

    micro declared_variant(self, declaration: TypeDeclId, name: utf8) -> Option<TypeVariantId> {
        let mut cursor: i64 = self._variant_index.lookup(name)
        let mut selected: Option<TypeVariantId> = None
        while cursor >= 0 {
            let id: TypeVariantId = self._variant_entries⁅cursor as usize⁆
            if id.declaration.value == declaration.value {
                if selected.is_some() { return None }
                selected = Some(id)
            }
            cursor = self._variant_next⁅cursor as usize⁆
        }
        return selected
    }

    micro bind_enum_member(mut self, expression: i32, path: utf8, name: utf8) -> utf8 {
        let slot: i64 = self.value_declaration_slot(path)
        if slot >= 0 && type_declaration_is_enum(self._type_entries⁅slot as usize⁆.kind) {
            match self.declared_variant(TypeDeclId { value: slot as u32 }, name) {
                case Some(id):
                    let result: ValkyrieCheckedType = self.nominal_type(id.declaration, [])
                    self.record_construction(expression, Member { variant: id }, result)
                    return result.syntax
                case None: ()
            }
        }
        self.fail_at_with_arguments(Typecheck, "valkyrie.typecheck.enum_variant", "",
            [DiagnosticArgument { name: "enum", value: path }, DiagnosticArgument { name: "variant", value: name }],
            self._current_module, self.span_of_expr(expression))
        return ""
    }

    micro variant_accepts(self, id: TypeVariantId, name: utf8, prefix: utf8, form: VariantSyntax) -> bool {
        let owner: ValkyrieTypeIndexEntry = self._type_entries⁅id.declaration.value as usize⁆
        let module: ValkyrieModule = self._modules⁅owner.module_index⁆
        if prefix.length() == 0 && !self.variant_namespace_allowed(module.namespace_path, owner.name, name, owner.module_index) { return false }
        if type_declaration_is_enum(owner.kind) {
            match form {
                case BareMember: return prefix.length() == 0
                else: return false
            }
        }
        let item: ValkyrieUnite = module.unites⁅owner.decl_index⁆
        if prefix.length() > 0 && (!self.variant_prefix_allows(prefix, item, owner.module_index)
            || !self.type_scope_allowed_in(module.namespace_path, owner.name, owner.module_index, self._current_module)) { return false }
        let member: ValkyrieVariant = item.variants⁅id.index as usize⁆
        match form {
            case BareMember: return member.fields.length() == 0
            case NamedVariant: return member.fields.length() > 0
            case PositionalVariant: return self.variant_has_constructor(member)
        }
    }

    micro try_construct_variant(mut self, expression: i32, name: utf8, prefix: utf8, form: VariantSyntax,
        labels: [utf8], values: [i32], projected: Option<TypeId>) -> utf8 {
        let mut candidates: ArrayList<TypeVariantId> = ArrayList::new(1)
        let mut cursor: i64 = self._variant_index.lookup(name)
        while cursor >= 0 {
            let id: TypeVariantId = self._variant_entries⁅cursor as usize⁆
            if self.variant_accepts(id, name, prefix, form) { candidates.push(id) }
            cursor = self._variant_next⁅cursor as usize⁆
        }
        if candidates.length() == 0 { return "" }
        let context: Option<TypeId> = self.expected_nominal(projected)
        let mut selected: Option<TypeVariantId> = None
        let mut i: usize = 0
        while i < candidates.length() {
            let candidate: TypeVariantId = candidates⁅i⁆
            if candidates.length() == 1 || (context.is_some() && self._hir_types.records⁅context.unwrap().value as usize⁆.declaration.value == candidate.declaration.value) {
                if selected.is_some() { selected = None; break }
                selected = Some(candidate)
            }
            i = i + 1
        }
        if selected.is_none() {
            self.fail_at_with_arguments(Typecheck, "valkyrie.typecheck.ambiguous_variant_construction", "",
                [DiagnosticArgument { name: "name", value: name }], self._current_module, self.span_of_expr(expression))
            return ""
        }
        let variant: TypeVariantId = selected.unwrap()
        let owner: ValkyrieTypeIndexEntry = self._type_entries⁅variant.declaration.value as usize⁆
        if type_declaration_is_enum(owner.kind) {
            let result: ValkyrieCheckedType = self.nominal_type(variant.declaration, [])
            self.record_construction(expression, Member { variant: variant }, result)
            return result.syntax
        }
        return self.bind_variant_payload(expression, variant, form, labels, values, context)
    }

    micro bind_variant_payload(mut self, expression: i32, variant: TypeVariantId, form: VariantSyntax,
        labels: [utf8], values: [i32], context: Option<TypeId>) -> utf8 {
        let owner: ValkyrieTypeIndexEntry = self._type_entries⁅variant.declaration.value as usize⁆
        let item: ValkyrieUnite = self._modules⁅owner.module_index⁆.unites⁅owner.decl_index⁆
        let member: ValkyrieVariant = item.variants⁅variant.index as usize⁆
        let fields: [ValkyrieField] = member.fields
        let name: utf8 = item.name.name ++ "." ++ member.name
        let span: ValkyrieSpan = self.span_of_expr(expression)
        let named: bool = match form { case NamedVariant: true else: false }
        if values.length() != fields.length() || (named && labels.length() != fields.length()) {
            let code: utf8 = if named { "valkyrie.typecheck.variant_field_count" } else { "valkyrie.typecheck.variant_construction_arity" }
            self.fail_at_with_arguments(Typecheck, code, "", [DiagnosticArgument { name: "variant", value: name }], self._current_module, span)
            return ""
        }
        let mut ids: ArrayList<VariantFieldId> = ArrayList::new(fields.length())
        let mut i: usize = 0
        while i < values.length() {
            let mut position: usize = i
            if named {
                position = 0
                while position < fields.length() && fields⁅position⁆.name != labels⁅i⁆ { position = position + 1 }
                if position == fields.length() {
                    self.fail_at_with_arguments(Typecheck, "valkyrie.typecheck.variant_unknown_field", "",
                        [DiagnosticArgument { name: "variant", value: name }, DiagnosticArgument { name: "field", value: labels⁅i⁆ }], self._current_module, span)
                    return ""
                }
                if valkan_string_list_index(labels, fields⁅i⁆.name) < 0 {
                    self.fail_at_with_arguments(Typecheck, "valkyrie.typecheck.variant_missing_field", "",
                        [DiagnosticArgument { name: "variant", value: name }, DiagnosticArgument { name: "field", value: fields⁅i⁆.name }], self._current_module, span)
                    return ""
                }
            }
            ids.push(VariantFieldId { declaration: variant.declaration, variant: variant.index, field: position as u32 })
            i = i + 1
        }
        let parameters: [utf8] = item.type_parameters
        let mut slots: [Option<TypeId>] = valkyrie_empty_type_slots(parameters.length())
        let mut receiver: Option<TypeId> = None
        if context.is_some() {
            let record: TypeRecord = self._hir_types.records⁅context.unwrap().value as usize⁆
            if record.declaration.value == variant.declaration.value && record.child_ids.length() == slots.length() {
                receiver = context
                i = 0
                while i < slots.length() {
                    slots⁅i⁆ = Some(TypeId { value: record.child_ids⁅i⁆ })
                    i = i + 1
                }
            }
        }
        let open: ValkyrieInstanceBindings = self.open_type_parameters(parameters, TypeDeclaration, variant.declaration.value)
        i = 0
        while i < values.length() {
            let field: ValkyrieField = fields⁅ids⁅i⁆.field as usize⁆
            let mut arguments: ArrayList<TypeId> = ArrayList::new(slots.length())
            let mut j: usize = 0
            while j < slots.length() {
                if slots⁅j⁆.is_some() { arguments.push(slots⁅j⁆.unwrap()) }
                else { arguments.push(open.arguments⁅j⁆) }
                j = j + 1
            }
            let env: ValkyrieInstanceBindings = ValkyrieInstanceBindings { parameters: parameters, arguments: arguments.to_array(), projection_owner: None, receiver: receiver }
            let pattern: TypeId = self.bind_type_syntax(field.ty, owner.module_index, Some(env))
            let expected: Option<TypeId> = if type_table_is_closed(self._hir_types, pattern) { Some(pattern) } else { None }
            let syntax: utf8 = self.check_bound_argument(values⁅i⁆, "", expected)
            if self._failed { return "" }
            let actual: TypeId = self.checked_id(self.checked_result(values⁅i⁆, syntax))
            if !type_table_is_closed(self._hir_types, actual) || !self.unify_signature(pattern, actual, slots) {
                if named {
                    self.fail_at_with_arguments(Typecheck, "valkyrie.typecheck.variant_field_type", "",
                        [DiagnosticArgument { name: "field", value: field.name }, DiagnosticArgument { name: "expected", value: type_table_display(self._hir_types, pattern) },
                         DiagnosticArgument { name: "actual", value: syntax }], self._current_module, span)
                }
                else {
                    self.fail_at_with_arguments(Typecheck, "valkyrie.typecheck.variant_construction_args", "",
                        [DiagnosticArgument { name: "variant", value: name }], self._current_module, span)
                }
                return ""
            }
            i = i + 1
        }
        let mut children: ArrayList<u32> = ArrayList::new(slots.length())
        i = 0
        while i < slots.length() {
            if slots⁅i⁆.is_none() {
                self.fail_at_with_arguments(Typecheck, "valkyrie.typecheck.variant_generic_infer", "",
                    [DiagnosticArgument { name: "variant", value: name }], self._current_module, span)
                return ""
            }
            children.push(slots⁅i⁆.unwrap().value)
            i = i + 1
        }
        let result: ValkyrieCheckedType = self.nominal_type(variant.declaration, children.to_array())
        match form {
            case BareMember: self.record_construction(expression, Member { variant: variant }, result)
            else: self.record_construction(expression, Payload { variant: variant, fields: ids.to_array(), values: values }, result)
        }
        return result.syntax
    }
}
