namespace nyar.language.valkyrie;

using std.data.text.valkyrie;
using nyar.language.valkyrie.hir;

imply ValkyrieAnalyzer {
    micro check_binary_type(mut self, op: utf8, left_id: i32, left_type: utf8, right_id: i32, right_type: utf8) -> utf8 {
        if op == "&&" || op == "||" {
            if left_type != "bool" || right_type != "bool" {
                self.fail_at("typecheck", "VAL_TYPECHECK_BINARY",
                    "逻辑运算需要 bool 操作数，实际 " ++ left_type ++ " 与 " ++ right_type,
                    self._current_module, self.span_of_expr(left_id))
                return ""
            }
            return "bool"
        }
        if op == "==" || op == "!=" || op == "<" || op == "<=" || op == ">" || op == ">=" {
            let common: utf8 = self.normalize_common_type(left_id, left_type, right_id, right_type)
            if common.length() == 0 {
                self.fail_at("typecheck", "VAL_TYPECHECK_BINARY",
                    "比较运算类型不匹配：" ++ left_type ++ " 与 " ++ right_type,
                    self._current_module, self.span_of_expr(left_id))
                return ""
            }
            return "bool"
        }
        if op == "++" {
            if (left_type == "utf8" || left_type == "string") && (right_type == "utf8" || right_type == "string") {
                return "utf8"
            }
            if left_type == right_type && left_type.starts_with("[") {
                return left_type
            }
            self.fail_at("typecheck", "VAL_TYPECHECK_BINARY",
                "拼接运算需要相同文本或数组类型，实际 " ++ left_type ++ " 与 " ++ right_type,
                self._current_module, self.span_of_expr(left_id))
            return ""
        }
        # 算术与位运算
        if valkyrie_is_numeric_type(left_type) && valkyrie_is_numeric_type(right_type) {
            let common: utf8 = self.normalize_common_type(left_id, left_type, right_id, right_type)
            if common.length() > 0 {
                return common
            }
        }
        if (op == "&" || op == "|") && valkyrie_is_integer_type(left_type) && valkyrie_is_integer_type(right_type) {
            let common: utf8 = self.normalize_common_type(left_id, left_type, right_id, right_type)
            if common.length() > 0 {
                return common
            }
        }
        self.fail_at("typecheck", "VAL_TYPECHECK_BINARY",
            "二元运算类型不匹配：" ++ left_type ++ " " ++ op ++ " " ++ right_type,
            self._current_module, self.span_of_expr(left_id))
        return ""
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
                    self.fail_at("typecheck", "VAL_TYPECHECK_ARRAY_LITERAL",
                        "数组元素类型不一致：" ++ element_type ++ " 与 " ++ current, self._current_module, span)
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

    micro check_struct_literal(mut self, expr_id: i32, type_name: utf8, field_names: [utf8], field_values: [i32], span: ValkyrieSpan) -> utf8 {
        if !self.user_type_exists(type_name) {
            self.fail_at("typecheck", "VAL_TYPECHECK_UNKNOWN_TYPE",
                "未知结构类型：" ++ type_name, self._current_module, span)
            return ""
        }
        let mut index: usize = 0
        while index < field_values.length() {
            let value_type: utf8 = self.check_expr(field_values⁅index⁆)
            if self._failed {
                return ""
            }
            let declared: utf8 = self.struct_field_type(type_name, field_names⁅index⁆)
            if declared.length() == 0 {
                self.fail_at("typecheck", "VAL_TYPECHECK_FIELD",
                    "类型 " ++ type_name ++ " 上不存在字段 " ++ field_names⁅index⁆, self._current_module, span)
                return ""
            }
            if !self.types_compatible(declared, value_type, field_values⁅index⁆) {
                self.fail_at("typecheck", "VAL_TYPECHECK_STRUCT_LITERAL",
                    "结构字段类型不匹配：" ++ field_names⁅index⁆ ++ " 期望 " ++ declared ++ "，实际 " ++ value_type,
                    self._current_module, span)
                return ""
            }
            index = index + 1
        }
        self.set_expr_type(expr_id, type_name)
        return type_name
    }

    micro struct_field_type(self, raw_type: utf8, field: utf8) -> utf8 {
        let base: utf8 = valkyrie_type_last_segment(valkyrie_type_base(raw_type))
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
                            return item.fields⁅field_index⁆.ty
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

    micro index_result_type(self, raw_type: utf8) -> utf8 {
        let ty: utf8 = valkyrie_trim_type_text(raw_type)
        if ty.starts_with("[") && ty.ends_with("]") && ty.length() >= 3 {
            return ty.slice(1, ty.length() - 2)
        }
        let base: utf8 = valkyrie_type_base(ty)
        if base == "ArrayList" || base == "List" || base == "Array" {
            return valkyrie_type_generic_first_arg(ty)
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
            else:
                return true
        }
    }

    micro is_builtin_length_receiver(self, ty: utf8) -> bool {
        if ty.starts_with("[") && ty.ends_with("]") {
            return true
        }
        if ty == "utf8" || ty == "string" {
            return true
        }
        let base: utf8 = valkyrie_type_base(ty)
        return base == "ArrayList" || base == "List" || base == "Array"
    }

    micro check_method_call(
        mut self,
        call_expr_id: i32,
        receiver_id: i32,
        method_name: utf8,
        argument_ids: [i32],
        span: ValkyrieSpan
    ) -> utf8 {
        let receiver_type: utf8 = self.check_expr(receiver_id)
        if self._failed {
            return ""
        }
        let mut argument_types: [utf8] = []
        let mut index: usize = 0
        while index < argument_ids.length() && !self._failed {
            let arg_type: utf8 = self.check_expr(argument_ids⁅index⁆)
            argument_types = valkan_push(argument_types, arg_type)
            index = index + 1
        }
        if self._failed {
            return ""
        }
        let trimmed_receiver: utf8 = valkyrie_trim_type_text(receiver_type)
        if method_name == "length" && argument_ids.length() == 0 && self.is_builtin_length_receiver(trimmed_receiver) {
            self._call_symbols⁅call_expr_id as usize⁆ = "__builtin.length"
            if call_expr_id >= 0 && call_expr_id < self._method_receivers.length() as i32 {
                self._method_receivers⁅call_expr_id as usize⁆ = receiver_id
            }
            self.set_expr_type(call_expr_id, "usize")
            return "usize"
        }
        let receiver_base: utf8 = valkyrie_type_last_segment(valkyrie_type_base(receiver_type))
        let mut candidate_indices: [i32] = []
        let mut symbol_index: usize = 0
        while symbol_index < self._symbols.length() {
            let symbol: ValkyrieFunctionSymbol = self._symbols⁅symbol_index⁆
            if symbol.name == method_name && symbol.param_types.length() == argument_ids.length() + 1 {
                let owner_base: utf8 = valkyrie_type_last_segment(valkyrie_type_base(symbol.owner_type))
                if owner_base.length() > 0 && owner_base == receiver_base && self.symbol_visible_from(symbol, self._current_module) {
                    candidate_indices = valkan_push(candidate_indices, symbol_index as i32)
                }
            }
            symbol_index = symbol_index + 1
        }
        if candidate_indices.length() == 0 {
            self.fail_at("typecheck", "VAL_TYPECHECK_UNRESOLVED_CALL",
                "未解析的方法调用：" ++ receiver_type ++ "." ++ method_name, self._current_module, span)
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
        let mut selected_match: ValkyrieCandidateMatch = ValkyrieCandidateMatch { ok: false, return_type: "", expected_types: [] }
        let receiver_args: [utf8] = valkyrie_type_arguments(receiver_type)
        let mut candidate_pos: usize = 0
        while candidate_pos < candidate_indices.length() {
            let candidate: ValkyrieFunctionSymbol = self._symbols⁅candidate_indices⁅candidate_pos⁆ as usize⁆
            let owner_params: [utf8] = valkyrie_owner_type_parameters(candidate.owner_type)
            let mut adjusted_params: [utf8] = []
            let mut param_index: usize = 0
            while param_index < candidate.param_types.length() {
                if param_index == 0 {
                    adjusted_params = valkan_push(adjusted_params, receiver_type)
                }
                else {
                    adjusted_params = valkan_push(
                        adjusted_params,
                        valkyrie_substitute_type(candidate.param_types⁅param_index⁆, owner_params, receiver_args))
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
                return_type: valkyrie_substitute_type(candidate.return_type, owner_params, receiver_args),
                type_parameters: candidate.type_parameters,
                is_private: candidate.is_private,
                is_exported: candidate.is_exported,
                has_self: candidate.has_self
            }
            let outcome: ValkyrieCandidateMatch = self.match_candidate(adjusted, full_ids, full_types)
            if outcome.ok {
                if selected >= 0 {
                    self.fail_at("typecheck", "VAL_TYPECHECK_AMBIGUOUS_CALL",
                        "方法调用存在歧义：" ++ receiver_type ++ "." ++ method_name, self._current_module, span)
                    return ""
                }
                selected = candidate_indices⁅candidate_pos⁆
                selected_match = outcome
            }
            candidate_pos = candidate_pos + 1
        }
        if selected < 0 {
            self.fail_at("typecheck", "VAL_TYPECHECK_CALL_ARGS",
                "方法调用参数不匹配：" ++ receiver_type ++ "." ++ method_name, self._current_module, span)
            return ""
        }
        let chosen: ValkyrieFunctionSymbol = self._symbols⁅selected as usize⁆
        self._call_symbols⁅call_expr_id as usize⁆ = chosen.symbol
        if call_expr_id >= 0 && call_expr_id < self._method_receivers.length() as i32 {
            self._method_receivers⁅call_expr_id as usize⁆ = receiver_id
        }
        index = 0
        while index < argument_ids.length() {
            let expected: utf8 = selected_match.expected_types⁅index + 1⁆
            if valkyrie_is_numeric_type(expected) && argument_types⁅index⁆ == "i64" && self.ast_expr_is_unsuffixed_integer(argument_ids⁅index⁆) {
                self.set_expr_type(argument_ids⁅index⁆, expected)
            }
            index = index + 1
        }
        self.set_expr_type(call_expr_id, selected_match.return_type)
        return selected_match.return_type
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
        let normalized: utf8 = call_prefix.replace("::", ".")
        let prefix_last: utf8 = valkyrie_last_segment_after_dot(normalized)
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
        if candidate_indices.length() == 0 {
            return ""
        }
        let mut selected: i32 = -1
        let mut selected_match: ValkyrieCandidateMatch = ValkyrieCandidateMatch { ok: false, return_type: "", expected_types: [] }
        let mut candidate_pos: usize = 0
        while candidate_pos < candidate_indices.length() {
            let candidate: ValkyrieFunctionSymbol = self._symbols⁅candidate_indices⁅candidate_pos⁆ as usize⁆
            let outcome: ValkyrieCandidateMatch = self.match_candidate(candidate, argument_ids, argument_types)
            if outcome.ok {
                if selected >= 0 {
                    self.fail_at("typecheck", "VAL_TYPECHECK_AMBIGUOUS_CALL",
                        "关联调用存在歧义：" ++ call_prefix ++ "." ++ call_name, self._current_module, span)
                    return ""
                }
                selected = candidate_indices⁅candidate_pos⁆
                selected_match = outcome
            }
            candidate_pos = candidate_pos + 1
        }
        if selected < 0 {
            self.fail_at("typecheck", "VAL_TYPECHECK_CALL_ARGS",
                "关联调用参数不匹配：" ++ call_prefix ++ "." ++ call_name, self._current_module, span)
            return ""
        }
        let chosen: ValkyrieFunctionSymbol = self._symbols⁅selected as usize⁆
        self._call_symbols⁅call_expr_id as usize⁆ = chosen.symbol
        self.set_expr_type(call_expr_id, selected_match.return_type)
        return selected_match.return_type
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
            self.fail_at("typecheck", "VAL_TYPECHECK_CALL",
                "调用目标必须是函数名或限定路径", self._current_module, self.span_of_expr(call_expr_id))
            return ""
        }
        let normalized: utf8 = callee_text.replace("::", ".")
        let sep: i32 = valkyrie_last_separator_index(normalized)
        let call_name: utf8 = if sep >= 0 { normalized.slice(sep as usize + 1, normalized.length() - sep as usize - 1) } else { normalized }
        let call_prefix: utf8 = if sep > 0 { normalized.slice(0, sep as usize) } else { "" }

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

        let mut argument_types: [utf8] = []
        let mut index: usize = 0
        while index < argument_ids.length() && !self._failed {
            let arg_type: utf8 = self.check_expr(argument_ids⁅index⁆)
            argument_types = valkan_push(argument_types, arg_type)
            index = index + 1
        }
        if self._failed {
            return ""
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
            let variant_type: utf8 = self.try_variant_construct(
                call_expr_id, call_name, call_prefix, argument_ids, argument_types, self.span_of_expr(call_expr_id))
            if self._failed {
                return ""
            }
            if variant_type.length() > 0 {
                return variant_type
            }
            self.fail_at("typecheck", "VAL_TYPECHECK_UNRESOLVED_CALL",
                "未解析的调用：" ++ callee_text, self._current_module, self.span_of_expr(call_expr_id))
            return ""
        }

        let mut selected: i32 = -1
        let mut selected_match: ValkyrieCandidateMatch = ValkyrieCandidateMatch { ok: false, return_type: "", expected_types: [] }
        let mut candidate_pos: usize = 0
        while candidate_pos < candidate_indices.length() {
            let candidate: ValkyrieFunctionSymbol = self._symbols⁅candidate_indices⁅candidate_pos⁆ as usize⁆
            let outcome: ValkyrieCandidateMatch = self.match_candidate(candidate, argument_ids, argument_types)
            if outcome.ok {
                if selected >= 0 {
                    self.fail_at("typecheck", "VAL_TYPECHECK_AMBIGUOUS_CALL",
                        "重载调用存在歧义：" ++ callee_text, self._current_module, self.span_of_expr(call_expr_id))
                    return ""
                }
                selected = candidate_indices⁅candidate_pos⁆
                selected_match = outcome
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
            self.fail_at("typecheck", "VAL_TYPECHECK_CALL_ARGS",
                "调用参数不匹配：" ++ detail, self._current_module, self.span_of_expr(call_expr_id))
            return ""
        }

        let chosen: ValkyrieFunctionSymbol = self._symbols⁅selected as usize⁆
        self._call_symbols⁅call_expr_id as usize⁆ = chosen.symbol
        # 整数未定后缀字面量在调用点按形参类型落定
        index = 0
        while index < argument_ids.length() {
            let expected: utf8 = selected_match.expected_types⁅index⁆
            if valkyrie_is_numeric_type(expected) && argument_types⁅index⁆ == "i64" && self.ast_expr_is_unsuffixed_integer(argument_ids⁅index⁆) {
                self.set_expr_type(argument_ids⁅index⁆, expected)
                argument_types⁅index⁆ = expected
            }
            index = index + 1
        }
        self.set_expr_type(call_expr_id, selected_match.return_type)
        return selected_match.return_type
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
        let mut module_index: usize = 0
        while module_index < self._modules.length() {
            let module: ValkyrieModule = self._modules⁅module_index⁆
            let mut unite_index: usize = 0
            while unite_index < module.unites.length() {
                let item: ValkyrieUnite = module.unites⁅unite_index⁆
                if self.variant_prefix_allows(call_prefix, item) {
                    let mut variant_index: usize = 0
                    while variant_index < item.variants.length() {
                        let variant: ValkyrieVariant = item.variants⁅variant_index⁆
                        if variant.name == call_name {
                            matches = matches + 1
                            found_type = item.name.name
                            found_fields = variant.fields
                            found_params = item.type_parameters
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
        if matches > 1 {
            self.fail_at("typecheck", "VAL_TYPECHECK_AMBIGUOUS_CALL",
                "变体构造存在歧义：" ++ call_name, self._current_module, span)
            return ""
        }
        if found_fields.length() != argument_ids.length() {
            self.fail_at("typecheck", "VAL_TYPECHECK_CALL_ARGS",
                "变体构造参数数量不匹配：" ++ found_type ++ "." ++ call_name, self._current_module, span)
            return ""
        }
        let mut bindings: [utf8] = valkan_empty_strings(found_params.length())
        let mut index: usize = 0
        while index < found_fields.length() {
            let declared: utf8 = found_fields⁅index⁆.ty
            let slot: i32 = valkan_string_list_index(found_params, declared)
            let mut expected: utf8 = declared
            if slot >= 0 {
                let bound: utf8 = bindings⁅slot as usize⁆
                if bound.length() == 0 {
                    bindings⁅slot as usize⁆ = argument_types⁅index⁆
                    expected = argument_types⁅index⁆
                }
                else {
                    expected = bound
                }
            }
            if !self.types_compatible(expected, argument_types⁅index⁆, argument_ids⁅index⁆) {
                self.fail_at("typecheck", "VAL_TYPECHECK_CALL_ARGS",
                    "变体构造参数类型不匹配：" ++ found_type ++ "." ++ call_name, self._current_module, span)
                return ""
            }
            if valkyrie_is_numeric_type(expected) && argument_types⁅index⁆ == "i64" && self.ast_expr_is_unsuffixed_integer(argument_ids⁅index⁆) {
                self.set_expr_type(argument_ids⁅index⁆, expected)
            }
            index = index + 1
        }
        let mut result_type: utf8 = found_type
        if found_params.length() > 0 && bindings.length() > 0 {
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

    micro match_candidate(self, symbol: ValkyrieFunctionSymbol, argument_ids: [i32], argument_types: [utf8]) -> ValkyrieCandidateMatch {
        let mut bindings: [utf8] = valkan_empty_strings(symbol.type_parameters.length())
        let mut expected_types: [utf8] = []
        let mut index: usize = 0
        while index < symbol.param_types.length() {
            let declared: utf8 = symbol.param_types⁅index⁆
            let actual: utf8 = argument_types⁅index⁆
            let generic_slot: i32 = valkan_string_list_index(symbol.type_parameters, declared)
            if generic_slot >= 0 {
                let bound: utf8 = bindings⁅generic_slot as usize⁆
                if bound.length() == 0 {
                    bindings⁅generic_slot as usize⁆ = actual
                    expected_types = valkan_push(expected_types, actual)
                }
                else {
                    if !self.types_compatible(bound, actual, argument_ids⁅index⁆) {
                        return ValkyrieCandidateMatch { ok: false, return_type: "", expected_types: [] }
                    }
                    expected_types = valkan_push(expected_types, bound)
                }
            }
            else {
                if !self.types_compatible(declared, actual, argument_ids⁅index⁆) {
                    return ValkyrieCandidateMatch { ok: false, return_type: "", expected_types: [] }
                }
                expected_types = valkan_push(expected_types, declared)
            }
            index = index + 1
        }
        let mut return_type: utf8 = symbol.return_type
        let generic_return: i32 = valkan_string_list_index(symbol.type_parameters, return_type)
        if generic_return >= 0 {
            let bound_return: utf8 = bindings⁅generic_return as usize⁆
            if bound_return.length() == 0 {
                return ValkyrieCandidateMatch { ok: false, return_type: "", expected_types: [] }
            }
            return_type = bound_return
        }
        return ValkyrieCandidateMatch {
            ok: true,
            return_type: return_type,
            expected_types: expected_types
        }
    }
}
