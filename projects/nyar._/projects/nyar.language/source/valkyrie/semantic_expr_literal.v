namespace nyar.language.valkyrie;

using nyar.language.valkyrie;

using std.collection::{ArrayList};
using std.io;
using std.data.text.valkyrie;
using nyar.language.valkyrie.hir;

imply ValkyrieAnalyzer {
    micro check_binary_type(mut self, expr_id: i32, op: ValkyrieBinaryOperator, left_id: i32, left_type: utf8, right_id: i32, right_type: utf8) -> utf8 {
        if valkyrie_binary_operator_is_logical(op) {
            if !valkyrie_type_is_bool(left_type) || !valkyrie_type_is_bool(right_type) {
                self.fail_at_with_arguments(
                    Typecheck,
                    "valkyrie.typecheck.binary_logical",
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
            # 内建标量比较之外，先收集自定义运算符声明：用户 `imply` 提供的 ==、< 等
            # 必须在比较内建回退之前进入同一候选、声明与实例链，否则比较表达式会
            # 直接按语法二元节点降成机器比较（01 §4.17）。
            if !valkyrie_is_builtin_type(left_type) || !valkyrie_is_builtin_type(right_type) {
                let custom_compare_type: utf8 = self.try_custom_binary_operator(expr_id, op, left_id, left_type, right_id, right_type)
                if self._failed {
                    return ""
                }
                if custom_compare_type.length() > 0 {
                    return custom_compare_type
                }
            }
            if left_type == right_type && self.flags_type_exists(left_type) {
                if valkyrie_binary_operator_is_equality(op) {
                    return "bool"
                }
                self.fail_at_with_arguments(
                    Typecheck,
                    "valkyrie.typecheck.binary_flags_eq",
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
                    "valkyrie.typecheck.binary_compare",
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
                "valkyrie.typecheck.binary_concat",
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
            "valkyrie.typecheck.binary_operands",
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
        let left_base: utf8 = valkyrie_method_owner_key(valkyrie_unwrap_reference(left_type))
        let mut selected: i32 = -1
        let mut selected_return: utf8 = ""
        let mut symbol_cursor: i64 = valkan_name_table_find(self._symbol_index, op_text)
        while symbol_cursor >= 0 {
            let symbol_index: usize = symbol_cursor as usize
            let symbol: ValkyrieFunctionSymbol = self._symbols⁅symbol_index⁆
            if symbol.name == op_text && symbol.param_types.length() == 2 && self.symbol_visible_from(symbol, self._current_module) {
                let owner_base: utf8 = valkyrie_method_owner_key(symbol.owner_type)
                if owner_base == left_base {
                    let owner_params: [utf8] = valkyrie_owner_type_parameters(symbol.owner_type)
                    let owner_args: [utf8] = valkyrie_type_arguments(valkyrie_unwrap_reference(left_type))
                    let mut combined_params: ArrayList<utf8> = ArrayList::new(owner_params.length() + 1)
                    combined_params.push("Self")
                    let mut combined_args: ArrayList<utf8> = ArrayList::new(owner_params.length() + 1)
                    combined_args.push(left_type)
                    let mut owner_index: usize = 0
                    while owner_index < owner_params.length() {
                        combined_params.push(owner_params⁅owner_index⁆)
                        owner_index = owner_index + 1
                    }
                    owner_index = 0
                    while owner_index < owner_params.length() && owner_index < owner_args.length() {
                        combined_args.push(owner_args⁅owner_index⁆)
                        owner_index = owner_index + 1
                    }
                    let combined_params_array: [utf8] = combined_params.to_array()
                    let combined_args_array: [utf8] = combined_args.to_array()
                    let self_param: utf8 = valkyrie_substitute_type(symbol.param_types⁅0⁆, combined_params_array, combined_args_array)
                    let other_param: utf8 = valkyrie_substitute_type(symbol.param_types⁅1⁆, combined_params_array, combined_args_array)
                    if self.types_compatible(self_param, left_type, left_id) && self.types_compatible(other_param, right_type, right_id) {
                        if selected >= 0 {
                            self.fail_at_with_arguments(
                                Typecheck,
                                "valkyrie.typecheck.ambiguous_operator",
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
                        selected_return = valkyrie_substitute_type(symbol.return_type, combined_params_array, combined_args_array)
                    }
                }
            }
            symbol_cursor = self._symbol_next⁅symbol_index⁆
        }
        if selected < 0 {
            return ""
        }
        let chosen: ValkyrieFunctionSymbol = self._symbols⁅selected as usize⁆
        # 与显式成员调用同一目标链：先解析声明目标，泛型所有者在具体接收者下取特化实例；
        # 特化后目标经文本反查声明身份（过渡期，01 §4.17 第①步同型）。
        let mut target_text: utf8 = self.resolve_target_symbol(chosen)
        let specialized_target: utf8 = self.specialize_method_target(chosen, valkyrie_unwrap_reference(left_type))
        if specialized_target.length() > 0 {
            target_text = specialized_target
        }
        if expr_id >= 0 && expr_id < self._call_symbols.length() as i32 {
            self._call_symbols⁅expr_id as usize⁆ = target_text
            let mut declaration: i32 = chosen.declaration_id
            if specialized_target.length() > 0 {
                declaration = self.valkan_declaration_of_symbol(specialized_target)
            }
            self._call_declarations⁅expr_id as usize⁆ = declaration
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
        let saved_array_hint: utf8 = self._expected_type_hint
        let array_hint: utf8 = valkyrie_trim_type_text(saved_array_hint)
        let mut element_hint: utf8 = ""
        if valkyrie_type_is_array_sugar(array_hint) {
            element_hint = valkyrie_trim_type_text(array_hint.slice(1, array_hint.length() - 2))
        }
        if element_hint.length() > 0 {
            self._expected_type_hint = element_hint
        }
        let mut element_type: utf8 = self.check_expr(elements⁅0⁆)
        self._expected_type_hint = saved_array_hint
        if self._failed {
            return ""
        }
        let mut index: usize = 1
        while index < elements.length() && !self._failed {
            if element_hint.length() > 0 {
                self._expected_type_hint = element_hint
            }
            let current: utf8 = self.check_expr(elements⁅index⁆)
            self._expected_type_hint = saved_array_hint
            if self._failed {
                return ""
            }
            if !self.types_compatible(element_type, current, elements⁅index⁆) {
                let unified: utf8 = self.normalize_common_type(elements⁅0⁆, element_type, elements⁅index⁆, current)
                if unified.length() == 0 {
                    self.fail_at_with_arguments(
                        Typecheck,
                        "valkyrie.typecheck.array_literal",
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
        self._prof_variant_count = self._prof_variant_count + 1
        return self.try_bare_variant_impl(expr_id, path)
    }

    micro try_bare_variant_impl(mut self, expr_id: i32, path: utf8) -> utf8 {
        let normalized: utf8 = valkyrie_normalize_separators(path)
        if valkyrie_last_separator_index(normalized) >= 0 {
            return ""
        }
        let mut matches: i32 = 0
        let mut found_type: utf8 = ""
        let mut candidate_types: ArrayList<utf8> = ArrayList::new(4)
        let mut variant_cursor: i64 = valkan_name_table_find(self._variant_index, normalized)
        while variant_cursor >= 0 {
            let variant_entry: ValkyrieVariantIndexEntry = self._variant_entries⁅variant_cursor as usize⁆
            if variant_entry.name == normalized {
                let module: ValkyrieModule = self._modules⁅variant_entry.module_index⁆
                let item: ValkyrieUnite = module.unites⁅variant_entry.unite_index⁆
                if self.variant_namespace_allowed(module.namespace_path, item.name.name, normalized, variant_entry.module_index) {
                    let variant: ValkyrieVariant = item.variants⁅variant_entry.variant_index⁆
                    if variant.name == normalized && variant.fields.length() == 0 {
                        matches = matches + 1
                        found_type = item.name.name
                        candidate_types.push(item.name.name)
                    }
                }
            }
            variant_cursor = self._variant_next⁅variant_cursor as usize⁆
        }
        let mut enum_cursor: i64 = valkan_name_table_find(self._enum_variant_index, normalized)
        while enum_cursor >= 0 {
            let enum_entry: ValkyrieVariantIndexEntry = self._enum_variant_entries⁅enum_cursor as usize⁆
            if enum_entry.name == normalized {
                let module: ValkyrieModule = self._modules⁅enum_entry.module_index⁆
                let item: ValkyrieEnum = module.enum_declarations⁅enum_entry.unite_index⁆
                if self.variant_namespace_allowed(module.namespace_path, item.name.name, normalized, enum_entry.module_index) {
                    matches = matches + 1
                    found_type = item.name.name
                    candidate_types.push(item.name.name)
                }
            }
            enum_cursor = self._enum_variant_next⁅enum_cursor as usize⁆
        }
        if matches > 1 && self._expected_type_hint.length() > 0 {
            let mut filtered: i32 = 0
            let mut filtered_type: utf8 = ""
            let hint_base: utf8 = valkyrie_type_last_segment(valkyrie_type_base(self._expected_type_hint))
            let mut candidate_index: usize = 0
            while candidate_index < candidate_types.length() {
                let candidate: utf8 = candidate_types⁅candidate_index⁆
                if self._expected_type_hint == candidate || hint_base == candidate {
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

    # 变体短名可见性：同文件（含特化实例）、主空间或显式导入的命名空间；绑定导入需引入类型名或变体名。
    micro variant_namespace_allowed(self, item_ns: utf8, type_name: utf8, variant_name: utf8, module_index: usize) -> bool {
        if self.same_file_scope(module_index, self._current_module) {
            return true
        }
        let shared: i64 = self.primary_shared_module(self._current_module)
        if shared >= 0 {
            let shared_module: ValkyrieModule = self._modules⁅shared as usize⁆
            let mut shared_index: usize = 0
            while shared_index < shared_module.imports.length() {
                let shared_item: ValkyrieImport = shared_module.imports⁅shared_index⁆
                if !shared_item.is_primary && valkyrie_namespace_path_equal(shared_item.path, item_ns) {
                    if shared_item.glob || shared_item.bindings.length() == 0 {
                        return true
                    }
                    if valkan_string_list_contains(shared_item.bindings, variant_name)
                        || valkan_string_list_contains(shared_item.bindings, type_name) {
                        return true
                    }
                }
                shared_index = shared_index + 1
            }
        }
        let module: ValkyrieModule = self._modules⁅self._current_module⁆
        let mut index: usize = 0
        while index < module.imports.length() {
            let import_item: ValkyrieImport = module.imports⁅index⁆
            if !import_item.is_primary && valkyrie_namespace_path_equal(import_item.path, item_ns) {
                if import_item.glob || import_item.bindings.length() == 0 {
                    return true
                }
                if valkan_string_list_contains(import_item.bindings, variant_name)
                    || valkan_string_list_contains(import_item.bindings, type_name) {
                    return true
                }
            }
            index = index + 1
        }
        return false
    }

}
