namespace nyar.language.valkyrie;

using nyar.language.valkyrie;

using std.collection::{ArrayList};
using std.io;
using std.data.text.valkyrie;
using nyar.language.valkyrie.hir;

imply ValkyrieAnalyzer {
    micro try_record_variant_literal(mut self, expr_id: i32, variant_name: utf8, field_names: [utf8], field_values: [i32], span: ValkyrieSpan) -> utf8 {
        let mut matches: i32 = 0
        let mut found_type: utf8 = ""
        # 结果类型保留声明限定名：与提示/返回类型按同一身份键比较，不再退回短名。
        let mut found_decl_key: utf8 = ""
        let mut found_fields: [ValkyrieField] = []
        let mut found_params: [utf8] = []
        let mut candidate_types: ArrayList<utf8> = ArrayList::new(4)
        let mut candidate_fields: ArrayList<[ValkyrieField]> = ArrayList::new(4)
        let mut candidate_params: ArrayList<[utf8]> = ArrayList::new(4)
        # 候选类型的声明身份键（命名空间.名字）：提示与返回类型按声明匹配，不按短名。
        let mut candidate_keys: ArrayList<utf8> = ArrayList::new(4)
        let mut variant_cursor: i64 = self._variant_index.lookup(variant_name)
        while variant_cursor >= 0 {
            let entry: ValkyrieVariantIndexEntry = self._variant_entries⁅variant_cursor as usize⁆
            if entry.name == variant_name {
                let module: ValkyrieModule = self._modules⁅entry.module_index⁆
                let item: ValkyrieUnite = module.unites⁅entry.unite_index⁆
                if self.variant_namespace_allowed(module.namespace_path, item.name.name, variant_name, entry.module_index) {
                    let variant: ValkyrieVariant = item.variants⁅entry.variant_index⁆
                    if variant.name == variant_name && variant.fields.length() > 0 {
                        matches = matches + 1
                        found_type = item.name.name
                        found_decl_key = valkyrie_normalize_separators(self.module_namespace(entry.module_index)) ++ "." ++ item.name.name
                        found_fields = variant.fields
                        found_params = item.type_parameters
                        candidate_types.push(item.name.name)
                        candidate_fields.push(variant.fields)
                        candidate_params.push(item.type_parameters)
                        candidate_keys.push(found_decl_key)
                    }
                }
            }
            variant_cursor = self._variant_next⁅variant_cursor as usize⁆
        }
        if matches > 1 {
            let mut filtered: i32 = 0
            let mut filtered_index: i32 = -1
            let mut candidate_index: usize = 0
            let return_key: utf8 = self.type_declaration_key(self._current_return_type)
            let hint_key: utf8 = self.type_declaration_key(self._expected_type_hint)
            while candidate_index < candidate_types.length() {
                let candidate_key: utf8 = candidate_keys⁅candidate_index⁆
                let in_return: bool = return_key.length() > 0 && return_key == candidate_key
                let in_hint: bool = hint_key.length() > 0 && hint_key == candidate_key
                if in_return || in_hint {
                    filtered = filtered + 1
                    filtered_index = candidate_index as i32
                }
                candidate_index = candidate_index + 1
            }
            if filtered == 1 {
                matches = 1
                found_type = candidate_types⁅filtered_index as usize⁆
                found_decl_key = candidate_keys⁅filtered_index as usize⁆
                found_fields = candidate_fields⁅filtered_index as usize⁆
                found_params = candidate_params⁅filtered_index as usize⁆
            }
        }
        if matches != 1 {
            return ""
        }
        if field_names.length() != found_fields.length() {
            self.fail_at_with_arguments(
                Typecheck,
                "valkyrie.typecheck.variant_field_count",
                "",
                [DiagnosticArgument { name: "variant", value: found_type ++ "." ++ variant_name }],
                self._current_module,
                span
            )
            return ""
        }
        let mut declared_index: usize = 0
        while declared_index < found_fields.length() {
            let declared_name: utf8 = found_fields⁅declared_index⁆.name
            let mut present: bool = false
            let mut source_index: usize = 0
            while source_index < field_names.length() {
                if field_names⁅source_index⁆ == declared_name {
                    present = true
                }
                source_index = source_index + 1
            }
            if !present {
                self.fail_at_with_arguments(
                    Typecheck,
                    "valkyrie.typecheck.variant_missing_field",
                    "",
                    [
                        DiagnosticArgument { name: "variant", value: found_type ++ "." ++ variant_name },
                        DiagnosticArgument { name: "field", value: declared_name }
                    ],
                    self._current_module,
                    span
                )
                return ""
            }
            declared_index = declared_index + 1
        }
        let mut bindings: [utf8] = valkan_empty_strings(found_params.length())
        let mut binding_args: [i32] = valkan_filled_i32(found_params.length(), -1)
        let mut index: usize = 0
        while index < field_values.length() {
            let field_name: utf8 = field_names⁅index⁆
            let mut declared: utf8 = ""
            let mut field_index: usize = 0
            while field_index < found_fields.length() {
                if found_fields⁅field_index⁆.name == field_name {
                    declared = found_fields⁅field_index⁆.ty
                }
                field_index = field_index + 1
            }
            if declared.length() == 0 {
                self.fail_at_with_arguments(
                    Typecheck,
                    "valkyrie.typecheck.variant_unknown_field",
                    "",
                    [
                        DiagnosticArgument { name: "variant", value: found_type ++ "." ++ variant_name },
                        DiagnosticArgument { name: "field", value: field_name }
                    ],
                    self._current_module,
                    span
                )
                return ""
            }
            let declared_trimmed: utf8 = valkyrie_trim_type_text(declared)
            let saved_hint: utf8 = self._expected_type_hint
            let declared_param_index: i32 = valkan_string_list_index(found_params, declared_trimmed)
            if declared_param_index >= 0 {
                let outer_hint: utf8 = self._expected_type_hint
                if outer_hint.length() > 0 {
                    let outer_base: utf8 = self.type_declaration_key(outer_hint)
                    let found_key: utf8 = self.type_declaration_key(found_type)
                    if outer_base.length() > 0 && outer_base == found_key {
                        let outer_args: [utf8] = valkyrie_type_arguments(outer_hint)
                        if outer_args.length() == found_params.length() {
                            self._expected_type_hint = valkyrie_trim_type_text(outer_args⁅declared_param_index as usize⁆)
                        }
                    }
                }
            }
            else {
                self._expected_type_hint = declared_trimmed
            }
            let value_type: utf8 = self.check_expr(field_values⁅index⁆)
            self._expected_type_hint = saved_hint
            if self._failed {
                return ""
            }
            let outcome: ValkyrieBindOutcome = self.bind_generic_pattern(
                declared_trimmed, value_type, field_values⁅index⁆, found_params, bindings)
            if !outcome.ok {
                self.fail_at_with_arguments(
                    Typecheck,
                    "valkyrie.typecheck.variant_field_type",
                    "",
                    [
                        DiagnosticArgument { name: "field", value: field_name },
                        DiagnosticArgument { name: "expected", value: declared },
                        DiagnosticArgument { name: "actual", value: value_type }
                    ],
                    self._current_module,
                    span
                )
                return ""
            }
            let mut slot_index: usize = 0
            while slot_index < found_params.length() {
                if binding_args⁅slot_index⁆ < 0 && outcome.bindings⁅slot_index⁆.length() > 0 {
                    binding_args⁅slot_index⁆ = field_values⁅index⁆
                }
                slot_index = slot_index + 1
            }
            bindings = outcome.bindings
            index = index + 1
        }
        if found_params.length() > 0 && self._expected_type_hint.length() > 0 {
            let hint_base: utf8 = self.type_declaration_key(self._expected_type_hint)
            let found_base: utf8 = self.type_declaration_key(found_type)
            if hint_base.length() > 0 && hint_base == found_base {
                let expected_args: [utf8] = valkyrie_type_arguments(self._expected_type_hint)
                if expected_args.length() == found_params.length() {
                    let mut param_index: usize = 0
                    while param_index < found_params.length() {
                        let bound: utf8 = bindings⁅param_index⁆
                        let mut expected: utf8 = valkyrie_trim_type_text(expected_args⁅param_index⁆)
                        if valkyrie_type_is_self(expected) && self._current_owner_type.length() > 0 {
                            expected = self._current_owner_type
                        }
                        if bound.length() == 0 {
                            bindings⁅param_index⁆ = expected
                        }
                        else if !self.types_compatible(expected, bound, binding_args⁅param_index⁆) {
                            self.fail_at_with_arguments(
                                Typecheck,
                                "valkyrie.typecheck.variant_generic_conflict",
                                "",
                                [DiagnosticArgument { name: "variant", value: found_type ++ "." ++ variant_name }],
                                self._current_module,
                                span
                            )
                            return ""
                        }
                        else if self.type_is_numeric_identity(expected) && valkyrie_type_is_default_integer(bound)
                            && self.ast_expr_is_unsuffixed_integer(binding_args⁅param_index⁆) {
                            bindings⁅param_index⁆ = expected
                            self.set_expr_type(binding_args⁅param_index⁆, expected)
                        }
                        param_index = param_index + 1
                    }
                }
            }
        }
        if found_params.length() > 0 {
            let mut missing_index: usize = 0
            while missing_index < bindings.length() {
                if bindings⁅missing_index⁆.length() == 0 {
                    self.fail_at_with_arguments(
                        Typecheck,
                        "valkyrie.typecheck.variant_generic_infer",
                        "",
                        [DiagnosticArgument { name: "variant", value: found_type ++ "." ++ variant_name }],
                        self._current_module,
                        span
                    )
                    return ""
                }
                missing_index = missing_index + 1
            }
        }
        index = 0
        while index < field_values.length() {
            let field_name: utf8 = field_names⁅index⁆
            let mut declared: utf8 = ""
            let mut field_index: usize = 0
            while field_index < found_fields.length() {
                if found_fields⁅field_index⁆.name == field_name {
                    declared = found_fields⁅field_index⁆.ty
                }
                field_index = field_index + 1
            }
            let declared_resolved: utf8 = valkyrie_substitute_type(declared, found_params, bindings)
            let value_type: utf8 = self.expr_type(field_values⁅index⁆)
            if !self.types_compatible(declared_resolved, value_type, field_values⁅index⁆) {
                self.fail_at_with_arguments(
                    Typecheck,
                    "valkyrie.typecheck.variant_field_type",
                    "",
                    [
                        DiagnosticArgument { name: "field", value: field_name },
                        DiagnosticArgument { name: "expected", value: declared_resolved },
                        DiagnosticArgument { name: "actual", value: value_type }
                    ],
                    self._current_module,
                    span
                )
                return ""
            }
            if self.type_is_numeric_identity(declared_resolved) && valkyrie_type_is_default_integer(value_type)
                && self.ast_expr_is_unsuffixed_integer(field_values⁅index⁆) {
                self.set_expr_type(field_values⁅index⁆, declared_resolved)
            }
            index = index + 1
        }
        let mut result_type: utf8 = found_type
        if found_decl_key.length() > 0 {
            result_type = found_decl_key
        }
        if found_params.length() > 0 {
            let mut generic_args: utf8 = ""
            let mut binding_index: usize = 0
            while binding_index < bindings.length() {
                if binding_index > 0 {
                    generic_args = generic_args ++ ", "
                }
                generic_args = generic_args ++ bindings⁅binding_index⁆
                binding_index = binding_index + 1
            }
            result_type = result_type ++ "<" ++ generic_args ++ ">"
        }
        self.set_expr_type(expr_id, result_type)
        if expr_id >= 0 && expr_id < self._variant_types.length() as i32 {
            self._variant_types⁅expr_id as usize⁆ = found_type
            if found_decl_key.length() > 0 {
                self._variant_types⁅expr_id as usize⁆ = found_decl_key
            }
            self._variant_names⁅expr_id as usize⁆ = variant_name
        }
        return result_type
    }

    micro check_struct_literal(mut self, expr_id: i32, type_name: utf8, field_names: [utf8], field_values: [i32], span: ValkyrieSpan) -> utf8 {
        self._prof_struct_count = self._prof_struct_count + 1
        return self.check_struct_literal_impl(expr_id, type_name, field_names, field_values, span)
    }

    micro check_struct_literal_impl(mut self, expr_id: i32, type_name: utf8, field_names: [utf8], field_values: [i32], span: ValkyrieSpan) -> utf8 {
        if type_name.length() == 0 {
            # 无类型名的对象字面量（`{}` / `{ value: x }`）：类型为内建 `object`，不是 unit。
            let mut field_index: usize = 0
            while field_index < field_values.length() && !self._failed {
                let ignored: utf8 = self.check_expr(field_values⁅field_index⁆)
                field_index = field_index + 1
            }
            if self._failed {
                return ""
            }
            self.set_expr_type(expr_id, "object")
            return "object"
        }
        let mut resolved_type: utf8 = type_name
        if valkyrie_type_is_self(resolved_type) && self._current_owner_type.length() > 0 {
            resolved_type = self._current_owner_type
        }
        if valkyrie_type_arguments(resolved_type).length() == 0 && self._expected_type_hint.length() > 0 {
            let hint_base: utf8 = self.type_declaration_key(self._expected_type_hint)
            let resolved_base: utf8 = self.type_declaration_key(resolved_type)
            if hint_base.length() > 0 && hint_base == resolved_base && valkyrie_type_arguments(self._expected_type_hint).length() > 0 {
                resolved_type = self._expected_type_hint
            }
        }
        if !self.structure_like_type_exists(resolved_type) {
            let variant_type: utf8 = self.try_record_variant_literal(expr_id, resolved_type, field_names, field_values, span)
            if self._failed {
                return ""
            }
            if variant_type.length() > 0 {
                return variant_type
            }
            self.fail_at_with_arguments(
                Typecheck,
                "valkyrie.typecheck.unknown_structure_type",
                "",
                [DiagnosticArgument { name: "type", value: resolved_type }],
                self._current_module,
                span
            )
            return ""
        }
        let mut index: usize = 0
        while index < field_values.length() {
            let mut declared: utf8 = self.struct_field_type(resolved_type, field_names⁅index⁆)
            if valkyrie_type_is_self(declared) && self._current_owner_type.length() > 0 {
                declared = self._current_owner_type
            }
            if declared.length() == 0 {
                self.fail_at_with_arguments(
                    Typecheck,
                    "valkyrie.typecheck.field_missing",
                    "",
                    [
                        DiagnosticArgument { name: "type", value: resolved_type },
                        DiagnosticArgument { name: "field", value: field_names⁅index⁆ }
                    ],
                    self._current_module,
                    span
                )
                return ""
            }
            self._expected_type_hint = declared
            let value_type: utf8 = self.check_expr(field_values⁅index⁆)
            self.clear_expected_type_hint()
            if self._failed {
                return ""
            }
            if !self.types_compatible(declared, value_type, field_values⁅index⁆) {
                self.fail_at_with_arguments(
                    Typecheck,
                    "valkyrie.typecheck.struct_field_type",
                    "",
                    [
                        DiagnosticArgument { name: "field", value: field_names⁅index⁆ },
                        DiagnosticArgument { name: "expected", value: declared },
                        DiagnosticArgument { name: "actual", value: value_type }
                    ],
                    self._current_module,
                    span
                )
                return ""
            }
            index = index + 1
        }
        self.set_expr_type(expr_id, resolved_type)
        return resolved_type
    }

    micro struct_field_type(mut self, raw_type: utf8, field: utf8) -> utf8 {
        self._prof_field_count = self._prof_field_count + 1
        return self.struct_field_type_impl(raw_type, field)
    }

    micro struct_field_type_impl(self, raw_type: utf8, field: utf8) -> utf8 {
        let mut resolved: utf8 = valkyrie_unwrap_reference(raw_type)
        let mut alias_guard: i32 = 0
        while alias_guard < 8 {
            let alias: utf8 = self.valkyrie_alias_target(resolved)
            if alias.length() > 0 {
                resolved = valkyrie_unwrap_reference(alias)
                alias_guard = alias_guard + 1
            }
            else {
                break
            }
        }
        let base: utf8 = valkyrie_type_last_segment(valkyrie_type_base(resolved))
        let mut cursor: i64 = self._type_index.lookup(base)
        while cursor >= 0 {
            let entry: ValkyrieTypeIndexEntry = self._type_entries⁅cursor as usize⁆
            if entry.kind == 0 as i32 && entry.name == base {
                let module: ValkyrieModule = self._modules⁅entry.module_index⁆
                let item: ValkyrieStructure = module.structures⁅entry.decl_index⁆
                if self.type_declaration_matches_key(resolved, entry.module_index, item.name.name) {
                    let mut field_index: usize = 0
                    while field_index < item.fields.length() {
                        if item.fields⁅field_index⁆.name == field {
                            let owner_params: [utf8] = item.type_parameters
                            let owner_args: [utf8] = valkyrie_type_arguments(resolved)
                            let qualified_field_type: utf8 = self.qualify_type_identity(item.fields⁅field_index⁆.ty, entry.module_index, owner_params)
                            return valkyrie_substitute_type(qualified_field_type, owner_params, owner_args)
                        }
                        field_index = field_index + 1
                    }
                }
            }
            cursor = self._type_next⁅cursor as usize⁆
        }
        return ""
    }

    micro zero_arg_property_type(self, expr_id: i32, object_id: i32, raw_type: utf8, property: utf8) -> utf8 {
        let unwrapped: utf8 = valkyrie_normalize_optional(valkyrie_unwrap_reference(raw_type))
        let mut resolved: utf8 = unwrapped
        let mut alias_guard: i32 = 0
        while alias_guard < 8 {
            let alias: utf8 = self.valkyrie_alias_target(resolved)
            if alias.length() > 0 {
                resolved = valkyrie_unwrap_reference(alias)
                alias_guard = alias_guard + 1
            }
            else {
                break
            }
        }
        let base: utf8 = self.method_owner_key_resolved(resolved)
        let receiver_args: [utf8] = valkyrie_type_arguments(resolved)
        let mut property_cursor: i64 = self.method_candidates_head(base, property)
        while property_cursor >= 0 {
            let symbol_index: usize = self._method_entries⁅property_cursor as usize⁆ as usize
            let symbol: ValkyrieFunctionSymbol = self._symbols⁅symbol_index⁆
            if symbol.param_types.length() == 1
                && self.symbol_visible_from(symbol, self._current_module) {
                let owner_params: [utf8] = valkyrie_owner_type_parameters(symbol.owner_type)
                let mut combined_params: ArrayList<utf8> = ArrayList::new(owner_params.length() + 1)
                combined_params.push("Self")
                let mut combined_args: ArrayList<utf8> = ArrayList::new(owner_params.length() + 1)
                combined_args.push(resolved)
                let mut owner_index: usize = 0
                while owner_index < owner_params.length() {
                    combined_params.push(owner_params⁅owner_index⁆)
                    owner_index = owner_index + 1
                }
                owner_index = 0
                while owner_index < owner_params.length() && owner_index < receiver_args.length() {
                    combined_args.push(receiver_args⁅owner_index⁆)
                    owner_index = owner_index + 1
                }
                let property_return: utf8 = valkyrie_substitute_type(symbol.return_type, combined_params.to_array(), combined_args.to_array())
                let mut property_target: utf8 = self.resolve_target_symbol(symbol)
                let mut property_declaration: i32 = symbol.declaration_id
                let specialized_property: ValkyrieSpecializedTarget = self.specialize_method_target(symbol, resolved)
                if specialized_property.symbol.length() > 0 {
                    property_target = specialized_property.symbol
                    property_declaration = specialized_property.declaration
                }
                if expr_id >= 0 && expr_id < self._call_symbols.length() as i32 {
                    self._call_symbols⁅expr_id as usize⁆ = property_target
                    self._call_declarations⁅expr_id as usize⁆ = property_declaration
                }
                if expr_id >= 0 && expr_id < self._method_receivers.length() as i32 {
                    self._method_receivers⁅expr_id as usize⁆ = object_id
                }
                return property_return
            }
            property_cursor = self._method_next⁅property_cursor as usize⁆
        }
        return ""
    }

    micro try_index_operator(mut self, expr_id: i32, object_id: i32, object_type: utf8, index_id: i32, span: ValkyrieSpan) -> utf8 {
        let unwrapped: utf8 = valkyrie_unwrap_reference(object_type)
        let mut resolved: utf8 = unwrapped
        let mut alias_guard: i32 = 0
        while alias_guard < 8 {
            let alias: utf8 = self.valkyrie_alias_target(resolved)
            if alias.length() > 0 {
                resolved = alias
                alias_guard = alias_guard + 1
            }
            else {
                break
            }
        }
        let receiver_base: utf8 = self.method_owner_key_resolved(resolved)
        let mut index_operator_name: utf8 = "[ ]"
        let module: ValkyrieModule = self._modules⁅self._current_module⁆
        if expr_id >= 0 && expr_id < module.expressions.length() as i32 {
            let expr: ValkyrieExpression = module.expressions⁅expr_id as usize⁆
            match expr.kind {
                case Index { object, index, cardinal }:
                    if cardinal {
                        index_operator_name = "⁅ ⁆"
                    }
                else:
                    ()
            }
        }
        let mut found: i32 = -1
        let mut symbol_cursor: i64 = self.method_candidates_head(receiver_base, index_operator_name)
        while symbol_cursor >= 0 {
            let symbol_index: usize = self._method_entries⁅symbol_cursor as usize⁆ as usize
            let symbol: ValkyrieFunctionSymbol = self._symbols⁅symbol_index⁆
            if symbol.param_types.length() == 2
                && self.symbol_visible_from(symbol, self._current_module) {
                if found >= 0 {
                    self.fail_at_with_arguments(
                        Typecheck,
                        "valkyrie.typecheck.ambiguous_index",
                        "",
                        [DiagnosticArgument { name: "type", value: object_type }],
                        self._current_module,
                        span
                    )
                    return ""
                }
                found = symbol_index as i32
            }
            symbol_cursor = self._method_next⁅symbol_cursor as usize⁆
        }
        if found < 0 {
            return ""
        }
        let chosen: ValkyrieFunctionSymbol = self._symbols⁅found as usize⁆
        self._call_symbols⁅expr_id as usize⁆ = self.resolve_target_symbol(chosen)
        if expr_id >= 0 && expr_id < self._call_declarations.length() as i32 {
            self._call_declarations⁅expr_id as usize⁆ = chosen.declaration_id
        }
        if expr_id >= 0 && expr_id < self._method_receivers.length() as i32 {
            self._method_receivers⁅expr_id as usize⁆ = object_id
        }
        let owner_params: [utf8] = valkyrie_owner_type_parameters(chosen.owner_type)
        let receiver_args: [utf8] = valkyrie_type_arguments(unwrapped)
        let mut combined_params: ArrayList<utf8> = ArrayList::new(owner_params.length() + 1)
        combined_params.push("Self")
        let mut combined_args: ArrayList<utf8> = ArrayList::new(owner_params.length() + 1)
        combined_args.push(unwrapped)
        let mut owner_index: usize = 0
        while owner_index < owner_params.length() {
            combined_params.push(owner_params⁅owner_index⁆)
            owner_index = owner_index + 1
        }
        owner_index = 0
        while owner_index < owner_params.length() && owner_index < receiver_args.length() {
            combined_args.push(receiver_args⁅owner_index⁆)
            owner_index = owner_index + 1
        }
        return valkyrie_substitute_type(chosen.return_type, combined_params.to_array(), combined_args.to_array())
    }

    micro index_set_operator_type(mut self, object_type: utf8, cardinal: bool, span: ValkyrieSpan) -> utf8 {
        let unwrapped: utf8 = valkyrie_unwrap_reference(object_type)
        let mut resolved: utf8 = unwrapped
        let mut alias_guard: i32 = 0
        while alias_guard < 8 {
            let alias: utf8 = self.valkyrie_alias_target(resolved)
            if alias.length() > 0 {
                resolved = alias
                alias_guard = alias_guard + 1
            }
            else {
                break
            }
        }
        let receiver_base: utf8 = self.method_owner_key_resolved(resolved)
        let mut set_operator_name: utf8 = "[ ]="
        if cardinal {
            set_operator_name = "⁅ ⁆="
        }
        let mut found: i32 = -1
        let mut symbol_cursor: i64 = self.method_candidates_head(receiver_base, set_operator_name)
        while symbol_cursor >= 0 {
            let symbol_index: usize = self._method_entries⁅symbol_cursor as usize⁆ as usize
            let symbol: ValkyrieFunctionSymbol = self._symbols⁅symbol_index⁆
            if symbol.param_types.length() == 3
                && self.symbol_visible_from(symbol, self._current_module) {
                if found >= 0 {
                    self.fail_at_with_arguments(
                        Typecheck,
                        "valkyrie.typecheck.ambiguous_index_write",
                        "",
                        [DiagnosticArgument { name: "type", value: object_type }],
                        self._current_module,
                        span
                    )
                    return ""
                }
                found = symbol_index as i32
            }
            symbol_cursor = self._method_next⁅symbol_cursor as usize⁆
        }
        if found < 0 {
            return ""
        }
        let chosen: ValkyrieFunctionSymbol = self._symbols⁅found as usize⁆
        let owner_params: [utf8] = valkyrie_owner_type_parameters(chosen.owner_type)
        let receiver_args: [utf8] = valkyrie_type_arguments(unwrapped)
        let mut combined_params: ArrayList<utf8> = ArrayList::new(owner_params.length() + 1)
        combined_params.push("Self")
        let mut combined_args: ArrayList<utf8> = ArrayList::new(owner_params.length() + 1)
        combined_args.push(unwrapped)
        let mut owner_index: usize = 0
        while owner_index < owner_params.length() {
            combined_params.push(owner_params⁅owner_index⁆)
            owner_index = owner_index + 1
        }
        owner_index = 0
        while owner_index < owner_params.length() && owner_index < receiver_args.length() {
            combined_args.push(receiver_args⁅owner_index⁆)
            owner_index = owner_index + 1
        }
        return valkyrie_substitute_type(chosen.param_types⁅2⁆, combined_params.to_array(), combined_args.to_array())
    }

    micro index_result_type(self, raw_type: utf8) -> utf8 {
        let ty: utf8 = self.resolve_transparent_alias(raw_type)
        let node: ValkyrieTypeNode = valkyrie_type_node(ty)
        if valkyrie_node_is_array(node) {
            return node.inner
        }
        return ""
    }

    # ── 调用解析与泛型实例化 ─────────────────────────────────

    micro symbol_target_matches(self, symbol: ValkyrieFunctionSymbol, target_path: utf8) -> bool {
        if valkyrie_namespace_path_equal(symbol.package_name, target_path) {
            return true
        }
        if valkyrie_namespace_path_equal(symbol.namespace_name, target_path) {
            return true
        }
        if valkyrie_namespace_is_prefix(target_path, symbol.namespace_name) {
            return true
        }
        return false
    }

    micro symbol_visible_from(self, symbol: ValkyrieFunctionSymbol, module_index: usize) -> bool {
        let unit: ValkyrieSourceUnit = self._units⁅module_index⁆
        if symbol.package_name == unit.package_name {
            if !self._package_graph_active {
                return true
            }
            let current_id: utf8 = if module_index < self._unit_package_ids.length() {
                self._unit_package_ids⁅module_index⁆
            }
            else {
                ""
            }
            let symbol_id: utf8 = if symbol.module_index < self._unit_package_ids.length() {
                self._unit_package_ids⁅symbol.module_index⁆
            }
            else {
                ""
            }
            if current_id.length() == 0 || symbol_id.length() == 0 || current_id == symbol_id {
                return true
            }
            return !symbol.is_private && self.package_edge_allows(current_id, symbol_id)
        }
        if symbol.is_private {
            return false
        }
        if !self._package_graph_active {
            return true
        }
        let current_id: utf8 = if module_index < self._unit_package_ids.length() {
            self._unit_package_ids⁅module_index⁆
        }
        else {
            ""
        }
        let symbol_id: utf8 = if symbol.module_index < self._unit_package_ids.length() {
            self._unit_package_ids⁅symbol.module_index⁆
        }
        else {
            ""
        }
        return self.package_edge_allows(current_id, symbol_id)
    }

    # 文件身份：普通文件按源码路径区分；特化实例复用原始文件路径，归入同一文件作用域。
    micro same_file_scope(self, left_module: usize, right_module: usize) -> bool {
        if left_module == right_module {
            return true
        }
        if left_module >= self._units.length() || right_module >= self._units.length() {
            return false
        }
        let left_path: utf8 = self._units⁅left_module⁆.path
        return left_path.length() > 0 && left_path == self._units⁅right_module⁆.path
    }

    # 导入项是否把该名称引入当前文件：glob 或整命名空间导入引入全部名称，绑定导入只引入列名。
    micro import_entry_allows_name(self, entry: ValkyrieImportIndexEntry, name: utf8) -> bool {
        if entry.glob || entry.bindings.length() == 0 {
            return true
        }
        return valkan_string_list_contains(entry.bindings, name)
    }

    # 按有效导入索引查询：该模块是否存在指向 target_path 且允许 name 的导入项。
    micro import_path_allows_name(self, module_index: usize, target_path: utf8, name: utf8) -> bool {
        if target_path.length() == 0 {
            return false
        }
        if module_index >= self._import_path_tables.length() {
            return false
        }
        let normalized: utf8 = valkyrie_normalize_separators(target_path)
        let mut cursor: i64 = self._import_path_tables⁅module_index⁆.lookup(normalized)
        while cursor >= 0 {
            let entry: ValkyrieImportIndexEntry = self._import_entries⁅cursor as usize⁆
            if self.import_entry_allows_name(entry, name) {
                return true
            }
            cursor = self._import_path_next⁅cursor as usize⁆
        }
        return false
    }

    # 候选符号可命中的导入目标：包名、命名空间及命名空间的各级段前缀。
    micro import_path_allows_symbol(self, module_index: usize, symbol: ValkyrieFunctionSymbol) -> bool {
        if self.import_path_allows_name(module_index, symbol.package_name, symbol.name) {
            return true
        }
        let mut path: utf8 = symbol.namespace_name
        while path.length() > 0 {
            if self.import_path_allows_name(module_index, path, symbol.name) {
                return true
            }
            path = valkyrie_namespace_parent(path)
        }
        return false
    }

    # 类型名可见性：同文件声明、显式限定路径，或本文件与主空间文件的普通 `using` 导入；绑定导入需引入该类型名。
    micro type_scope_allowed(self, item_ns: utf8, type_name: utf8, module_index: usize) -> bool {
        if self.type_scope_allowed_in(item_ns, type_name, module_index, self._current_module) {
            return true
        }
        # 特化实例沿用定义模块的导入，同时需要调用方作用域可见的具体类型实参。
        if self._current_module < self._specialized_scope.length() {
            let origin: i32 = self._specialized_scope⁅self._current_module⁆
            if origin >= 0 {
                return self.type_scope_allowed_in(item_ns, type_name, module_index, origin as usize)
            }
        }
        return false
    }

    micro type_scope_allowed_in(self, item_ns: utf8, type_name: utf8, module_index: usize, current_module: usize) -> bool {
        if self.same_file_scope(module_index, current_module) {
            return true
        }
        if item_ns.length() == 0 {
            return false
        }
        let normalized_type: utf8 = valkyrie_normalize_separators(type_name)
        let normalized_base: utf8 = valkyrie_normalize_separators(valkyrie_type_base(normalized_type))
        let base: utf8 = valkyrie_type_last_segment(normalized_base)
        # 显式限定路径（`std::operator::Cardinal`）直接指向声明命名空间，无需文件导入。
        if normalized_base.length() > base.length()
            && valkyrie_namespace_path_equal(normalized_base, valkyrie_normalize_separators(item_ns) ++ "." ++ base) {
            return true
        }
        let shared: i64 = self.primary_shared_module(current_module)
        if shared >= 0 && self.import_path_allows_name(shared as usize, item_ns, base) {
            return true
        }
        return self.import_path_allows_name(current_module, item_ns, base)
    }

    micro symbol_allowed_for_unqualified(self, symbol: ValkyrieFunctionSymbol, module_index: usize) -> bool {
        # 同一文件直接声明可见；同 namespace 跨文件不再隐式可见，必须显式导入。
        if self.same_file_scope(symbol.module_index, module_index) {
            return true
        }
        if !self.symbol_visible_from(symbol, module_index) {
            return false
        }
        let shared: i64 = self.primary_shared_module(module_index)
        if shared >= 0 && self.import_path_allows_symbol(shared as usize, symbol) {
            return true
        }
        return self.import_path_allows_symbol(module_index, symbol)
    }

    micro symbol_allowed_for_qualified(self, symbol: ValkyrieFunctionSymbol, module_index: usize, prefix: utf8) -> bool {
        let current_ns: utf8 = self.module_namespace(module_index)
        if prefix == current_ns && current_ns.length() > 0 {
            return true
        }
        # 显式限定路径直接指向声明命名空间/包，按导出可见性判定。
        if self.symbol_target_matches(symbol, prefix) {
            return self.symbol_visible_from(symbol, module_index)
        }
        if !self.symbol_visible_from(symbol, module_index) {
            return false
        }
        if module_index >= self._import_path_tables.length() {
            return false
        }
        # 别名或路径末段命中的导入项。
        let mut cursor: i64 = self._import_prefix_tables⁅module_index⁆.lookup(prefix)
        while cursor >= 0 {
            let entry: ValkyrieImportIndexEntry = self._import_entries⁅cursor as usize⁆
            if self.symbol_target_matches(symbol, entry.path)
                && self.import_entry_allows_name(entry, symbol.name) {
                return true
            }
            cursor = self._import_prefix_next⁅cursor as usize⁆
        }
        # 显式完整导入路径命中的导入项。
        cursor = self._import_path_tables⁅module_index⁆.lookup(prefix)
        while cursor >= 0 {
            let entry: ValkyrieImportIndexEntry = self._import_entries⁅cursor as usize⁆
            if self.symbol_target_matches(symbol, entry.path)
                && self.import_entry_allows_name(entry, symbol.name) {
                return true
            }
            cursor = self._import_path_next⁅cursor as usize⁆
        }
        return false
    }

    micro expr_is_value_receiver(self, module: ValkyrieModule, expr_id: i32) -> bool {
        if expr_id < 0 || expr_id >= module.expressions.length() as i32 {
            return false
        }
        let expr: ValkyrieExpression = module.expressions⁅expr_id as usize⁆
        match expr.kind {
            case Name { path }:
                return self.find_local(path) >= 0
            case Field { object, field }:
                return self.expr_is_value_receiver(module, object)
            else:
                return true
        }
    }

    micro is_builtin_length_receiver(self, ty: utf8) -> bool {
        return valkyrie_node_is_array(valkyrie_type_node(ty))
    }

}
