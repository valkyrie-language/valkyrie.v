namespace nyar.language.valkyrie;

using std.data.text.valkyrie;
using nyar.language.valkyrie.hir;

enums ValkyrieFlagsMethod {
    Contains
    Intersects
    Insert
    Remove
    IsEmpty
    Bits
    Unknown
}

micro parse_valkyrie_flags_method(name: utf8) -> ValkyrieFlagsMethod {
    if name == "contains" {
        return Contains
    }
    if name == "intersects" {
        return Intersects
    }
    if name == "insert" {
        return Insert
    }
    if name == "remove" {
        return Remove
    }
    if name == "is_empty" {
        return IsEmpty
    }
    if name == "bits" {
        return Bits
    }
    return Unknown
}

imply ValkyrieAnalyzer {
    micro check_binary_type(mut self, expr_id: i32, op: ValkyrieBinaryOperator, left_id: i32, left_type: utf8, right_id: i32, right_type: utf8) -> utf8 {
        if valkyrie_binary_operator_is_logical(op) {
            if !valkyrie_type_is_bool(left_type) || !valkyrie_type_is_bool(right_type) {
                self.fail_at_with_arguments(
                    Typecheck,
                    "VAL_TYPECHECK_BINARY_LOGICAL",
                    "",
                    [
                        DiagnosticArgument { name: "left", value: left_type },
                        DiagnosticArgument { name: "right", value: right_type }
                    ],
                    self._current_module,
                    self.span_of_expr(left_id)
                )
                return ""
            }
            return "bool"
        }
        if valkyrie_binary_operator_is_comparison(op) {
            if left_type == right_type && self.flags_type_exists(left_type) {
                if valkyrie_binary_operator_is_equality(op) {
                    return "bool"
                }
                self.fail_at_with_arguments(
                    Typecheck,
                    "VAL_TYPECHECK_BINARY_FLAGS_EQ",
                    "",
                    [DiagnosticArgument { name: "type", value: left_type }],
                    self._current_module,
                    self.span_of_expr(left_id)
                )
                return ""
            }
            let common: utf8 = self.normalize_common_type(left_id, left_type, right_id, right_type)
            if common.length() == 0 {
                self.fail_at_with_arguments(
                    Typecheck,
                    "VAL_TYPECHECK_BINARY_COMPARE",
                    "",
                    [
                        DiagnosticArgument { name: "left", value: left_type },
                        DiagnosticArgument { name: "right", value: right_type }
                    ],
                    self._current_module,
                    self.span_of_expr(left_id)
                )
                return ""
            }
            return "bool"
        }
        if valkyrie_binary_operator_is_range(op) {
            return "range"
        }
        if valkyrie_binary_operator_is_concat(op) {
            if valkyrie_type_is_text(left_type) && valkyrie_type_is_text(right_type) {
                return "utf8"
            }
            if left_type == right_type && left_type.starts_with("[") {
                return left_type
            }
            self.fail_at_with_arguments(
                Typecheck,
                "VAL_TYPECHECK_BINARY_CONCAT",
                "",
                [
                    DiagnosticArgument { name: "left", value: left_type },
                    DiagnosticArgument { name: "right", value: right_type }
                ],
                self._current_module,
                self.span_of_expr(left_id)
            )
            return ""
        }
        # 算术与位运算
        if valkyrie_is_numeric_type(left_type) && valkyrie_is_numeric_type(right_type) {
            let common: utf8 = self.normalize_common_type(left_id, left_type, right_id, right_type)
            if common.length() > 0 {
                return common
            }
        }
        if valkyrie_binary_operator_is_bitwise(op) && valkyrie_is_integer_type(left_type) && valkyrie_is_integer_type(right_type) {
            let common: utf8 = self.normalize_common_type(left_id, left_type, right_id, right_type)
            if common.length() > 0 {
                return common
            }
        }
        if valkyrie_binary_operator_is_flags_combine(op) && left_type == right_type && self.flags_type_exists(left_type) {
            return left_type
        }
        let custom_type: utf8 = self.try_custom_binary_operator(expr_id, op, left_id, left_type, right_id, right_type)
        if self._failed {
            return ""
        }
        if custom_type.length() > 0 {
            return custom_type
        }
        self.fail_at_with_arguments(
            Typecheck,
            "VAL_TYPECHECK_BINARY_OPERANDS",
            "",
            [
                DiagnosticArgument { name: "left", value: left_type },
                DiagnosticArgument { name: "op", value: valkyrie_binary_operator_text(op) },
                DiagnosticArgument { name: "right", value: right_type }
            ],
            self._current_module,
            self.span_of_expr(left_id)
        )
        return ""
    }

    # 开放类型与自定义运算符：按左操作数所有者、运算符符号与参数实例解析，不按短名猜。
    micro try_custom_binary_operator(
        mut self,
        expr_id: i32,
        op: ValkyrieBinaryOperator,
        left_id: i32,
        left_type: utf8,
        right_id: i32,
        right_type: utf8
    ) -> utf8 {
        let op_text: utf8 = valkyrie_binary_operator_text(op)
        let left_base: utf8 = valkyrie_type_last_segment(valkyrie_type_base(valkyrie_unwrap_reference(left_type)))
        let mut selected: i32 = -1
        let mut selected_return: utf8 = ""
        let mut symbol_index: usize = 0
        while symbol_index < self._symbols.length() {
            let symbol: ValkyrieFunctionSymbol = self._symbols⁅symbol_index⁆
            if symbol.name == op_text && symbol.param_types.length() == 2 && self.symbol_visible_from(symbol, self._current_module) {
                let owner_base: utf8 = valkyrie_type_last_segment(valkyrie_type_base(symbol.owner_type))
                if owner_base == left_base {
                    let owner_params: [utf8] = valkyrie_owner_type_parameters(symbol.owner_type)
                    let owner_args: [utf8] = valkyrie_type_arguments(valkyrie_unwrap_reference(left_type))
                    let mut combined_params: [utf8] = ["Self"]
                    let mut combined_args: [utf8] = [left_type]
                    let mut owner_index: usize = 0
                    while owner_index < owner_params.length() {
                        combined_params = valkan_push(combined_params, owner_params⁅owner_index⁆)
                        owner_index = owner_index + 1
                    }
                    owner_index = 0
                    while owner_index < owner_params.length() && owner_index < owner_args.length() {
                        combined_args = valkan_push(combined_args, owner_args⁅owner_index⁆)
                        owner_index = owner_index + 1
                    }
                    let self_param: utf8 = valkyrie_substitute_type(symbol.param_types⁅0⁆, combined_params, combined_args)
                    let other_param: utf8 = valkyrie_substitute_type(symbol.param_types⁅1⁆, combined_params, combined_args)
                    if self.types_compatible(self_param, left_type, left_id) && self.types_compatible(other_param, right_type, right_id) {
                        if selected >= 0 {
                            self.fail_at_with_arguments(
                                Typecheck,
                                "VAL_TYPECHECK_AMBIGUOUS_OPERATOR",
                                "",
                                [
                                    DiagnosticArgument { name: "op", value: op_text },
                                    DiagnosticArgument { name: "type", value: left_type }
                                ],
                                self._current_module,
                                self.span_of_expr(expr_id)
                            )
                            return ""
                        }
                        selected = symbol_index as i32
                        selected_return = valkyrie_substitute_type(symbol.return_type, combined_params, combined_args)
                    }
                }
            }
            symbol_index = symbol_index + 1
        }
        if selected < 0 {
            return ""
        }
        let chosen: ValkyrieFunctionSymbol = self._symbols⁅selected as usize⁆
        if expr_id >= 0 && expr_id < self._call_symbols.length() as i32 {
            self._call_symbols⁅expr_id as usize⁆ = self.resolve_target_symbol(chosen)
        }
        if expr_id >= 0 && expr_id < self._method_receivers.length() as i32 {
            self._method_receivers⁅expr_id as usize⁆ = left_id
        }
        return selected_return
    }

    micro span_of_expr(self, expr_id: i32) -> ValkyrieSpan {
        if expr_id < 0 || expr_id as usize >= self._modules⁅self._current_module⁆.expressions.length() {
            return ValkyrieSpan { start: 0, stop: 0 }
        }
        return self._modules⁅self._current_module⁆.expressions⁅expr_id as usize⁆.span
    }

    micro check_array_literal(mut self, expr_id: i32, elements: [i32], span: ValkyrieSpan) -> utf8 {
        if elements.length() == 0 {
            self.set_expr_type(expr_id, "[]")
            return "[]"
        }
        let mut element_type: utf8 = self.check_expr(elements⁅0⁆)
        if self._failed {
            return ""
        }
        let mut index: usize = 1
        while index < elements.length() && !self._failed {
            let current: utf8 = self.check_expr(elements⁅index⁆)
            if self._failed {
                return ""
            }
            if !self.types_compatible(element_type, current, elements⁅index⁆) {
                let unified: utf8 = self.normalize_common_type(elements⁅0⁆, element_type, elements⁅index⁆, current)
                if unified.length() == 0 {
                    self.fail_at_with_arguments(
                        Typecheck,
                        "VAL_TYPECHECK_ARRAY_LITERAL",
                        "",
                        [
                            DiagnosticArgument { name: "first", value: element_type },
                            DiagnosticArgument { name: "second", value: current }
                        ],
                        self._current_module,
                        span
                    )
                    return ""
                }
                element_type = unified
            }
            index = index + 1
        }
        let array_type: utf8 = "[" ++ element_type ++ "]"
        self.set_expr_type(expr_id, array_type)
        return array_type
    }

    micro check_tuple_literal(mut self, expr_id: i32, elements: [i32]) -> utf8 {
        let hint: utf8 = valkyrie_trim_type_text(self._expected_type_hint)
        let mut hint_parts: [utf8] = []
        let mut has_hint_tuple: bool = false
        if hint.length() >= 3 && hint.starts_with("(") && hint.ends_with(")") {
            hint_parts = valkyrie_split_type_list(hint.slice(1, hint.length() - 2))
            if hint_parts.length() == elements.length() {
                has_hint_tuple = true
            }
        }
        let mut tuple_type: utf8 = "("
        let mut index: usize = 0
        while index < elements.length() {
            let saved_hint: utf8 = self._expected_type_hint
            if has_hint_tuple {
                self._expected_type_hint = hint_parts⁅index⁆.trim()
            }
            let mut element_type: utf8 = self.check_expr(elements⁅index⁆)
            self._expected_type_hint = saved_hint
            if self._failed {
                return ""
            }
            if has_hint_tuple {
                let expected_element: utf8 = valkyrie_trim_type_text(hint_parts⁅index⁆)
                if valkyrie_is_numeric_type(expected_element) && valkyrie_type_is_default_integer(element_type)
                    && self.ast_expr_is_unsuffixed_integer(elements⁅index⁆) {
                    element_type = expected_element
                    self.set_expr_type(elements⁅index⁆, expected_element)
                }
            }
            if index > 0 {
                tuple_type = tuple_type ++ ","
            }
            tuple_type = tuple_type ++ valkyrie_trim_type_text(element_type)
            index = index + 1
        }
        if elements.length() == 1 {
            tuple_type = tuple_type ++ ","
        }
        tuple_type = tuple_type ++ ")"
        self.set_expr_type(expr_id, tuple_type)
        return tuple_type
    }

    micro try_bare_variant(mut self, expr_id: i32, path: utf8) -> utf8 {
        let normalized: utf8 = path.replace("::", ".")
        if valkyrie_last_separator_index(normalized) >= 0 {
            return ""
        }
        let mut matches: i32 = 0
        let mut found_type: utf8 = ""
        let mut candidate_types: [utf8] = []
        let mut module_index: usize = 0
        while module_index < self._modules.length() {
            let module: ValkyrieModule = self._modules⁅module_index⁆
            let mut unite_index: usize = 0
            while unite_index < module.unites.length() {
                let item: ValkyrieUnite = module.unites⁅unite_index⁆
                if self.variant_namespace_allowed(module.namespace_path, normalized, module_index) {
                    let mut variant_index: usize = 0
                    while variant_index < item.variants.length() {
                        let variant: ValkyrieVariant = item.variants⁅variant_index⁆
                        if variant.name == normalized && variant.fields.length() == 0 {
                            matches = matches + 1
                            found_type = item.name.name
                            candidate_types = valkan_push(candidate_types, item.name.name)
                        }
                        variant_index = variant_index + 1
                    }
                }
                unite_index = unite_index + 1
            }
            let mut enum_index: usize = 0
            while enum_index < module.enum_declarations.length() {
                let item: ValkyrieEnum = module.enum_declarations⁅enum_index⁆
                if self.variant_namespace_allowed(module.namespace_path, normalized, module_index) {
                    let mut variant_index: usize = 0
                    while variant_index < item.variants.length() {
                        if item.variants⁅variant_index⁆ == normalized {
                            matches = matches + 1
                            found_type = item.name.name
                            candidate_types = valkan_push(candidate_types, item.name.name)
                        }
                        variant_index = variant_index + 1
                    }
                }
                enum_index = enum_index + 1
            }
            module_index = module_index + 1
        }
        if matches > 1 && self._expected_type_hint.length() > 0 {
            let mut filtered: i32 = 0
            let mut filtered_type: utf8 = ""
            let mut candidate_index: usize = 0
            while candidate_index < candidate_types.length() {
                let candidate: utf8 = candidate_types⁅candidate_index⁆
                if self._expected_type_hint == candidate
                    || valkyrie_type_last_segment(valkyrie_type_base(self._expected_type_hint)) == candidate
                    || self._expected_type_hint.replace(candidate, "").length() < self._expected_type_hint.length() {
                    filtered = filtered + 1
                    filtered_type = candidate
                }
                candidate_index = candidate_index + 1
            }
            if filtered == 1 {
                matches = 1
                found_type = filtered_type
            }
        }
        if matches != 1 {
            return ""
        }
        self.set_expr_type(expr_id, found_type)
        if expr_id >= 0 && expr_id < self._variant_types.length() as i32 {
            self._variant_types⁅expr_id as usize⁆ = found_type
            self._variant_names⁅expr_id as usize⁆ = normalized
        }
        return found_type
    }

    micro iterable_element_type(self, iterable_id: i32, iterable_type: utf8) -> utf8 {
        let module: ValkyrieModule = self._modules⁅self._current_module⁆
        let expr_count: i32 = module.expressions.length() as i32
        if iterable_id >= 0 && iterable_id < expr_count {
            let expr: ValkyrieExpression = module.expressions⁅iterable_id as usize⁆
            match expr.kind {
                case Binary { op, left, right }:
                    match op {
                        case Range:
                            let left_type: utf8 = self.expr_type(left)
                            if left_type.length() > 0 {
                                return left_type
                            }
                            return "usize"
                        else:
                            ()
                    }
                else:
                    ()
            }
        }
        let ty: utf8 = valkyrie_trim_type_text(iterable_type)
        if valkyrie_type_is_array_sugar(ty) {
            return ty.slice(1, ty.length() - 2)
        }
        if valkyrie_type_is_array_container(ty) {
            return valkyrie_type_generic_first_arg(ty)
        }
        if valkyrie_is_integer_type(ty) {
            return ty
        }
        return "any"
    }

    micro lambda_expression_type(self, function_index: i32) -> utf8 {
        if function_index < 0 || function_index as usize >= self._modules⁅self._current_module⁆.functions.length() {
            return "unit"
        }
        let fn_decl: ValkyrieFunction = self._modules⁅self._current_module⁆.functions⁅function_index as usize⁆
        let mut text: utf8 = "micro("
        let mut index: usize = 0
        while index < fn_decl.parameters.length() {
            if index > 0 {
                text = text ++ ","
            }
            text = text ++ valkyrie_trim_type_text(fn_decl.parameters⁅index⁆.ty)
            index = index + 1
        }
        text = text ++ ")->" ++ valkyrie_trim_type_text(fn_decl.return_type)
        return text
    }

    micro variant_namespace_allowed(self, item_ns: utf8, variant_name: utf8, module_index: usize) -> bool {
        if module_index == self._current_module {
            return true
        }
        let current_ns: utf8 = self.module_namespace(self._current_module)
        let normalized_ns: utf8 = item_ns.replace("::", ".")
        if normalized_ns == current_ns {
            return true
        }
        if normalized_ns == "std.types" {
            return true
        }
        let current_module: ValkyrieModule = self._modules⁅self._current_module⁆
        let mut index: usize = 0
        while index < current_module.imports.length() {
            let import_item: ValkyrieImport = current_module.imports⁅index⁆
            let normalized_path: utf8 = import_item.path.replace("::", ".")
            if normalized_path == normalized_ns {
                if import_item.glob || import_item.bindings.length() == 0 || valkan_string_list_contains(import_item.bindings, variant_name) {
                    return true
                }
            }
            index = index + 1
        }
        return false
    }

    micro try_record_variant_literal(mut self, expr_id: i32, variant_name: utf8, field_names: [utf8], field_values: [i32], span: ValkyrieSpan) -> utf8 {
        let mut matches: i32 = 0
        let mut found_type: utf8 = ""
        let mut found_fields: [ValkyrieField] = []
        let mut found_params: [utf8] = []
        let mut candidate_types: [utf8] = []
        let mut candidate_fields: [[ValkyrieField]] = []
        let mut candidate_params: [[utf8]] = []
        let mut module_index: usize = 0
        while module_index < self._modules.length() {
            let module: ValkyrieModule = self._modules⁅module_index⁆
            let mut unite_index: usize = 0
            while unite_index < module.unites.length() {
                let item: ValkyrieUnite = module.unites⁅unite_index⁆
                if self.variant_namespace_allowed(module.namespace_path, variant_name, module_index) {
                    let mut variant_index: usize = 0
                    while variant_index < item.variants.length() {
                        let variant: ValkyrieVariant = item.variants⁅variant_index⁆
                        if variant.name == variant_name && variant.fields.length() > 0 {
                            matches = matches + 1
                            found_type = item.name.name
                            found_fields = variant.fields
                            found_params = item.type_parameters
                            candidate_types = valkan_push(candidate_types, item.name.name)
                            candidate_fields = valkan_push(candidate_fields, variant.fields)
                            candidate_params = valkan_push(candidate_params, item.type_parameters)
                        }
                        variant_index = variant_index + 1
                    }
                }
                unite_index = unite_index + 1
            }
            module_index = module_index + 1
        }
        if matches > 1 {
            let mut filtered: i32 = 0
            let mut filtered_index: i32 = -1
            let mut candidate_index: usize = 0
            while candidate_index < candidate_types.length() {
                let candidate: utf8 = candidate_types⁅candidate_index⁆
                let in_return: bool = self._current_return_type.replace(candidate, "").length() < self._current_return_type.length()
                let in_hint: bool = self._expected_type_hint.replace(candidate, "").length() < self._expected_type_hint.length()
                if in_return || in_hint {
                    filtered = filtered + 1
                    filtered_index = candidate_index as i32
                }
                candidate_index = candidate_index + 1
            }
            if filtered == 1 {
                matches = 1
                found_type = candidate_types⁅filtered_index as usize⁆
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
                "VAL_TYPECHECK_VARIANT_FIELD_COUNT",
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
                    "VAL_TYPECHECK_VARIANT_MISSING_FIELD",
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
                    "VAL_TYPECHECK_VARIANT_UNKNOWN_FIELD",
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
                    let outer_base: utf8 = valkyrie_type_last_segment(valkyrie_type_base(outer_hint))
                    if outer_base == valkyrie_type_last_segment(valkyrie_type_base(found_type)) {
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
                    "VAL_TYPECHECK_VARIANT_FIELD_TYPE",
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
                if bindings⁅slot_index⁆.length() == 0 && outcome.bindings⁅slot_index⁆.length() > 0 {
                    binding_args⁅slot_index⁆ = field_values⁅index⁆
                }
                slot_index = slot_index + 1
            }
            bindings = outcome.bindings
            index = index + 1
        }
        if found_params.length() > 0 && self._expected_type_hint.length() > 0 {
            let hint_base: utf8 = valkyrie_type_last_segment(valkyrie_type_base(self._expected_type_hint))
            if hint_base == valkyrie_type_last_segment(valkyrie_type_base(found_type)) {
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
                                "VAL_TYPECHECK_VARIANT_GENERIC_CONFLICT",
                                "",
                                [DiagnosticArgument { name: "variant", value: found_type ++ "." ++ variant_name }],
                                self._current_module,
                                span
                            )
                            return ""
                        }
                        else if valkyrie_is_numeric_type(expected) && valkyrie_type_is_default_integer(bound)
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
                        "VAL_TYPECHECK_VARIANT_GENERIC_INFER",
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
                    "VAL_TYPECHECK_VARIANT_FIELD_TYPE",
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
            if valkyrie_is_numeric_type(declared_resolved) && valkyrie_type_is_default_integer(value_type)
                && self.ast_expr_is_unsuffixed_integer(field_values⁅index⁆) {
                self.set_expr_type(field_values⁅index⁆, declared_resolved)
            }
            index = index + 1
        }
        let mut result_type: utf8 = found_type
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
            result_type = found_type ++ "<" ++ generic_args ++ ">"
        }
        self.set_expr_type(expr_id, result_type)
        if expr_id >= 0 && expr_id < self._variant_types.length() as i32 {
            self._variant_types⁅expr_id as usize⁆ = found_type
            self._variant_names⁅expr_id as usize⁆ = variant_name
        }
        return result_type
    }

    micro check_struct_literal(mut self, expr_id: i32, type_name: utf8, field_names: [utf8], field_values: [i32], span: ValkyrieSpan) -> utf8 {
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
            let hint_base: utf8 = valkyrie_type_last_segment(valkyrie_type_base(self._expected_type_hint))
            let resolved_base: utf8 = valkyrie_type_last_segment(valkyrie_type_base(resolved_type))
            if hint_base == resolved_base && valkyrie_type_arguments(self._expected_type_hint).length() > 0 {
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
                "VAL_TYPECHECK_UNKNOWN_STRUCTURE_TYPE",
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
                    "VAL_TYPECHECK_FIELD_MISSING",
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
                    "VAL_TYPECHECK_STRUCT_FIELD_TYPE",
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

    micro struct_field_type(self, raw_type: utf8, field: utf8) -> utf8 {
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
        let mut module_index: usize = 0
        while module_index < self._modules.length() {
            let module: ValkyrieModule = self._modules⁅module_index⁆
            let mut index: usize = 0
            while index < module.structures.length() {
                let item: ValkyrieStructure = module.structures⁅index⁆
                if item.name.name == base {
                    let mut field_index: usize = 0
                    while field_index < item.fields.length() {
                        if item.fields⁅field_index⁆.name == field {
                            let owner_params: [utf8] = item.type_parameters
                            let owner_args: [utf8] = valkyrie_type_arguments(resolved)
                            return valkyrie_substitute_type(item.fields⁅field_index⁆.ty, owner_params, owner_args)
                        }
                        field_index = field_index + 1
                    }
                }
                index = index + 1
            }
            module_index = module_index + 1
        }
        return ""
    }

    micro zero_arg_property_type(self, raw_type: utf8, property: utf8) -> utf8 {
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
        let base: utf8 = valkyrie_type_last_segment(valkyrie_type_base(resolved))
        let receiver_args: [utf8] = valkyrie_type_arguments(resolved)
        let mut symbol_index: usize = 0
        while symbol_index < self._symbols.length() {
            let symbol: ValkyrieFunctionSymbol = self._symbols⁅symbol_index⁆
            if symbol.name == property && symbol.param_types.length() == 1 {
                let owner_base: utf8 = valkyrie_type_last_segment(valkyrie_type_base(symbol.owner_type))
                if owner_base == base && self.symbol_visible_from(symbol, self._current_module) {
                    let owner_params: [utf8] = valkyrie_owner_type_parameters(symbol.owner_type)
                    let mut combined_params: [utf8] = ["Self"]
                    let mut combined_args: [utf8] = [resolved]
                    let mut owner_index: usize = 0
                    while owner_index < owner_params.length() {
                        combined_params = valkan_push(combined_params, owner_params⁅owner_index⁆)
                        owner_index = owner_index + 1
                    }
                    owner_index = 0
                    while owner_index < owner_params.length() && owner_index < receiver_args.length() {
                        combined_args = valkan_push(combined_args, receiver_args⁅owner_index⁆)
                        owner_index = owner_index + 1
                    }
                    return valkyrie_substitute_type(symbol.return_type, combined_params, combined_args)
                }
            }
            symbol_index = symbol_index + 1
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
        let receiver_base: utf8 = valkyrie_type_last_segment(valkyrie_type_base(resolved))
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
        let mut symbol_index: usize = 0
        while symbol_index < self._symbols.length() {
            let symbol: ValkyrieFunctionSymbol = self._symbols⁅symbol_index⁆
            if symbol.name == index_operator_name && symbol.param_types.length() == 2 {
                let owner_base: utf8 = valkyrie_type_last_segment(valkyrie_type_base(symbol.owner_type))
                if owner_base == receiver_base && self.symbol_visible_from(symbol, self._current_module) {
                    if found >= 0 {
                        self.fail_at_with_arguments(
                            Typecheck,
                            "VAL_TYPECHECK_AMBIGUOUS_INDEX",
                            "",
                            [DiagnosticArgument { name: "type", value: object_type }],
                            self._current_module,
                            span
                        )
                        return ""
                    }
                    found = symbol_index as i32
                }
            }
            symbol_index = symbol_index + 1
        }
        if found < 0 {
            return ""
        }
        let chosen: ValkyrieFunctionSymbol = self._symbols⁅found as usize⁆
        self._call_symbols⁅expr_id as usize⁆ = self.resolve_target_symbol(chosen)
        if expr_id >= 0 && expr_id < self._method_receivers.length() as i32 {
            self._method_receivers⁅expr_id as usize⁆ = object_id
        }
        let owner_params: [utf8] = valkyrie_owner_type_parameters(chosen.owner_type)
        let receiver_args: [utf8] = valkyrie_type_arguments(unwrapped)
        let mut combined_params: [utf8] = ["Self"]
        let mut combined_args: [utf8] = [unwrapped]
        let mut owner_index: usize = 0
        while owner_index < owner_params.length() {
            combined_params = valkan_push(combined_params, owner_params⁅owner_index⁆)
            owner_index = owner_index + 1
        }
        owner_index = 0
        while owner_index < owner_params.length() && owner_index < receiver_args.length() {
            combined_args = valkan_push(combined_args, receiver_args⁅owner_index⁆)
            owner_index = owner_index + 1
        }
        return valkyrie_substitute_type(chosen.return_type, combined_params, combined_args)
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
        let receiver_base: utf8 = valkyrie_type_last_segment(valkyrie_type_base(resolved))
        let mut set_operator_name: utf8 = "[ ]="
        if cardinal {
            set_operator_name = "⁅ ⁆="
        }
        let mut found: i32 = -1
        let mut symbol_index: usize = 0
        while symbol_index < self._symbols.length() {
            let symbol: ValkyrieFunctionSymbol = self._symbols⁅symbol_index⁆
            if symbol.name == set_operator_name && symbol.param_types.length() == 3 {
                let owner_base: utf8 = valkyrie_type_last_segment(valkyrie_type_base(symbol.owner_type))
                if owner_base == receiver_base && self.symbol_visible_from(symbol, self._current_module) {
                    if found >= 0 {
                        self.fail_at_with_arguments(
                            Typecheck,
                            "VAL_TYPECHECK_AMBIGUOUS_INDEX_WRITE",
                            "",
                            [DiagnosticArgument { name: "type", value: object_type }],
                            self._current_module,
                            span
                        )
                        return ""
                    }
                    found = symbol_index as i32
                }
            }
            symbol_index = symbol_index + 1
        }
        if found < 0 {
            return ""
        }
        let chosen: ValkyrieFunctionSymbol = self._symbols⁅found as usize⁆
        let owner_params: [utf8] = valkyrie_owner_type_parameters(chosen.owner_type)
        let receiver_args: [utf8] = valkyrie_type_arguments(unwrapped)
        let mut combined_params: [utf8] = ["Self"]
        let mut combined_args: [utf8] = [unwrapped]
        let mut owner_index: usize = 0
        while owner_index < owner_params.length() {
            combined_params = valkan_push(combined_params, owner_params⁅owner_index⁆)
            owner_index = owner_index + 1
        }
        owner_index = 0
        while owner_index < owner_params.length() && owner_index < receiver_args.length() {
            combined_args = valkan_push(combined_args, receiver_args⁅owner_index⁆)
            owner_index = owner_index + 1
        }
        return valkyrie_substitute_type(chosen.param_types⁅2⁆, combined_params, combined_args)
    }

    micro index_result_type(self, raw_type: utf8) -> utf8 {
        let ty: utf8 = valkyrie_trim_type_text(raw_type)
        if ty.starts_with("[") && ty.ends_with("]") && ty.length() >= 3 {
            return ty.slice(1, ty.length() - 2)
        }
        return ""
    }

    # ── 调用解析与泛型实例化 ─────────────────────────────────

    micro symbol_target_matches(self, symbol: ValkyrieFunctionSymbol, target_path: utf8) -> bool {
        let normalized: utf8 = target_path.replace("::", ".")
        if symbol.package_name == normalized {
            return true
        }
        if symbol.namespace_name == normalized {
            return true
        }
        if symbol.symbol.starts_with(normalized ++ ".") {
            return true
        }
        return false
    }

    micro symbol_visible_from(self, symbol: ValkyrieFunctionSymbol, module_index: usize) -> bool {
        let unit: ValkyrieSourceUnit = self._units⁅module_index⁆
        if symbol.package_name == unit.package_name {
            return true
        }
        return !symbol.is_private
    }

    micro symbol_allowed_for_unqualified(self, symbol: ValkyrieFunctionSymbol, module_index: usize) -> bool {
        let module: ValkyrieModule = self._modules⁅module_index⁆
        let unit: ValkyrieSourceUnit = self._units⁅module_index⁆
        let current_ns: utf8 = self.module_namespace(module_index)
        if symbol.package_name == unit.package_name {
            return true
        }
        if current_ns.length() > 0 && symbol.namespace_name == current_ns {
            return true
        }
        let mut index: usize = 0
        while index < module.imports.length() {
            let item: ValkyrieImport = module.imports⁅index⁆
            if self.symbol_target_matches(symbol, item.path) {
                if item.glob || item.bindings.length() == 0 {
                    if self.symbol_visible_from(symbol, module_index) {
                        return true
                    }
                }
                else if valkan_string_list_contains(item.bindings, symbol.name) && self.symbol_visible_from(symbol, module_index) {
                    return true
                }
            }
            index = index + 1
        }
        return false
    }

    micro symbol_allowed_for_qualified(self, symbol: ValkyrieFunctionSymbol, module_index: usize, prefix: utf8) -> bool {
        let module: ValkyrieModule = self._modules⁅module_index⁆
        let current_ns: utf8 = self.module_namespace(module_index)
        if prefix == current_ns && current_ns.length() > 0 {
            return true
        }
        if self.symbol_target_matches(symbol, prefix) {
            return self.symbol_visible_from(symbol, module_index)
        }
        let mut index: usize = 0
        while index < module.imports.length() {
            let item: ValkyrieImport = module.imports⁅index⁆
            let normalized_path: utf8 = item.path.replace("::", ".")
            let last_path: utf8 = valkyrie_last_segment_after_dot(normalized_path)
            let matches_alias: bool = (item.alias.length() > 0 && item.alias == prefix)
                || (item.alias.length() == 0 && last_path == prefix)
                || normalized_path == prefix
            if matches_alias && self.symbol_target_matches(symbol, normalized_path) {
                if self.symbol_visible_from(symbol, module_index) {
                    return true
                }
            }
            index = index + 1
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
        return ty.starts_with("[") && ty.ends_with("]")
    }

    micro candidate_bound_assoc(self, candidate: ValkyrieFunctionSymbol, full_ids: [i32], full_types: [utf8]) -> ValkyrieBoundMap {
        let mut result_params: [utf8] = []
        let mut result_args: [utf8] = []
        if candidate.module_index < 0 || candidate.function_index < 0 {
            return ValkyrieBoundMap { params: result_params, args: result_args }
        }
        let candidate_module_index: usize = candidate.module_index as usize
        if candidate_module_index >= self._modules.length() {
            return ValkyrieBoundMap { params: result_params, args: result_args }
        }
        let candidate_module: ValkyrieModule = self._modules⁅candidate_module_index⁆
        let candidate_function_index: usize = candidate.function_index as usize
        if candidate_function_index >= candidate_module.functions.length() {
            return ValkyrieBoundMap { params: result_params, args: result_args }
        }
        let candidate_decl: ValkyrieFunction = candidate_module.functions⁅candidate_function_index⁆
        if candidate_decl.bounds.length() == 0 {
            return ValkyrieBoundMap { params: result_params, args: result_args }
        }
        let mut preliminary: [utf8] = valkan_empty_strings(candidate.type_parameters.length())
        let mut bind_index: usize = 0
        while bind_index < candidate.param_types.length() && bind_index < full_types.length() {
            let outcome: ValkyrieBindOutcome = self.bind_generic_pattern(
                candidate.param_types⁅bind_index⁆, full_types⁅bind_index⁆,
                full_ids⁅bind_index⁆, candidate.type_parameters, preliminary)
            if !outcome.ok {
                return ValkyrieBoundMap { params: result_params, args: result_args }
            }
            preliminary = outcome.bindings
            bind_index = bind_index + 1
        }
        let mut bound_index: usize = 0
        while bound_index < candidate_decl.bounds.length() {
            let bound: ValkyrieTypeBound = candidate_decl.bounds⁅bound_index⁆
            let param_slot: i32 = valkan_string_list_index(candidate.type_parameters, bound.parameter)
            if param_slot >= 0 && param_slot < preliminary.length() as i32
                && preliminary⁅param_slot as usize⁆.length() > 0 {
                let actual_ty: utf8 = preliminary⁅param_slot as usize⁆
                let actual_base: utf8 = valkyrie_type_last_segment(valkyrie_type_base(actual_ty))
                let actual_args: [utf8] = valkyrie_type_arguments(actual_ty)
                let mut trait_texts: [utf8] = []
                let mut trait_start: usize = 0
                let mut trait_depth: i32 = 0
                let mut trait_scan: usize = 0
                while trait_scan <= bound.trait_name.length() {
                    let at_end: bool = trait_scan == bound.trait_name.length()
                    let ch: utf8 = if at_end { "" } else { bound.trait_name.slice(trait_scan, 1) }
                    if !at_end && (ch == "<" || ch == "⟨") {
                        trait_depth = trait_depth + 1
                    }
                    else if !at_end && (ch == ">" || ch == "⟩") {
                        if trait_depth > 0 {
                            trait_depth = trait_depth - 1
                        }
                    }
                    if at_end || (ch == "&" && trait_depth == 0) {
                        let segment: utf8 = bound.trait_name.slice(trait_start, trait_scan - trait_start).trim()
                        if segment.length() > 0 {
                            trait_texts = valkan_push(trait_texts, segment)
                        }
                        trait_start = trait_scan + 1
                    }
                    trait_scan = trait_scan + 1
                }
                let mut trait_text_index: usize = 0
                while trait_text_index < trait_texts.length() {
                    let trait_text: utf8 = trait_texts⁅trait_text_index⁆
                    let trait_base: utf8 = valkyrie_type_last_segment(valkyrie_type_base(trait_text))
                    let trait_args: [utf8] = valkyrie_type_arguments(trait_text)
                    let mut trait_arg_index: usize = 0
                    while trait_arg_index < trait_args.length() {
                        let arg_text: utf8 = trait_args⁅trait_arg_index⁆
                        let mut eq_pos: i32 = -1
                        let mut scan: usize = 0
                        while scan < arg_text.length() {
                            if arg_text.slice(scan, 1) == "=" {
                                eq_pos = scan as i32
                                break
                            }
                            scan = scan + 1
                        }
                        if eq_pos > 0 {
                            let assoc_name: utf8 = arg_text.slice(0, eq_pos as usize).trim()
                            let assoc_target: utf8 = arg_text.slice(eq_pos as usize + 1, arg_text.length() - eq_pos as usize - 1).trim()
                            if assoc_name.length() > 0 && assoc_target.length() > 0 {
                                let mut impl_module_index: usize = 0
                                while impl_module_index < self._modules.length() {
                                    let impl_module: ValkyrieModule = self._modules⁅impl_module_index⁆
                                    let mut trait_impl_index: usize = 0
                                    while trait_impl_index < impl_module.trait_impls.length() {
                                        let impl_item: ValkyrieTraitImpl = impl_module.trait_impls⁅trait_impl_index⁆
                                        let item_owner_base: utf8 = valkyrie_type_last_segment(valkyrie_type_base(impl_item.owner_type))
                                        let item_trait_base: utf8 = valkyrie_type_last_segment(valkyrie_type_base(impl_item.trait_name))
                                        if item_owner_base == actual_base && item_trait_base == trait_base {
                                            let item_owner_params: [utf8] = valkyrie_owner_type_parameters(impl_item.owner_type)
                                            let mut assoc_index: usize = 0
                                            while assoc_index < impl_item.assoc_names.length() {
                                                if impl_item.assoc_names⁅assoc_index⁆ == assoc_name
                                                    && assoc_index < impl_item.assoc_types.length() {
                                                    let resolved: utf8 = valkyrie_substitute_type(
                                                        impl_item.assoc_types⁅assoc_index⁆, item_owner_params, actual_args)
                                                    if resolved.length() > 0 {
                                                        result_params = valkan_push(result_params, assoc_target)
                                                        result_args = valkan_push(result_args, resolved)
                                                    }
                                                }
                                                assoc_index = assoc_index + 1
                                            }
                                        }
                                        trait_impl_index = trait_impl_index + 1
                                    }
                                    impl_module_index = impl_module_index + 1
                                }
                            }
                        }
                        trait_arg_index = trait_arg_index + 1
                    }
                    trait_text_index = trait_text_index + 1
                }
            }
            bound_index = bound_index + 1
        }
        return ValkyrieBoundMap { params: result_params, args: result_args }
    }

    micro check_method_call(
        mut self,
        call_expr_id: i32,
        receiver_id: i32,
        method_name: utf8,
        argument_ids: [i32],
        span: ValkyrieSpan
    ) -> utf8 {
        let saved_receiver_hint: utf8 = self._expected_type_hint
        self.clear_expected_type_hint()
        let receiver_type: utf8 = self.check_expr(receiver_id)
        self._expected_type_hint = saved_receiver_hint
        if self._failed {
            return ""
        }
        let hint_receiver_base: utf8 = valkyrie_method_owner_key(
            valkyrie_normalize_optional(valkyrie_unwrap_reference(receiver_type)))
        let mut hint_candidate_index: i32 = -1
        let mut hint_candidate_count: i32 = 0
        let mut hint_symbol_index: usize = 0
        while hint_symbol_index < self._symbols.length() {
            let hint_symbol: ValkyrieFunctionSymbol = self._symbols⁅hint_symbol_index⁆
            if hint_symbol.name == method_name && hint_symbol.param_types.length() == argument_ids.length() + 1 {
                let hint_owner_base: utf8 = valkyrie_method_owner_key(hint_symbol.owner_type)
                if hint_owner_base.length() > 0 && hint_owner_base == hint_receiver_base
                    && self.symbol_visible_from(hint_symbol, self._current_module) {
                    hint_candidate_count = hint_candidate_count + 1
                    hint_candidate_index = hint_symbol_index as i32
                }
            }
            hint_symbol_index = hint_symbol_index + 1
        }
        let mut argument_types: [utf8] = []
        let mut index: usize = 0
        while index < argument_ids.length() && !self._failed {
            let saved_arg_hint: utf8 = self._expected_type_hint
            if hint_candidate_count == 1 && hint_candidate_index >= 0 {
                let hint_symbol: ValkyrieFunctionSymbol = self._symbols⁅hint_candidate_index as usize⁆
                let mut expected_hint: utf8 = hint_symbol.param_types⁅index + 1⁆
                let hint_owner_params: [utf8] = valkyrie_owner_type_parameters(hint_symbol.owner_type)
                if hint_owner_params.length() > 0 {
                    # 泛型所有者：用接收者实参替换所有者形参，让字面量参数拿到具体期望类型。
                    let receiver_args: [utf8] = valkyrie_type_arguments(valkyrie_unwrap_reference(receiver_type))
                    if receiver_args.length() == hint_owner_params.length() {
                        expected_hint = valkyrie_substitute_type(expected_hint, hint_owner_params, receiver_args)
                    }
                    else {
                        expected_hint = ""
                    }
                }
                # 仅当方法自带未由所有者实参覆盖的形参时放弃提示；类级形参已由上面替换。
                let mut tp_index: usize = 0
                while tp_index < hint_symbol.type_parameters.length() {
                    if valkan_string_list_index(hint_owner_params, hint_symbol.type_parameters⁅tp_index⁆) < 0 {
                        expected_hint = ""
                    }
                    tp_index = tp_index + 1
                }
                if expected_hint.length() > 0 {
                    self._expected_type_hint = expected_hint
                }
            }
            let arg_type: utf8 = self.check_expr(argument_ids⁅index⁆)
            self._expected_type_hint = saved_arg_hint
            argument_types = valkan_push(argument_types, arg_type)
            index = index + 1
        }
        if self._failed {
            return ""
        }
        let trimmed_receiver: utf8 = valkyrie_trim_type_text(receiver_type)
        let flags_receiver: utf8 = valkyrie_type_last_segment(valkyrie_type_base(trimmed_receiver))
        if self.flags_type_exists(flags_receiver) {
            let flags_method: ValkyrieFlagsMethod = parse_valkyrie_flags_method(method_name)
            match flags_method {
                case Contains:
                    if argument_ids.length() == 1 {
                        if !self.types_compatible(flags_receiver, argument_types⁅0⁆, argument_ids⁅0⁆) {
                            self.fail_at_with_arguments(
                                Typecheck,
                                "VAL_TYPECHECK_FLAGS_MEMBER_TEST_DOMAIN",
                                "",
                                [
                                    DiagnosticArgument { name: "flags", value: flags_receiver },
                                    DiagnosticArgument { name: "other", value: argument_types⁅0⁆ }
                                ],
                                self._current_module,
                                span
                            )
                            return ""
                        }
                        self._call_symbols⁅call_expr_id as usize⁆ = "__flags." ++ method_name
                        if call_expr_id >= 0 && call_expr_id < self._method_receivers.length() as i32 {
                            self._method_receivers⁅call_expr_id as usize⁆ = receiver_id
                        }
                        self.set_expr_type(call_expr_id, "bool")
                        return "bool"
                    }
                case Intersects:
                    if argument_ids.length() == 1 {
                        if !self.types_compatible(flags_receiver, argument_types⁅0⁆, argument_ids⁅0⁆) {
                            self.fail_at_with_arguments(
                                Typecheck,
                                "VAL_TYPECHECK_FLAGS_MEMBER_TEST_DOMAIN",
                                "",
                                [
                                    DiagnosticArgument { name: "flags", value: flags_receiver },
                                    DiagnosticArgument { name: "other", value: argument_types⁅0⁆ }
                                ],
                                self._current_module,
                                span
                            )
                            return ""
                        }
                        self._call_symbols⁅call_expr_id as usize⁆ = "__flags." ++ method_name
                        if call_expr_id >= 0 && call_expr_id < self._method_receivers.length() as i32 {
                            self._method_receivers⁅call_expr_id as usize⁆ = receiver_id
                        }
                        self.set_expr_type(call_expr_id, "bool")
                        return "bool"
                    }
                case Insert:
                    if argument_ids.length() == 1 {
                        if !self.types_compatible(flags_receiver, argument_types⁅0⁆, argument_ids⁅0⁆) {
                            self.fail_at_with_arguments(
                                Typecheck,
                                "VAL_TYPECHECK_FLAGS_COMBINE_DOMAIN",
                                "",
                                [
                                    DiagnosticArgument { name: "flags", value: flags_receiver },
                                    DiagnosticArgument { name: "other", value: argument_types⁅0⁆ }
                                ],
                                self._current_module,
                                span
                            )
                            return ""
                        }
                        self._call_symbols⁅call_expr_id as usize⁆ = "__flags." ++ method_name
                        if call_expr_id >= 0 && call_expr_id < self._method_receivers.length() as i32 {
                            self._method_receivers⁅call_expr_id as usize⁆ = receiver_id
                        }
                        self.set_expr_type(call_expr_id, flags_receiver)
                        return flags_receiver
                    }
                case Remove:
                    if argument_ids.length() == 1 {
                        if !self.types_compatible(flags_receiver, argument_types⁅0⁆, argument_ids⁅0⁆) {
                            self.fail_at_with_arguments(
                                Typecheck,
                                "VAL_TYPECHECK_FLAGS_COMBINE_DOMAIN",
                                "",
                                [
                                    DiagnosticArgument { name: "flags", value: flags_receiver },
                                    DiagnosticArgument { name: "other", value: argument_types⁅0⁆ }
                                ],
                                self._current_module,
                                span
                            )
                            return ""
                        }
                        self._call_symbols⁅call_expr_id as usize⁆ = "__flags." ++ method_name
                        if call_expr_id >= 0 && call_expr_id < self._method_receivers.length() as i32 {
                            self._method_receivers⁅call_expr_id as usize⁆ = receiver_id
                        }
                        self.set_expr_type(call_expr_id, flags_receiver)
                        return flags_receiver
                    }
                case IsEmpty:
                    if argument_ids.length() == 0 {
                        self._call_symbols⁅call_expr_id as usize⁆ = "__flags." ++ method_name
                        if call_expr_id >= 0 && call_expr_id < self._method_receivers.length() as i32 {
                            self._method_receivers⁅call_expr_id as usize⁆ = receiver_id
                        }
                        self.set_expr_type(call_expr_id, "bool")
                        return "bool"
                    }
                case Bits:
                    if argument_ids.length() == 0 {
                        self._call_symbols⁅call_expr_id as usize⁆ = "__flags." ++ method_name
                        if call_expr_id >= 0 && call_expr_id < self._method_receivers.length() as i32 {
                            self._method_receivers⁅call_expr_id as usize⁆ = receiver_id
                        }
                        self.set_expr_type(call_expr_id, "i64")
                        return "i64"
                    }
                else:
                    ()
            }
        }
        if method_name == "length" && argument_ids.length() == 0 && self.is_builtin_length_receiver(trimmed_receiver) {
            self._call_symbols⁅call_expr_id as usize⁆ = "__builtin.length"
            if call_expr_id >= 0 && call_expr_id < self._method_receivers.length() as i32 {
                self._method_receivers⁅call_expr_id as usize⁆ = receiver_id
            }
            self.set_expr_type(call_expr_id, "usize")
            return "usize"
        }
        if method_name == "is_empty" && argument_ids.length() == 0 && self.is_builtin_length_receiver(trimmed_receiver) {
            self._call_symbols⁅call_expr_id as usize⁆ = "__builtin.is_empty"
            if call_expr_id >= 0 && call_expr_id < self._method_receivers.length() as i32 {
                self._method_receivers⁅call_expr_id as usize⁆ = receiver_id
            }
            self.set_expr_type(call_expr_id, "bool")
            return "bool"
        }
        if valkyrie_type_is_array_sugar(trimmed_receiver) {
            let array_element_type: utf8 = valkyrie_trim_type_text(trimmed_receiver.slice(1, trimmed_receiver.length() - 2))
            if method_name == "push" && argument_ids.length() == 1
                && self.types_compatible(array_element_type, argument_types⁅0⁆, argument_ids⁅0⁆) {
                self._call_symbols⁅call_expr_id as usize⁆ = "__builtin.array_push"
                if call_expr_id >= 0 && call_expr_id < self._method_receivers.length() as i32 {
                    self._method_receivers⁅call_expr_id as usize⁆ = receiver_id
                }
                self.set_expr_type(call_expr_id, trimmed_receiver)
                return trimmed_receiver
            }
            if method_name == "concat" && argument_ids.length() == 1
                && self.types_compatible(trimmed_receiver, argument_types⁅0⁆, argument_ids⁅0⁆) {
                self._call_symbols⁅call_expr_id as usize⁆ = "__builtin.array_concat"
                if call_expr_id >= 0 && call_expr_id < self._method_receivers.length() as i32 {
                    self._method_receivers⁅call_expr_id as usize⁆ = receiver_id
                }
                self.set_expr_type(call_expr_id, trimmed_receiver)
                return trimmed_receiver
            }
        }
        let unwrapped_receiver: utf8 = valkyrie_normalize_optional(valkyrie_unwrap_reference(receiver_type))
        if argument_ids.length() == 0 && valkyrie_is_integer_type(unwrapped_receiver)
            && (method_name == "leading_zeros" || method_name == "trailing_zeros" || method_name == "count_ones" || method_name == "count_zeros") {
            self._call_symbols⁅call_expr_id as usize⁆ = "__builtin." ++ method_name
            if call_expr_id >= 0 && call_expr_id < self._method_receivers.length() as i32 {
                self._method_receivers⁅call_expr_id as usize⁆ = receiver_id
            }
            self.set_expr_type(call_expr_id, "i64")
            return "i64"
        }
        if argument_ids.length() == 0 && method_name == "to_bits" && (unwrapped_receiver == "f64" || unwrapped_receiver == "f32") {
            let bits_type: utf8 = if unwrapped_receiver == "f64" { "u64" } else { "u32" }
            self._call_symbols⁅call_expr_id as usize⁆ = "__builtin.to_bits"
            if call_expr_id >= 0 && call_expr_id < self._method_receivers.length() as i32 {
                self._method_receivers⁅call_expr_id as usize⁆ = receiver_id
            }
            self.set_expr_type(call_expr_id, bits_type)
            return bits_type
        }
        let mut resolved_receiver: utf8 = unwrapped_receiver
        let mut alias_guard: i32 = 0
        while alias_guard < 8 {
            let alias: utf8 = self.valkyrie_alias_target(resolved_receiver)
            if alias.length() > 0 {
                resolved_receiver = alias
                alias_guard = alias_guard + 1
            }
            else {
                break
            }
        }
        let field_function_type: utf8 = self.struct_field_type(resolved_receiver, method_name)
        if field_function_type.starts_with("micro(") || field_function_type.starts_with("fn(") {
            let field_called: utf8 = self.try_function_value_call(
                call_expr_id, "__closure." ++ method_name, field_function_type, argument_ids, argument_types)
            if self._failed {
                return ""
            }
            if field_called.length() > 0 {
                if call_expr_id >= 0 && call_expr_id < self._method_receivers.length() as i32 {
                    self._method_receivers⁅call_expr_id as usize⁆ = receiver_id
                }
                return field_called
            }
        }
        let mut receiver_base: utf8 = valkyrie_method_owner_key(resolved_receiver)
        let mut receiver_args: [utf8] = valkyrie_type_arguments(unwrapped_receiver)
        if valkyrie_type_is_array_sugar(resolved_receiver) {
            receiver_base = "Array"
            let mut array_receiver_args: [utf8] = []
            array_receiver_args = valkan_push(
                array_receiver_args,
                valkyrie_trim_type_text(resolved_receiver.slice(1, resolved_receiver.length() - 2)))
            receiver_args = array_receiver_args
        }
        let mut candidate_indices: [i32] = []
        let mut symbol_index: usize = 0
        while symbol_index < self._symbols.length() {
            let symbol: ValkyrieFunctionSymbol = self._symbols⁅symbol_index⁆
            if symbol.name == method_name && symbol.param_types.length() == argument_ids.length() + 1 {
                let owner_base: utf8 = valkyrie_method_owner_key(symbol.owner_type)
                if owner_base.length() > 0 && owner_base == receiver_base && self.symbol_visible_from(symbol, self._current_module) {
                    candidate_indices = valkan_push(candidate_indices, symbol_index as i32)
                }
            }
            symbol_index = symbol_index + 1
        }
        let mut bound_assoc_params: [utf8] = []
        let mut bound_assoc_args: [utf8] = []
        if candidate_indices.length() == 0 {
            let mut free_symbol_index: usize = 0
            while free_symbol_index < self._symbols.length() {
                let symbol: ValkyrieFunctionSymbol = self._symbols⁅free_symbol_index⁆
                if symbol.name == method_name && symbol.param_types.length() == argument_ids.length() + 1
                    && symbol.owner_type.length() == 0 && symbol.has_self
                    && symbol.param_names.length() > 0 && symbol.param_names⁅0⁆ == "self"
                    && self.symbol_visible_from(symbol, self._current_module) {
                    candidate_indices = valkan_push(candidate_indices, free_symbol_index as i32)
                }
                free_symbol_index = free_symbol_index + 1
            }
        }
        if candidate_indices.length() == 0 {
            let mut impl_module_index: usize = 0
            while impl_module_index < self._modules.length() {
                let impl_module: ValkyrieModule = self._modules⁅impl_module_index⁆
                let mut trait_impl_index: usize = 0
                while trait_impl_index < impl_module.trait_impls.length() {
                    let impl_item: ValkyrieTraitImpl = impl_module.trait_impls⁅trait_impl_index⁆
                    let impl_owner_base: utf8 = valkyrie_method_owner_key(impl_item.owner_type)
                    if impl_owner_base == receiver_base {
                        let trait_base: utf8 = valkyrie_type_last_segment(valkyrie_type_base(impl_item.trait_name))
                        let impl_owner_params: [utf8] = valkyrie_owner_type_parameters(impl_item.owner_type)
                        let impl_receiver_args: [utf8] = valkyrie_type_arguments(unwrapped_receiver)
                        let mut impl_assoc_index: usize = 0
                        while impl_assoc_index < impl_item.assoc_names.length() {
                            let assoc_name: utf8 = impl_item.assoc_names⁅impl_assoc_index⁆
                            let mut assoc_raw: utf8 = ""
                            if impl_assoc_index < impl_item.assoc_types.length() {
                                assoc_raw = impl_item.assoc_types⁅impl_assoc_index⁆
                            }
                            let assoc_value: utf8 = valkyrie_substitute_type(assoc_raw, impl_owner_params, impl_receiver_args)
                            bound_assoc_params = valkan_push(bound_assoc_params, assoc_name)
                            bound_assoc_args = valkan_push(bound_assoc_args, assoc_value)
                            impl_assoc_index = impl_assoc_index + 1
                        }
                        let mut trait_symbol_index: usize = 0
                        while trait_symbol_index < self._symbols.length() {
                            let symbol: ValkyrieFunctionSymbol = self._symbols⁅trait_symbol_index⁆
                            if symbol.name == method_name && symbol.param_types.length() == argument_ids.length() + 1 {
                                let owner_base: utf8 = valkyrie_method_owner_key(symbol.owner_type)
                                if owner_base == trait_base && self.symbol_visible_from(symbol, self._current_module) {
                                    candidate_indices = valkan_push(candidate_indices, trait_symbol_index as i32)
                                }
                            }
                            trait_symbol_index = trait_symbol_index + 1
                        }
                    }
                    trait_impl_index = trait_impl_index + 1
                }
                impl_module_index = impl_module_index + 1
            }
        }
        if candidate_indices.length() == 0 && valkan_string_list_contains(self._current_type_parameters, receiver_type) {
            let function_count: i32 = self._modules⁅self._current_module⁆.functions.length() as i32
            if self._current_function < function_count as usize {
                let fn_decl: ValkyrieFunction = self._modules⁅self._current_module⁆.functions⁅self._current_function⁆
                let mut bound_index: usize = 0
                while bound_index < fn_decl.bounds.length() {
                    let bound: ValkyrieTypeBound = fn_decl.bounds⁅bound_index⁆
                    if bound.parameter == receiver_type {
                        let mut trait_texts: [utf8] = []
                        let mut trait_start: usize = 0
                        let mut trait_depth: i32 = 0
                        let mut trait_scan: usize = 0
                        while trait_scan <= bound.trait_name.length() {
                            let at_end: bool = trait_scan == bound.trait_name.length()
                            let ch: utf8 = if at_end { "" } else { bound.trait_name.slice(trait_scan, 1) }
                            if !at_end && (ch == "<" || ch == "⟨") {
                                trait_depth = trait_depth + 1
                            }
                            else if !at_end && (ch == ">" || ch == "⟩") {
                                if trait_depth > 0 {
                                    trait_depth = trait_depth - 1
                                }
                            }
                            if at_end || (ch == "&" && trait_depth == 0) {
                                let segment: utf8 = bound.trait_name.slice(trait_start, trait_scan - trait_start).trim()
                                if segment.length() > 0 {
                                    trait_texts = valkan_push(trait_texts, segment)
                                }
                                trait_start = trait_scan + 1
                            }
                            trait_scan = trait_scan + 1
                        }
                        let mut trait_text_index: usize = 0
                        while trait_text_index < trait_texts.length() {
                            let trait_text: utf8 = trait_texts⁅trait_text_index⁆
                            let trait_base: utf8 = valkyrie_type_last_segment(valkyrie_type_base(trait_text))
                            let trait_args: [utf8] = valkyrie_type_arguments(trait_text)
                            let mut trait_arg_index: usize = 0
                            while trait_arg_index < trait_args.length() {
                                let arg_text: utf8 = trait_args⁅trait_arg_index⁆
                                let mut eq_pos: i32 = -1
                                let mut scan: usize = 0
                                while scan < arg_text.length() {
                                    if arg_text.slice(scan, 1) == "=" {
                                        eq_pos = scan as i32
                                        break
                                    }
                                    scan = scan + 1
                                }
                                if eq_pos > 0 {
                                    let assoc_name: utf8 = arg_text.slice(0, eq_pos as usize).trim()
                                    let assoc_value: utf8 = arg_text.slice(eq_pos as usize + 1, arg_text.length() - eq_pos as usize - 1).trim()
                                    if assoc_name.length() > 0 && assoc_value.length() > 0 {
                                        bound_assoc_params = valkan_push(bound_assoc_params, assoc_name)
                                        bound_assoc_args = valkan_push(bound_assoc_args, assoc_value)
                                    }
                                }
                                trait_arg_index = trait_arg_index + 1
                            }
                            let mut bound_symbol_index: usize = 0
                            while bound_symbol_index < self._symbols.length() {
                                let symbol: ValkyrieFunctionSymbol = self._symbols⁅bound_symbol_index⁆
                                if symbol.name == method_name && symbol.param_types.length() == argument_ids.length() + 1 {
                                    let owner_base: utf8 = valkyrie_type_last_segment(valkyrie_type_base(symbol.owner_type))
                                    if owner_base == trait_base && self.symbol_visible_from(symbol, self._current_module) {
                                        candidate_indices = valkan_push(candidate_indices, bound_symbol_index as i32)
                                    }
                                }
                                bound_symbol_index = bound_symbol_index + 1
                            }
                            trait_text_index = trait_text_index + 1
                        }
                    }
                    bound_index = bound_index + 1
                }
            }
        }
        if candidate_indices.length() == 0 && valkan_string_list_contains(self._current_type_parameters, receiver_type) {
            let mut trait_symbol_index: usize = 0
            while trait_symbol_index < self._symbols.length() {
                let symbol: ValkyrieFunctionSymbol = self._symbols⁅trait_symbol_index⁆
                if symbol.name == method_name && symbol.param_types.length() == argument_ids.length() + 1
                    && self.symbol_visible_from(symbol, self._current_module) {
                    let owner_base: utf8 = valkyrie_type_last_segment(valkyrie_type_base(symbol.owner_type))
                    if owner_base.length() > 0 && self.trait_type_exists(owner_base) {
                        candidate_indices = valkan_push(candidate_indices, trait_symbol_index as i32)
                    }
                }
                trait_symbol_index = trait_symbol_index + 1
            }
        }
        if candidate_indices.length() == 0 {
            self.fail_at_with_arguments(
                Typecheck,
                "VAL_TYPECHECK_UNRESOLVED_METHOD",
                "",
                [
                    DiagnosticArgument { name: "receiver", value: receiver_type },
                    DiagnosticArgument { name: "method", value: method_name }
                ],
                self._current_module,
                span
            )
            return ""
        }
        let mut full_ids: [i32] = []
        full_ids = valkan_push(full_ids, receiver_id)
        let mut full_types: [utf8] = []
        full_types = valkan_push(full_types, receiver_type)
        index = 0
        while index < argument_ids.length() {
            full_ids = valkan_push(full_ids, argument_ids⁅index⁆)
            full_types = valkan_push(full_types, argument_types⁅index⁆)
            index = index + 1
        }
        let mut selected: i32 = -1
        let mut selected_match: ValkyrieCandidateMatch = ValkyrieCandidateMatch { ok: false, return_type: "", expected_types: [], coerced: false }
        let mut candidate_pos: usize = 0
        while candidate_pos < candidate_indices.length() {
            let candidate: ValkyrieFunctionSymbol = self._symbols⁅candidate_indices⁅candidate_pos⁆ as usize⁆
            let owner_params: [utf8] = valkyrie_owner_type_parameters(candidate.owner_type)
            let mut method_type_params: [utf8] = []
            let mut method_tp_index: usize = 0
            while method_tp_index < candidate.type_parameters.length() {
                if valkan_string_list_index(owner_params, candidate.type_parameters⁅method_tp_index⁆) < 0 {
                    method_type_params = valkan_push(method_type_params, candidate.type_parameters⁅method_tp_index⁆)
                }
                method_tp_index = method_tp_index + 1
            }
            let mut loop_params: [utf8] = ["Self"]
            let mut loop_args: [utf8] = [unwrapped_receiver]
            let mut owner_index: usize = 0
            while owner_index < owner_params.length() {
                loop_params = valkan_push(loop_params, owner_params⁅owner_index⁆)
                owner_index = owner_index + 1
            }
            owner_index = 0
            while owner_index < owner_params.length() && owner_index < receiver_args.length() {
                loop_args = valkan_push(loop_args, receiver_args⁅owner_index⁆)
                owner_index = owner_index + 1
            }
            let mut assoc_index: usize = 0
            while assoc_index < bound_assoc_params.length() {
                loop_params = valkan_push(loop_params, bound_assoc_params⁅assoc_index⁆)
                loop_args = valkan_push(loop_args, bound_assoc_args⁅assoc_index⁆)
                assoc_index = assoc_index + 1
            }
            let bound_map: ValkyrieBoundMap = self.candidate_bound_assoc(candidate, full_ids, full_types)
            let mut bound_map_index: usize = 0
            while bound_map_index < bound_map.params.length() {
                loop_params = valkan_push(loop_params, bound_map.params⁅bound_map_index⁆)
                loop_args = valkan_push(loop_args, bound_map.args⁅bound_map_index⁆)
                bound_map_index = bound_map_index + 1
            }
            let mut adjusted_params: [utf8] = []
            let mut param_index: usize = 0
            while param_index < candidate.param_types.length() {
                if param_index == 0 {
                    adjusted_params = valkan_push(adjusted_params, receiver_type)
                }
                else {
                    adjusted_params = valkan_push(
                        adjusted_params,
                        valkyrie_substitute_type(candidate.param_types⁅param_index⁆, loop_params, loop_args))
                }
                param_index = param_index + 1
            }
            let adjusted: ValkyrieFunctionSymbol = ValkyrieFunctionSymbol {
                symbol: candidate.symbol,
                package_name: candidate.package_name,
                namespace_name: candidate.namespace_name,
                owner_type: candidate.owner_type,
                name: candidate.name,
                module_index: candidate.module_index,
                function_index: candidate.function_index,
                param_names: candidate.param_names,
                param_types: adjusted_params,
                return_type: valkyrie_substitute_type(candidate.return_type, loop_params, loop_args),
                type_parameters: method_type_params,
                is_private: candidate.is_private,
                is_exported: candidate.is_exported,
                has_self: candidate.has_self
            }
            let outcome: ValkyrieCandidateMatch = self.match_candidate(adjusted, full_ids, full_types)
            if outcome.ok {
                if selected < 0 {
                    selected = candidate_indices⁅candidate_pos⁆
                    selected_match = outcome
                }
                else if outcome.coerced == selected_match.coerced {
                    self.fail_at_with_arguments(
                        Typecheck,
                        "VAL_TYPECHECK_AMBIGUOUS_METHOD",
                        "",
                        [
                            DiagnosticArgument { name: "receiver", value: receiver_type },
                            DiagnosticArgument { name: "method", value: method_name }
                        ],
                        self._current_module,
                        span
                    )
                    return ""
                }
                else if !outcome.coerced {
                    # 精确匹配候选替换容器强制转换候选，消解 sort 这类合法重载。
                    selected = candidate_indices⁅candidate_pos⁆
                    selected_match = outcome
                }
            }
            candidate_pos = candidate_pos + 1
        }
        if selected < 0 {
            self.fail_at_with_arguments(
                Typecheck,
                "VAL_TYPECHECK_METHOD_CALL_ARGS",
                "",
                [
                    DiagnosticArgument { name: "receiver", value: receiver_type },
                    DiagnosticArgument { name: "method", value: method_name }
                ],
                self._current_module,
                span
            )
            return ""
        }
        let chosen: ValkyrieFunctionSymbol = self._symbols⁅selected as usize⁆
        let mut method_target: utf8 = self.resolve_target_symbol(chosen)
        let specialized_method: utf8 = self.specialize_method_target(chosen, unwrapped_receiver)
        if specialized_method.length() > 0 {
            method_target = specialized_method
        }
        self._call_symbols⁅call_expr_id as usize⁆ = method_target
        if call_expr_id >= 0 && call_expr_id < self._method_receivers.length() as i32 {
            self._method_receivers⁅call_expr_id as usize⁆ = receiver_id
        }
        index = 0
        while index < argument_ids.length() {
            let expected: utf8 = selected_match.expected_types⁅index + 1⁆
            if valkyrie_is_numeric_type(expected) && valkyrie_type_is_default_integer(argument_types⁅index⁆) && self.ast_expr_is_unsuffixed_integer(argument_ids⁅index⁆) {
                self.set_expr_type(argument_ids⁅index⁆, expected)
            }
            index = index + 1
        }
        let return_type: utf8 = selected_match.return_type
        self.set_expr_type(call_expr_id, return_type)
        return return_type
    }

    micro try_associated_call(
        mut self,
        call_expr_id: i32,
        call_name: utf8,
        call_prefix: utf8,
        argument_ids: [i32],
        argument_types: [utf8],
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
        let normalized: utf8 = effective_prefix.replace("::", ".")
        let prefix_last: utf8 = valkyrie_type_last_segment(valkyrie_type_base(normalized))
        if self.flags_type_exists(prefix_last) && call_name == "from_bits" && argument_ids.length() == 1 {
            if !valkyrie_is_integer_type(argument_types⁅0⁆) {
                self.fail_at_with_arguments(
                    Typecheck,
                    "VAL_TYPECHECK_FLAGS_BITS_SOURCE",
                    "",
                    [DiagnosticArgument { name: "actual", value: argument_types⁅0⁆ }],
                    self._current_module,
                    span
                )
                return ""
            }
            let module: ValkyrieModule = self._modules⁅self._current_module⁆
            let argument_id: i32 = argument_ids⁅0⁆
            if argument_id >= 0 && argument_id < module.expressions.length() as i32 {
                let argument_expr: ValkyrieExpression = module.expressions⁅argument_id as usize⁆
                match argument_expr.kind {
                    case IntegerLiteral { value }:
                        let literal_value: i64 = valkyrie_flags_parse_int(value)
                        let valid_mask: i64 = self.flags_valid_mask(prefix_last)
                        if literal_value < 0 || (literal_value | valid_mask) != valid_mask {
                            self.fail_at_with_arguments(
                                Typecheck,
                                "VAL_TYPECHECK_FLAGS_BITS_OUT_OF_RANGE",
                                "",
                                [
                                    DiagnosticArgument { name: "flags", value: prefix_last },
                                    DiagnosticArgument { name: "value", value: value }
                                ],
                                self._current_module,
                                span
                            )
                            return ""
                        }
                    else:
                        ()
                }
            }
            self._call_symbols⁅call_expr_id as usize⁆ = "__flags.from_bits"
            let return_type: utf8 = prefix_last ++ "?"
            self.set_expr_type(call_expr_id, return_type)
            return return_type
        }
        let mut candidate_indices: [i32] = []
        let mut symbol_index: usize = 0
        while symbol_index < self._symbols.length() {
            let symbol: ValkyrieFunctionSymbol = self._symbols⁅symbol_index⁆
            if symbol.name == call_name && symbol.param_types.length() == argument_ids.length() {
                let owner_base: utf8 = valkyrie_type_last_segment(valkyrie_type_base(symbol.owner_type))
                if owner_base.length() > 0 && owner_base == prefix_last && self.symbol_visible_from(symbol, self._current_module) {
                    candidate_indices = valkan_push(candidate_indices, symbol_index as i32)
                }
            }
            symbol_index = symbol_index + 1
        }
        let mut bound_assoc_params: [utf8] = []
        let mut bound_assoc_args: [utf8] = []
        if candidate_indices.length() == 0 && valkan_string_list_contains(self._current_type_parameters, effective_prefix) {
            let function_count: i32 = self._modules⁅self._current_module⁆.functions.length() as i32
            if self._current_function < function_count as usize {
                let fn_decl: ValkyrieFunction = self._modules⁅self._current_module⁆.functions⁅self._current_function⁆
                let mut bound_index: usize = 0
                while bound_index < fn_decl.bounds.length() {
                    let bound: ValkyrieTypeBound = fn_decl.bounds⁅bound_index⁆
                    if bound.parameter == effective_prefix {
                        let mut trait_texts: [utf8] = []
                        let mut trait_start: usize = 0
                        let mut trait_depth: i32 = 0
                        let mut trait_scan: usize = 0
                        while trait_scan <= bound.trait_name.length() {
                            let at_end: bool = trait_scan == bound.trait_name.length()
                            let ch: utf8 = if at_end { "" } else { bound.trait_name.slice(trait_scan, 1) }
                            if !at_end && (ch == "<" || ch == "⟨") {
                                trait_depth = trait_depth + 1
                            }
                            else if !at_end && (ch == ">" || ch == "⟩") {
                                if trait_depth > 0 {
                                    trait_depth = trait_depth - 1
                                }
                            }
                            if at_end || (ch == "&" && trait_depth == 0) {
                                let segment: utf8 = bound.trait_name.slice(trait_start, trait_scan - trait_start).trim()
                                if segment.length() > 0 {
                                    trait_texts = valkan_push(trait_texts, segment)
                                }
                                trait_start = trait_scan + 1
                            }
                            trait_scan = trait_scan + 1
                        }
                        let mut trait_text_index: usize = 0
                        while trait_text_index < trait_texts.length() {
                            let trait_text: utf8 = trait_texts⁅trait_text_index⁆
                            let trait_base: utf8 = valkyrie_type_last_segment(valkyrie_type_base(trait_text))
                            let trait_args: [utf8] = valkyrie_type_arguments(trait_text)
                            let mut trait_arg_index: usize = 0
                            while trait_arg_index < trait_args.length() {
                                let arg_text: utf8 = trait_args⁅trait_arg_index⁆
                                let mut eq_pos: i32 = -1
                                let mut scan: usize = 0
                                while scan < arg_text.length() {
                                    if arg_text.slice(scan, 1) == "=" {
                                        eq_pos = scan as i32
                                        break
                                    }
                                    scan = scan + 1
                                }
                                if eq_pos > 0 {
                                    let assoc_name: utf8 = arg_text.slice(0, eq_pos as usize).trim()
                                    let assoc_value: utf8 = arg_text.slice(eq_pos as usize + 1, arg_text.length() - eq_pos as usize - 1).trim()
                                    if assoc_name.length() > 0 && assoc_value.length() > 0 {
                                        bound_assoc_params = valkan_push(bound_assoc_params, assoc_name)
                                        bound_assoc_args = valkan_push(bound_assoc_args, assoc_value)
                                    }
                                }
                                trait_arg_index = trait_arg_index + 1
                            }
                            let mut bound_symbol_index: usize = 0
                            while bound_symbol_index < self._symbols.length() {
                                let symbol: ValkyrieFunctionSymbol = self._symbols⁅bound_symbol_index⁆
                                if symbol.name == call_name && symbol.param_types.length() == argument_ids.length() {
                                    let owner_base: utf8 = valkyrie_type_last_segment(valkyrie_type_base(symbol.owner_type))
                                    if owner_base == trait_base && self.symbol_visible_from(symbol, self._current_module) {
                                        candidate_indices = valkan_push(candidate_indices, bound_symbol_index as i32)
                                    }
                                }
                                bound_symbol_index = bound_symbol_index + 1
                            }
                            trait_text_index = trait_text_index + 1
                        }
                    }
                    bound_index = bound_index + 1
                }
            }
        }
        if candidate_indices.length() == 0 {
            return ""
        }
        let mut selected: i32 = -1
        let mut selected_match: ValkyrieCandidateMatch = ValkyrieCandidateMatch { ok: false, return_type: "", expected_types: [], coerced: false }
        let mut candidate_pos: usize = 0
        while candidate_pos < candidate_indices.length() {
            let candidate: ValkyrieFunctionSymbol = self._symbols⁅candidate_indices⁅candidate_pos⁆ as usize⁆
            let outcome: ValkyrieCandidateMatch = self.match_candidate(candidate, argument_ids, argument_types)
            if outcome.ok {
                if selected < 0 {
                    selected = candidate_indices⁅candidate_pos⁆
                    selected_match = outcome
                }
                else if outcome.coerced == selected_match.coerced {
                    self.fail_at_with_arguments(
                        Typecheck,
                        "VAL_TYPECHECK_AMBIGUOUS_ASSOCIATED_CALL",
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
                else if !outcome.coerced {
                    # 精确匹配候选替换容器强制转换候选。
                    selected = candidate_indices⁅candidate_pos⁆
                    selected_match = outcome
                }
            }
            candidate_pos = candidate_pos + 1
        }
        if selected < 0 {
            self.fail_at_with_arguments(
                Typecheck,
                "VAL_TYPECHECK_ASSOCIATED_CALL_ARGS",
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
        let chosen: ValkyrieFunctionSymbol = self._symbols⁅selected as usize⁆
        self._call_symbols⁅call_expr_id as usize⁆ = self.resolve_target_symbol(chosen)
        let mut combined_params: [utf8] = ["Self"]
        let mut combined_args: [utf8] = [effective_prefix]
        let owner_params: [utf8] = valkyrie_owner_type_parameters(chosen.owner_type)
        let owner_args: [utf8] = valkyrie_type_arguments(effective_prefix)
        let mut owner_index: usize = 0
        while owner_index < owner_params.length() {
            combined_params = valkan_push(combined_params, owner_params⁅owner_index⁆)
            owner_index = owner_index + 1
        }
        owner_index = 0
        while owner_index < owner_params.length() && owner_index < owner_args.length() {
            combined_args = valkan_push(combined_args, owner_args⁅owner_index⁆)
            owner_index = owner_index + 1
        }
        let mut assoc_index: usize = 0
        while assoc_index < bound_assoc_params.length() {
            combined_params = valkan_push(combined_params, bound_assoc_params⁅assoc_index⁆)
            combined_args = valkan_push(combined_args, bound_assoc_args⁅assoc_index⁆)
            assoc_index = assoc_index + 1
        }
        let return_type: utf8 = valkyrie_substitute_type(selected_match.return_type, combined_params, combined_args)
        self.set_expr_type(call_expr_id, return_type)
        return return_type
    }

    micro try_function_value_call(
        mut self,
        call_expr_id: i32,
        symbol_name: utf8,
        function_type: utf8,
        argument_ids: [i32],
        argument_types: [utf8]
    ) -> utf8 {
        let local_type: utf8 = valkyrie_trim_type_text(function_type)
        if !local_type.starts_with("micro(") && !local_type.starts_with("fn(") {
            return ""
        }
        let mut arrow: i32 = -1
        let mut scan: usize = 0
        while scan + 1 < local_type.length() {
            if local_type.slice(scan, 2) == "->" {
                arrow = scan as i32
                break
            }
            scan = scan + 1
        }
        if arrow < 0 {
            return ""
        }
        let prefix_len: usize = if local_type.starts_with("micro(") { 6 as usize } else { 3 as usize }
        let left_text: utf8 = local_type.slice(0, arrow as usize).trim()
        if left_text.length() < prefix_len + 1 {
            return ""
        }
        let params_inner: utf8 = left_text.slice(prefix_len, left_text.length() - prefix_len - 1)
        let params_list: [utf8] = valkyrie_split_type_list(params_inner)
        if params_list.length() != argument_ids.length() {
            self.fail_at_with_arguments(
                Typecheck,
                "VAL_TYPECHECK_FUNCTION_VALUE_CALL_ARITY",
                "",
                [DiagnosticArgument { name: "symbol", value: symbol_name }],
                self._current_module,
                self.span_of_expr(call_expr_id)
            )
            return ""
        }
        let mut param_index: usize = 0
        while param_index < params_list.length() {
            let expected: utf8 = valkyrie_trim_type_text(params_list⁅param_index⁆)
            if !self.types_compatible(expected, argument_types⁅param_index⁆, argument_ids⁅param_index⁆) {
                self.fail_at_with_arguments(
                    Typecheck,
                    "VAL_TYPECHECK_FUNCTION_VALUE_CALL_ARGS",
                    "",
                    [DiagnosticArgument { name: "symbol", value: symbol_name }],
                    self._current_module,
                    self.span_of_expr(call_expr_id)
                )
                return ""
            }
            if valkyrie_is_numeric_type(expected) && valkyrie_type_is_default_integer(argument_types⁅param_index⁆) && self.ast_expr_is_unsuffixed_integer(argument_ids⁅param_index⁆) {
                self.set_expr_type(argument_ids⁅param_index⁆, expected)
            }
            param_index = param_index + 1
        }
        let return_type: utf8 = valkyrie_trim_type_text(local_type.slice(arrow as usize + 2, local_type.length() - arrow as usize - 2))
        self._call_symbols⁅call_expr_id as usize⁆ = symbol_name
        self.set_expr_type(call_expr_id, return_type)
        return return_type
    }

    micro try_local_function_call(
        mut self,
        call_expr_id: i32,
        call_name: utf8,
        argument_ids: [i32],
        argument_types: [utf8]
    ) -> utf8 {
        let local_index: i32 = self.find_local(call_name)
        if local_index < 0 {
            return ""
        }
        let local_type: utf8 = self._current_locals⁅local_index as usize⁆.ty
        return self.try_function_value_call(call_expr_id, "__closure." ++ call_name, local_type, argument_ids, argument_types)
    }

    micro check_call(mut self, call_expr_id: i32, callee_expr_id: i32, argument_ids: [i32]) -> utf8 {
        let module: ValkyrieModule = self._modules⁅self._current_module⁆
        if callee_expr_id >= 0 && callee_expr_id < module.expressions.length() as i32 {
            let callee_expr: ValkyrieExpression = module.expressions⁅callee_expr_id as usize⁆
            match callee_expr.kind {
                case Field { object, field }:
                    if self.expr_is_value_receiver(module, object) {
                        return self.check_method_call(call_expr_id, object, field, argument_ids, callee_expr.span)
                    }
                else:
                    ()
            }
        }
        let callee_text: utf8 = valkyrie_expr_path_text(module, callee_expr_id)
        if callee_text.length() == 0 {
            self.fail_at_with_arguments(
                Typecheck,
                "VAL_TYPECHECK_CALL_TARGET_INVALID",
                "",
                [],
                self._current_module,
                self.span_of_expr(call_expr_id)
            )
            return ""
        }
        let normalized: utf8 = callee_text.replace("::", ".")
        let sep: i32 = valkyrie_last_separator_index(normalized)
        let mut call_name: utf8 = if sep >= 0 { normalized.slice(sep as usize + 1, normalized.length() - sep as usize - 1) } else { normalized }
        let call_prefix: utf8 = if sep > 0 { normalized.slice(0, sep as usize) } else { "" }
        if call_prefix.length() == 0 {
            let mut lt_index: i32 = -1
            let mut scan: usize = 0
            while scan < call_name.length() {
                if call_name.slice(scan, 1) == "<" {
                    lt_index = scan as i32
                    break
                }
                scan = scan + 1
            }
            if lt_index > 0 {
                call_name = call_name.slice(0, lt_index as usize)
            }
        }

        # 类型构造/转换语法：`i64(x)` 形式在无同名函数且单参数时按显式转换处理
        if call_prefix.length() == 0 && valkyrie_is_numeric_type(call_name) {
            let direct: i32 = self.find_call_candidate(call_name, call_prefix, argument_ids.length())
            if direct < 0 && argument_ids.length() == 1 {
                let value_type: utf8 = self.check_expr(argument_ids⁅0⁆)
                if self._failed {
                    return ""
                }
                if valkyrie_is_numeric_type(value_type) {
                    self.set_expr_type(call_expr_id, call_name)
                    return call_name
                }
            }
        }

        let mut hint_candidate_index: i32 = -1
        let mut hint_candidate_count: i32 = 0
        let mut hint_symbol_index: usize = 0
        while hint_symbol_index < self._symbols.length() {
            let hint_symbol: ValkyrieFunctionSymbol = self._symbols⁅hint_symbol_index⁆
            if hint_symbol.name == call_name && hint_symbol.param_types.length() == argument_ids.length()
                && hint_symbol.type_parameters.length() == 0 {
                let allowed: bool = if call_prefix.length() > 0 {
                    self.symbol_allowed_for_qualified(hint_symbol, self._current_module, call_prefix)
                }
                else {
                    self.symbol_allowed_for_unqualified(hint_symbol, self._current_module)
                }
                if allowed {
                    hint_candidate_count = hint_candidate_count + 1
                    hint_candidate_index = hint_symbol_index as i32
                }
            }
            hint_symbol_index = hint_symbol_index + 1
        }
        let mut argument_types: [utf8] = []
        let mut index: usize = 0
        while index < argument_ids.length() && !self._failed {
            let saved_arg_hint: utf8 = self._expected_type_hint
            if hint_candidate_count == 1 && hint_candidate_index >= 0 {
                let hint_symbol: ValkyrieFunctionSymbol = self._symbols⁅hint_candidate_index as usize⁆
                let expected_hint: utf8 = hint_symbol.param_types⁅index⁆
                if expected_hint.length() > 0 {
                    self._expected_type_hint = expected_hint
                }
            }
            let arg_type: utf8 = self.check_expr(argument_ids⁅index⁆)
            self._expected_type_hint = saved_arg_hint
            argument_types = valkan_push(argument_types, arg_type)
            index = index + 1
        }
        if self._failed {
            return ""
        }

        if call_prefix.length() == 0 && call_name == "raise" {
            self._call_symbols⁅call_expr_id as usize⁆ = "__builtin.raise"
            self.set_expr_type(call_expr_id, "void")
            return "void"
        }
        if call_prefix.length() == 0 {
            let local_return: utf8 = self.try_local_function_call(call_expr_id, call_name, argument_ids, argument_types)
            if self._failed {
                return ""
            }
            if local_return.length() > 0 {
                return local_return
            }
        }

        # 构造器变体先于同名包装函数解析，避免 `Some(x)` 命中同名辅助函数形成自递归。
        if valkan_string_list_index(self._constructor_variants, call_name) >= 0 {
            let variant_first: utf8 = self.try_variant_construct(
                call_expr_id, call_name, call_prefix, argument_ids, argument_types, self.span_of_expr(call_expr_id))
            if self._failed {
                return ""
            }
            if variant_first.length() > 0 {
                return variant_first
            }
        }

        let mut candidate_indices: [i32] = []
        let mut symbol_index: usize = 0
        while symbol_index < self._symbols.length() {
            let symbol: ValkyrieFunctionSymbol = self._symbols⁅symbol_index⁆
            if symbol.name == call_name && symbol.param_types.length() == argument_ids.length() {
                let allowed: bool = if call_prefix.length() > 0 {
                    self.symbol_allowed_for_qualified(symbol, self._current_module, call_prefix)
                }
                else {
                    self.symbol_allowed_for_unqualified(symbol, self._current_module)
                }
                if allowed {
                    candidate_indices = valkan_push(candidate_indices, symbol_index as i32)
                }
            }
            symbol_index = symbol_index + 1
        }
        if candidate_indices.length() == 0 {
            let associated_type: utf8 = self.try_associated_call(
                call_expr_id, call_name, call_prefix, argument_ids, argument_types, self.span_of_expr(call_expr_id))
            if self._failed {
                return ""
            }
            if associated_type.length() > 0 {
                return associated_type
            }
            self.fail_at_with_arguments(
                Typecheck,
                "VAL_TYPECHECK_UNRESOLVED_CALL",
                "",
                [DiagnosticArgument { name: "callee", value: callee_text }],
                self._current_module,
                self.span_of_expr(call_expr_id)
            )
            return ""
        }

        let mut selected: i32 = -1
        let mut selected_match: ValkyrieCandidateMatch = ValkyrieCandidateMatch { ok: false, return_type: "", expected_types: [], coerced: false }
        let mut candidate_pos: usize = 0
        while candidate_pos < candidate_indices.length() {
            let candidate: ValkyrieFunctionSymbol = self._symbols⁅candidate_indices⁅candidate_pos⁆ as usize⁆
            let outcome: ValkyrieCandidateMatch = self.match_candidate(candidate, argument_ids, argument_types)
            if outcome.ok {
                if selected < 0 {
                    selected = candidate_indices⁅candidate_pos⁆
                    selected_match = outcome
                }
                else if outcome.coerced == selected_match.coerced {
                    self.fail_at_with_arguments(
                        Typecheck,
                        "VAL_TYPECHECK_AMBIGUOUS_CALL",
                        "",
                        [DiagnosticArgument { name: "callee", value: callee_text }],
                        self._current_module,
                        self.span_of_expr(call_expr_id)
                    )
                    return ""
                }
                else if !outcome.coerced {
                    # 精确匹配候选替换容器强制转换候选。
                    selected = candidate_indices⁅candidate_pos⁆
                    selected_match = outcome
                }
            }
            candidate_pos = candidate_pos + 1
        }
        if selected < 0 {
            let first_candidate: ValkyrieFunctionSymbol = self._symbols⁅candidate_indices⁅0⁆ as usize⁆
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
                "VAL_TYPECHECK_CALL_ARGS",
                "",
                [DiagnosticArgument { name: "detail", value: detail }],
                self._current_module,
                self.span_of_expr(call_expr_id)
            )
            return ""
        }

        let chosen: ValkyrieFunctionSymbol = self._symbols⁅selected as usize⁆
        let mut free_target: utf8 = self.resolve_target_symbol(chosen)
        let specialized_free: utf8 = self.specialize_free_function_target(chosen, argument_ids, argument_types)
        if specialized_free.length() > 0 {
            free_target = specialized_free
        }
        self._call_symbols⁅call_expr_id as usize⁆ = free_target
        # 整数未定后缀字面量在调用点按形参类型落定
        index = 0
        while index < argument_ids.length() {
            let expected: utf8 = selected_match.expected_types⁅index⁆
            if valkyrie_is_numeric_type(expected) && valkyrie_type_is_default_integer(argument_types⁅index⁆) && self.ast_expr_is_unsuffixed_integer(argument_ids⁅index⁆) {
                self.set_expr_type(argument_ids⁅index⁆, expected)
                argument_types⁅index⁆ = expected
            }
            index = index + 1
        }
        let mut call_return_type: utf8 = selected_match.return_type
        if call_prefix.length() > 0 {
            let effective_prefix: utf8 = if valkyrie_type_is_self(call_prefix) && self._current_owner_type.length() > 0 {
                self._current_owner_type
            }
            else {
                call_prefix
            }
            let owner_params: [utf8] = valkyrie_owner_type_parameters(chosen.owner_type)
            let owner_args: [utf8] = valkyrie_type_arguments(effective_prefix)
            let mut combined_params: [utf8] = ["Self"]
            let mut combined_args: [utf8] = [effective_prefix]
            let mut owner_index: usize = 0
            while owner_index < owner_params.length() {
                combined_params = valkan_push(combined_params, owner_params⁅owner_index⁆)
                owner_index = owner_index + 1
            }
            owner_index = 0
            while owner_index < owner_params.length() && owner_index < owner_args.length() {
                combined_args = valkan_push(combined_args, owner_args⁅owner_index⁆)
                owner_index = owner_index + 1
            }
            call_return_type = valkyrie_substitute_type(call_return_type, combined_params, combined_args)
        }
        self.set_expr_type(call_expr_id, call_return_type)
        return call_return_type
    }

    micro find_call_candidate(self, name: utf8, prefix: utf8, arity: usize) -> i32 {
        let mut index: usize = 0
        while index < self._symbols.length() {
            let symbol: ValkyrieFunctionSymbol = self._symbols⁅index⁆
            if symbol.name == name && symbol.param_types.length() == arity {
                let allowed: bool = if prefix.length() > 0 {
                    self.symbol_allowed_for_qualified(symbol, self._current_module, prefix)
                }
                else {
                    self.symbol_allowed_for_unqualified(symbol, self._current_module)
                }
                if allowed {
                    return index as i32
                }
            }
            index = index + 1
        }
        return -1
    }

    micro variant_prefix_allows(self, prefix: utf8, item: ValkyrieUnite) -> bool {
        if prefix.length() == 0 {
            return true
        }
        let normalized: utf8 = prefix.replace("::", ".")
        let last: utf8 = valkyrie_last_segment_after_dot(normalized)
        if item.name.name == prefix || item.name.name == normalized || item.name.name == last {
            return true
        }
        if item.namespace_path.replace("::", ".") == normalized {
            return true
        }
        return false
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

    micro try_variant_construct(
        mut self,
        call_expr_id: i32,
        call_name: utf8,
        call_prefix: utf8,
        argument_ids: [i32],
        argument_types: [utf8],
        span: ValkyrieSpan
    ) -> utf8 {
        let mut matches: i32 = 0
        let mut found_type: utf8 = ""
        let mut found_fields: [ValkyrieField] = []
        let mut found_params: [utf8] = []
        let mut candidate_types: [utf8] = []
        let mut candidate_fields: [[ValkyrieField]] = []
        let mut candidate_params: [[utf8]] = []
        let mut module_index: usize = 0
        while module_index < self._modules.length() {
            let module: ValkyrieModule = self._modules⁅module_index⁆
            let mut unite_index: usize = 0
            while unite_index < module.unites.length() {
                let item: ValkyrieUnite = module.unites⁅unite_index⁆
                let allowed: bool = if call_prefix.length() == 0 {
                    self.variant_namespace_allowed(module.namespace_path, call_name, module_index)
                }
                else {
                    self.variant_prefix_allows(call_prefix, item)
                }
                if allowed {
                    let mut variant_index: usize = 0
                    while variant_index < item.variants.length() {
                        let variant: ValkyrieVariant = item.variants⁅variant_index⁆
                        if variant.name == call_name && self.variant_has_constructor(variant) {
                            matches = matches + 1
                            found_type = item.name.name
                            found_fields = variant.fields
                            found_params = item.type_parameters
                            candidate_types = valkan_push(candidate_types, item.name.name)
                            candidate_fields = valkan_push(candidate_fields, variant.fields)
                            candidate_params = valkan_push(candidate_params, item.type_parameters)
                        }
                        variant_index = variant_index + 1
                    }
                }
                unite_index = unite_index + 1
            }
            module_index = module_index + 1
        }
        if matches == 0 {
            return ""
        }
        if matches > 1 && self._expected_type_hint.length() > 0 {
            let hint_base: utf8 = valkyrie_type_last_segment(valkyrie_type_base(self._expected_type_hint))
            let mut filtered: i32 = 0
            let mut filtered_type: utf8 = ""
            let mut filtered_fields: [ValkyrieField] = []
            let mut filtered_params: [utf8] = []
            let mut candidate_index: usize = 0
            while candidate_index < candidate_types.length() {
                let candidate_base: utf8 = valkyrie_type_last_segment(valkyrie_type_base(candidate_types⁅candidate_index⁆))
                if candidate_base == hint_base {
                    filtered = filtered + 1
                    filtered_type = candidate_types⁅candidate_index⁆
                    filtered_fields = candidate_fields⁅candidate_index⁆
                    filtered_params = candidate_params⁅candidate_index⁆
                }
                candidate_index = candidate_index + 1
            }
            if filtered == 1 {
                matches = 1
                found_type = filtered_type
                found_fields = filtered_fields
                found_params = filtered_params
            }
        }
        if matches > 1 {
            self.fail_at_with_arguments(
                Typecheck,
                "VAL_TYPECHECK_AMBIGUOUS_VARIANT_CONSTRUCTION",
                "",
                [DiagnosticArgument { name: "name", value: call_name }],
                self._current_module,
                span
            )
            return ""
        }
        if found_fields.length() != argument_ids.length() {
            self.fail_at_with_arguments(
                Typecheck,
                "VAL_TYPECHECK_VARIANT_CONSTRUCTION_ARITY",
                "",
                [DiagnosticArgument { name: "variant", value: found_type ++ "." ++ call_name }],
                self._current_module,
                span
            )
            return ""
        }
        let mut bindings: [utf8] = valkan_empty_strings(found_params.length())
        let mut binding_args: [i32] = valkan_filled_i32(found_params.length(), -1)
        let mut index: usize = 0
        while index < found_fields.length() {
            let declared: utf8 = valkyrie_trim_type_text(found_fields⁅index⁆.ty)
            let outcome: ValkyrieBindOutcome = self.bind_generic_pattern(
                declared, argument_types⁅index⁆, argument_ids⁅index⁆, found_params, bindings)
            if !outcome.ok {
                self.fail_at_with_arguments(
                    Typecheck,
                    "VAL_TYPECHECK_VARIANT_CONSTRUCTION_ARGS",
                    "",
                    [DiagnosticArgument { name: "variant", value: found_type ++ "." ++ call_name }],
                    self._current_module,
                    span
                )
                return ""
            }
            let mut slot_index: usize = 0
            while slot_index < found_params.length() {
                if bindings⁅slot_index⁆.length() == 0 && outcome.bindings⁅slot_index⁆.length() > 0 {
                    binding_args⁅slot_index⁆ = argument_ids⁅index⁆
                }
                slot_index = slot_index + 1
            }
            bindings = outcome.bindings
            index = index + 1
        }
        if found_params.length() > 0 && self._expected_type_hint.length() > 0 {
            let hint_base: utf8 = valkyrie_type_last_segment(valkyrie_type_base(self._expected_type_hint))
            if hint_base == valkyrie_type_last_segment(valkyrie_type_base(found_type)) {
                let expected_args: [utf8] = valkyrie_type_arguments(self._expected_type_hint)
                if expected_args.length() == found_params.length() {
                    let mut param_index: usize = 0
                    while param_index < found_params.length() {
                        let bound: utf8 = bindings⁅param_index⁆
                        let mut expected: utf8 = valkyrie_trim_type_text(expected_args⁅param_index⁆)
                        if valkyrie_type_is_self(expected) && self._current_owner_type.length() > 0 {
                            expected = self._current_owner_type
                        }
                        let mut binding_arg: i32 = binding_args⁅param_index⁆
                        if binding_arg < 0 && param_index < argument_ids.length() {
                            binding_arg = argument_ids⁅param_index⁆
                        }
                        if bound.length() == 0 {
                            bindings⁅param_index⁆ = expected
                        }
                        else if !self.types_compatible(expected, bound, binding_arg) {
                            self.fail_at_with_arguments(
                                Typecheck,
                                "VAL_TYPECHECK_VARIANT_GENERIC_CONFLICT",
                                "",
                                [DiagnosticArgument { name: "variant", value: found_type ++ "." ++ call_name }],
                                self._current_module,
                                span
                            )
                            return ""
                        }
                        else if valkyrie_is_numeric_type(expected) && valkyrie_type_is_default_integer(bound)
                            && self.ast_expr_is_unsuffixed_integer(binding_arg) {
                            bindings⁅param_index⁆ = expected
                            self.set_expr_type(binding_arg, expected)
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
                        "VAL_TYPECHECK_VARIANT_GENERIC_INFER",
                        "",
                        [DiagnosticArgument { name: "variant", value: found_type ++ "." ++ call_name }],
                        self._current_module,
                        span
                    )
                    return ""
                }
                missing_index = missing_index + 1
            }
        }
        index = 0
        while index < found_fields.length() {
            let declared: utf8 = valkyrie_substitute_type(found_fields⁅index⁆.ty, found_params, bindings)
            if !self.types_compatible(declared, argument_types⁅index⁆, argument_ids⁅index⁆) {
                self.fail_at_with_arguments(
                    Typecheck,
                    "VAL_TYPECHECK_VARIANT_CONSTRUCTION_ARGS",
                    "",
                    [DiagnosticArgument { name: "variant", value: found_type ++ "." ++ call_name }],
                    self._current_module,
                    span
                )
                return ""
            }
            if valkyrie_is_numeric_type(declared) && valkyrie_type_is_default_integer(argument_types⁅index⁆) && self.ast_expr_is_unsuffixed_integer(argument_ids⁅index⁆) {
                self.set_expr_type(argument_ids⁅index⁆, declared)
            }
            index = index + 1
        }
        let mut result_type: utf8 = found_type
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
            result_type = found_type ++ "<" ++ generic_args ++ ">"
        }
        self.set_expr_type(call_expr_id, result_type)
        if call_expr_id >= 0 && call_expr_id < self._variant_types.length() as i32 {
            self._variant_types⁅call_expr_id as usize⁆ = found_type
            self._variant_names⁅call_expr_id as usize⁆ = call_name
        }
        return result_type
    }

    micro bind_generic_pattern(self, declared: utf8, actual: utf8, argument_id: i32, type_params: [utf8], bindings: [utf8]) -> ValkyrieBindOutcome {
        let mut updated: [utf8] = bindings
        let mut used_coercion: bool = false
        let mut inner_name: utf8 = ""
        let mut inner_actual: utf8 = actual
        let direct_slot: i32 = valkan_string_list_index(type_params, declared)
        if direct_slot >= 0 {
            inner_name = declared
        }
        else if declared.starts_with("[") && declared.ends_with("]") && declared.length() >= 3 {
            if actual == "[]" {
                return ValkyrieBindOutcome { ok: true, bindings: updated, expected: declared, coerced: false }
            }
            inner_name = valkyrie_trim_type_text(declared.slice(1, declared.length() - 2))
            if actual.starts_with("[") && actual.ends_with("]") && actual.length() >= 3 {
                inner_actual = valkyrie_trim_type_text(actual.slice(1, actual.length() - 2))
            }
            else if valkyrie_type_is_array_container(actual) {
                # 容器强制转换候选：保留可用性，但标记为非精确匹配，供重载消歧优先。
                inner_actual = valkyrie_type_generic_first_arg(actual)
                used_coercion = true
            }
            else {
                return ValkyrieBindOutcome { ok: false, bindings: bindings, expected: "", coerced: false }
            }
        }
        else if declared.starts_with("&") {
            inner_name = valkyrie_trim_type_text(declared.slice(1, declared.length() - 1))
            inner_actual = valkyrie_unwrap_reference(actual)
        }
        else if (declared.starts_with("micro(") || declared.starts_with("fn("))
            && (actual.starts_with("micro(") || actual.starts_with("fn(")) {
            let declared_arrow: i32 = valkyrie_type_arrow_index(declared)
            let actual_arrow: i32 = valkyrie_type_arrow_index(actual)
            if declared_arrow > 0 && actual_arrow > 0 {
                let declared_prefix: usize = if declared.starts_with("micro(") { 6 as usize } else { 3 as usize }
                let actual_prefix: usize = if actual.starts_with("micro(") { 6 as usize } else { 3 as usize }
                let declared_left: utf8 = declared.slice(0, declared_arrow as usize).trim()
                let actual_left: utf8 = actual.slice(0, actual_arrow as usize).trim()
                if declared_left.length() >= declared_prefix + 1 && actual_left.length() >= actual_prefix + 1 {
                    let declared_params: [utf8] = valkyrie_split_type_list(
                        declared_left.slice(declared_prefix, declared_left.length() - declared_prefix - 1))
                    let actual_params: [utf8] = valkyrie_split_type_list(
                        actual_left.slice(actual_prefix, actual_left.length() - actual_prefix - 1))
                    if declared_params.length() == actual_params.length() {
                        let mut fn_param_index: usize = 0
                        while fn_param_index < declared_params.length() {
                            let param_bind: ValkyrieBindOutcome = self.bind_generic_pattern(
                                valkyrie_strip_mut_prefix(declared_params⁅fn_param_index⁆),
                                valkyrie_strip_mut_prefix(actual_params⁅fn_param_index⁆),
                                argument_id, type_params, updated)
                            if !param_bind.ok {
                                return ValkyrieBindOutcome { ok: false, bindings: bindings, expected: "", coerced: false }
                            }
                            updated = param_bind.bindings
                            if param_bind.coerced {
                                used_coercion = true
                            }
                            fn_param_index = fn_param_index + 1
                        }
                        let declared_ret: utf8 = declared.slice(declared_arrow as usize + 2, declared.length() - declared_arrow as usize - 2).trim()
                        let actual_ret: utf8 = actual.slice(actual_arrow as usize + 2, actual.length() - actual_arrow as usize - 2).trim()
                        let ret_bind: ValkyrieBindOutcome = self.bind_generic_pattern(
                            declared_ret, actual_ret, argument_id, type_params, updated)
                        if !ret_bind.ok {
                            return ValkyrieBindOutcome { ok: false, bindings: bindings, expected: "", coerced: false }
                        }
                        updated = ret_bind.bindings
                        if ret_bind.coerced {
                            used_coercion = true
                        }
                        return ValkyrieBindOutcome { ok: true, bindings: updated, expected: declared, coerced: used_coercion }
                    }
                }
            }
        }
        else {
            let declared_base: utf8 = valkyrie_type_base(declared)
            let declared_args: [utf8] = valkyrie_type_arguments(declared)
            let actual_base: utf8 = valkyrie_type_base(actual)
            let actual_args: [utf8] = valkyrie_type_arguments(actual)
            if declared_base == actual_base && declared_args.length() == 1 && actual_args.length() == 1 {
                inner_name = declared_args⁅0⁆
                inner_actual = actual_args⁅0⁆
            }
        }
        let slot: i32 = valkan_string_list_index(type_params, inner_name)
        if slot >= 0 {
            let bound: utf8 = updated⁅slot as usize⁆
            if bound.length() == 0 {
                updated⁅slot as usize⁆ = inner_actual
                if direct_slot >= 0 {
                    return ValkyrieBindOutcome { ok: true, bindings: updated, expected: inner_actual, coerced: used_coercion }
                }
                return ValkyrieBindOutcome { ok: true, bindings: updated, expected: declared, coerced: used_coercion }
            }
            if !self.types_compatible(bound, inner_actual, argument_id) {
                return ValkyrieBindOutcome { ok: false, bindings: bindings, expected: "", coerced: false }
            }
            if direct_slot >= 0 {
                return ValkyrieBindOutcome { ok: true, bindings: updated, expected: bound, coerced: used_coercion }
            }
            return ValkyrieBindOutcome { ok: true, bindings: updated, expected: declared, coerced: used_coercion }
        }
        if !self.types_compatible(declared, actual, argument_id) {
            return ValkyrieBindOutcome { ok: false, bindings: bindings, expected: "", coerced: false }
        }
        return ValkyrieBindOutcome { ok: true, bindings: updated, expected: declared, coerced: used_coercion }
    }

    micro match_candidate(self, symbol: ValkyrieFunctionSymbol, argument_ids: [i32], argument_types: [utf8]) -> ValkyrieCandidateMatch {
        let mut bindings: [utf8] = valkan_empty_strings(symbol.type_parameters.length())
        let mut expected_types: [utf8] = []
        let mut coerced: bool = false
        let mut index: usize = 0
        while index < symbol.param_types.length() {
            let declared: utf8 = symbol.param_types⁅index⁆
            let actual: utf8 = argument_types⁅index⁆
            let outcome_bind: ValkyrieBindOutcome = self.bind_generic_pattern(
                declared, actual, argument_ids⁅index⁆, symbol.type_parameters, bindings)
            if !outcome_bind.ok {
                return ValkyrieCandidateMatch { ok: false, return_type: "", expected_types: [], coerced: false }
            }
            bindings = outcome_bind.bindings
            expected_types = valkan_push(expected_types, outcome_bind.expected)
            if outcome_bind.coerced {
                coerced = true
            }
            index = index + 1
        }
        let mut return_type: utf8 = symbol.return_type
        let generic_return: i32 = valkan_string_list_index(symbol.type_parameters, return_type)
        if generic_return >= 0 {
            let bound_return: utf8 = bindings⁅generic_return as usize⁆
            if bound_return.length() == 0 {
                return ValkyrieCandidateMatch { ok: false, return_type: "", expected_types: [], coerced: false }
            }
            return_type = bound_return
        }
        else {
            let mut used_params: [utf8] = []
            let mut used_args: [utf8] = []
            let mut tp_index: usize = 0
            while tp_index < symbol.type_parameters.length() {
                let bound: utf8 = bindings⁅tp_index⁆
                if bound.length() > 0 {
                    used_params = valkan_push(used_params, symbol.type_parameters⁅tp_index⁆)
                    used_args = valkan_push(used_args, bound)
                }
                tp_index = tp_index + 1
            }
            if used_params.length() > 0 {
                return_type = valkyrie_substitute_type(return_type, used_params, used_args)
            }
        }
        return ValkyrieCandidateMatch {
            ok: true,
            return_type: return_type,
            expected_types: expected_types,
            coerced: coerced
        }
    }
}
