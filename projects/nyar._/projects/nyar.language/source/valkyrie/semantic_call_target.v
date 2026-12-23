namespace nyar.language.valkyrie;

using nyar.language.valkyrie;

using std.collection::{ArrayList};
using std.io;
using std.data.text.valkyrie;
using nyar.language.valkyrie.hir;

imply ValkyrieAnalyzer {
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
        let mut scan_byte: usize = 0
        let mut scan_scalar: usize = 0
        let scan_bytes: usize = local_type.byte_length()
        while scan_byte + 1 < scan_bytes {
            if local_type.byte_at(scan_byte) == 45 as u8 && local_type.byte_at(scan_byte + 1) == 62 as u8 {
                arrow = scan_scalar as i32
                break
            }
            let width: usize = local_type.char_width_at(scan_byte)
            if width == 0 {
                scan_byte = scan_byte + 1
            }
            else {
                scan_byte = scan_byte + width
            }
            scan_scalar = scan_scalar + 1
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
                "valkyrie.typecheck.function_value_call_arity",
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
                    "valkyrie.typecheck.function_value_call_args",
                    "",
                    [DiagnosticArgument { name: "symbol", value: symbol_name }],
                    self._current_module,
                    self.span_of_expr(call_expr_id)
                )
                return ""
            }
            if self.type_is_numeric_identity(expected) && valkyrie_type_is_default_integer(argument_types⁅param_index⁆) && self.ast_expr_is_unsuffixed_integer(argument_ids⁅param_index⁆) {
                self.set_expr_type(argument_ids⁅param_index⁆, expected)
            }
            param_index = param_index + 1
        }
        let return_type: utf8 = valkyrie_trim_type_text(local_type.slice(arrow as usize + 2, local_type.length() - arrow as usize - 2))
        self._call_symbols⁅call_expr_id as usize⁆ = symbol_name
        # 闭包值调用使用合成符号，不指向函数声明。
        self._call_declarations⁅call_expr_id as usize⁆ = -1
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
        let local_type: utf8 = self._current_locals.get((local_index as usize + 1) as isize).unwrap().ty
        return self.try_function_value_call(call_expr_id, valkyrie_closure_symbol(call_name), local_type, argument_ids, argument_types)
    }

    micro check_call(mut self, call_expr_id: i32, callee_expr_id: i32, argument_ids: [i32]) -> utf8 {
        self._prof_call_count = self._prof_call_count + 1
        return self.check_call_impl(call_expr_id, callee_expr_id, argument_ids)
    }

    micro check_call_impl(mut self, call_expr_id: i32, callee_expr_id: i32, argument_ids: [i32]) -> utf8 {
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
                "valkyrie.typecheck.call_target_invalid",
                "",
                [],
                self._current_module,
                self.span_of_expr(call_expr_id)
            )
            return ""
        }
        let normalized: utf8 = valkyrie_normalize_separators(callee_text)
        let sep: i32 = valkyrie_last_separator_index(normalized)
        let mut call_name: utf8 = if sep >= 0 { normalized.slice(sep as usize + 1, normalized.length() - sep as usize - 1) } else { normalized }
        let call_prefix: utf8 = if sep > 0 { normalized.slice(0, sep as usize) } else { "" }
        if call_prefix.length() == 0 {
            let mut lt_index: i32 = -1
            let mut scan_byte: usize = 0
            let mut scan_scalar: usize = 0
            let scan_bytes: usize = call_name.byte_length()
            while scan_byte < scan_bytes {
                if call_name.byte_at(scan_byte) == 60 as u8 {
                    lt_index = scan_scalar as i32
                    break
                }
                let width: usize = call_name.char_width_at(scan_byte)
                if width == 0 {
                    scan_byte = scan_byte + 1
                }
                else {
                    scan_byte = scan_byte + width
                }
                scan_scalar = scan_scalar + 1
            }
            if lt_index > 0 {
                call_name = call_name.slice(0, lt_index as usize)
            }
        }

        # 类型构造/转换语法：`i64(x)` 及数值透明别名 `Count(x)` 在无同名函数、局部值与变体且单参数时按显式转换处理
        if call_prefix.length() == 0 && self.type_is_numeric_identity(call_name)
            && self.find_local(call_name) < 0 && self._constructor_variant_index.lookup(call_name) < 0 {
            let direct: i32 = self.find_call_candidate(call_name, call_prefix, argument_ids.length())
            if direct < 0 && argument_ids.length() == 1 {
                let value_type: utf8 = self.check_expr(argument_ids⁅0⁆)
                if self._failed {
                    return ""
                }
                if self.type_is_numeric_identity(value_type) {
                    self.set_expr_type(call_expr_id, call_name)
                    return call_name
                }
            }
        }

        # 候选集合只由调用名、限定前缀、实参个数与当前模块决定：一次收集后，
        # 同时服务实参期望类型提示与最终重载决议，避免同名候选被重复扫描两遍。
        let mut candidate_indices: ArrayList<i32> = ArrayList::new(4)
        let mut symbol_cursor: i64 = self._symbol_index.lookup(call_name)
        while symbol_cursor >= 0 {
            let symbol_index: usize = symbol_cursor as usize
            self._prof_candidate_visits = self._prof_candidate_visits + 1
            let symbol: ValkyrieFunctionSymbol = self._symbols⁅symbol_index⁆
            if symbol.name == call_name && symbol.param_types.length() == argument_ids.length() {
                let allowed: bool = if call_prefix.length() > 0 {
                    self.symbol_allowed_for_qualified(symbol, self._current_module, call_prefix)
                }
                else {
                    self.symbol_allowed_for_unqualified(symbol, self._current_module)
                }
                if allowed {
                    self._prof_candidate_hits = self._prof_candidate_hits + 1
                    candidate_indices.push(symbol_index as i32)
                }
            }
            symbol_cursor = self._symbol_next⁅symbol_index⁆
        }
        let mut hint_candidate_index: i32 = -1
        let mut hint_candidate_count: i32 = 0
        let mut hint_pos: usize = 0
        while hint_pos < candidate_indices.length() {
            let hint_symbol_index: i32 = candidate_indices⁅hint_pos⁆
            let hint_symbol: ValkyrieFunctionSymbol = self._symbols⁅hint_symbol_index as usize⁆
            if hint_symbol.type_parameters.length() == 0 {
                hint_candidate_count = hint_candidate_count + 1
                hint_candidate_index = hint_symbol_index
            }
            hint_pos = hint_pos + 1
        }
        # 单参数构造器变体的期望提示：由外层期望类型（如 Option<T>）推导字段实参类型，
        # 让 `Some(Struct { ... })` 内的字面量拿到具体泛型实参。
        let mut variant_arg_hint: utf8 = ""
        if hint_candidate_count == 0 && argument_ids.length() == 1 && self._expected_type_hint.length() > 0 {
            # 期望提示按完整限定路径校验声明命名空间，不能只看同短名的其他包声明。
            let hint_text: utf8 = valkyrie_normalize_separators(self._expected_type_hint)
            let hint_base: utf8 = valkyrie_type_last_segment(valkyrie_type_base(hint_text))
            let hint_args: [utf8] = valkyrie_type_arguments(hint_text)
            let mut type_cursor: i64 = self._type_index.lookup(hint_base)
            while type_cursor >= 0 && variant_arg_hint.length() == 0 {
                let type_entry: ValkyrieTypeIndexEntry = self._type_entries⁅type_cursor as usize⁆
                if type_entry.kind == 1 as i32 && type_entry.name == hint_base {
                    let scan: ValkyrieModule = self._modules⁅type_entry.module_index⁆
                    let item: ValkyrieUnite = scan.unites⁅type_entry.decl_index⁆
                    if item.name.name == hint_base && item.type_parameters.length() == hint_args.length()
                        && self.type_declaration_matches_key(hint_text, type_entry.module_index, item.name.name) {
                        let mut variant_index: usize = 0
                        while variant_index < item.variants.length() {
                            let variant: ValkyrieVariant = item.variants⁅variant_index⁆
                            if variant.name == call_name && variant.fields.length() == 1 {
                                variant_arg_hint = valkyrie_substitute_type(variant.fields⁅0⁆.ty, item.type_parameters, hint_args)
                            }
                            variant_index = variant_index + 1
                        }
                    }
                }
                type_cursor = self._type_next⁅type_cursor as usize⁆
            }
        }
        let mut argument_types: ArrayList<utf8> = ArrayList::new(argument_ids.length())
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
            else if variant_arg_hint.length() > 0 {
                self._expected_type_hint = variant_arg_hint
            }
            let arg_type: utf8 = self.check_expr(argument_ids⁅index⁆)
            self._expected_type_hint = saved_arg_hint
            argument_types.push(arg_type)
            index = index + 1
        }
        if self._failed {
            return ""
        }

        # 名字只作为内建回退入口：用户可见的同名声明优先参与正常候选决议。
        if candidate_indices.length() == 0 && call_prefix.length() == 0 && call_name == "raise" {
            self._call_symbols⁅call_expr_id as usize⁆ = valkyrie_builtin_symbol("raise")
            self.set_expr_type(call_expr_id, "void")
            return "void"
        }
        # 自由函数形式的数组追加：`push(array, value)` 与 `array.push(value)` 共用内建。
        if candidate_indices.length() == 0 && call_prefix.length() == 0 && call_name == "push" && argument_ids.length() == 2 {
            let raw_receiver_type: utf8 = valkyrie_trim_type_text(argument_types⁅0⁆)
            let receiver_type: utf8 = self.resolve_transparent_alias(raw_receiver_type)
            if valkyrie_type_is_array_sugar(receiver_type) {
                let element_type: utf8 = valkyrie_trim_type_text(receiver_type.slice(1, receiver_type.length() - 2))
                if self.types_compatible(element_type, argument_types⁅1⁆, argument_ids⁅1⁆) {
                    self._call_symbols⁅call_expr_id as usize⁆ = valkyrie_builtin_symbol("array_push")
                    self.set_expr_type(call_expr_id, raw_receiver_type)
                    return raw_receiver_type
                }
            }
        }
        if call_prefix.length() == 0 {
            let local_return: utf8 = self.try_local_function_call(call_expr_id, call_name, argument_ids, argument_types.to_array())
            if self._failed {
                return ""
            }
            if local_return.length() > 0 {
                return local_return
            }
        }

        # 构造器变体先于同名包装函数解析，避免 `Some(x)` 命中同名辅助函数形成自递归。
        if self._constructor_variant_index.lookup(call_name) >= 0 {
            let variant_first: utf8 = self.try_variant_construct(
                call_expr_id, call_name, call_prefix, argument_ids, argument_types.to_array(), self.span_of_expr(call_expr_id))
            if self._failed {
                return ""
            }
            if variant_first.length() > 0 {
                return variant_first
            }
        }

        if candidate_indices.length() > 1 {
            # 同包定义遮蔽导入的同名函数。
            let current_package: utf8 = self._units⁅self._current_module⁆.package_name
            let mut local_indices: ArrayList<i32> = ArrayList::new(candidate_indices.length())
            let mut local_scan: usize = 0
            while local_scan < candidate_indices.length() {
                let candidate_index: i32 = candidate_indices⁅local_scan⁆
                if self._symbols⁅candidate_index as usize⁆.package_name == current_package {
                    local_indices.push(candidate_index)
                }
                local_scan = local_scan + 1
            }
            if local_indices.length() > 0 {
                candidate_indices = local_indices
            }
        }
        if candidate_indices.length() == 0 {
            let associated_type: utf8 = self.try_associated_call(
                call_expr_id, call_name, call_prefix, argument_ids, argument_types.to_array(), self.span_of_expr(call_expr_id))
            if self._failed {
                return ""
            }
            if associated_type.length() > 0 {
                return associated_type
            }
            self.fail_at_with_arguments(
                Typecheck,
                "valkyrie.typecheck.unresolved_call",
                "",
                [DiagnosticArgument { name: "callee", value: callee_text }],
                self._current_module,
                self.span_of_expr(call_expr_id)
            )
            return ""
        }

        let argument_types_array: [utf8] = argument_types.to_array()
        let mut selected: i32 = -1
        let mut selected_match: ValkyrieCandidateMatch = ValkyrieCandidateMatch { ok: false, return_type: "", expected_types: [], coerced: false }
        let mut candidate_pos: usize = 0
        while candidate_pos < candidate_indices.length() {
            let candidate: ValkyrieFunctionSymbol = self._symbols⁅candidate_indices⁅candidate_pos⁆ as usize⁆
            let outcome: ValkyrieCandidateMatch = self.match_candidate(candidate, argument_ids, argument_types_array)
            if outcome.ok {
                if selected < 0 {
                    selected = candidate_indices⁅candidate_pos⁆
                    selected_match = outcome
                }
                else if outcome.coerced == selected_match.coerced {
                    self.fail_at_with_arguments(
                        Typecheck,
                        "valkyrie.typecheck.ambiguous_call",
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
                "valkyrie.typecheck.call_args",
                "",
                [DiagnosticArgument { name: "detail", value: detail }],
                self._current_module,
                self.span_of_expr(call_expr_id)
            )
            return ""
        }

        let chosen: ValkyrieFunctionSymbol = self._symbols⁅selected as usize⁆
        let mut free_target: utf8 = self.resolve_target_symbol(chosen)
        let mut free_declaration: i32 = chosen.declaration_id
        # 机器算子目标按声明属性结构化判定，不检查目标文本前缀。
        if !self.symbol_resolves_x64_operator(chosen) {
            let specialized_free: ValkyrieSpecializedTarget = self.specialize_free_function_target(chosen, argument_ids, argument_types_array)
            if specialized_free.symbol.length() > 0 {
                free_target = specialized_free.symbol
                free_declaration = specialized_free.declaration
            }
        }
        self._call_symbols⁅call_expr_id as usize⁆ = free_target
        self._call_declarations⁅call_expr_id as usize⁆ = free_declaration
        # 整数未定后缀字面量在调用点按形参类型落定
        index = 0
        while index < argument_ids.length() {
            let expected: utf8 = selected_match.expected_types⁅index⁆
            if self.type_is_numeric_identity(expected) && valkyrie_type_is_default_integer(argument_types⁅index⁆) && self.ast_expr_is_unsuffixed_integer(argument_ids⁅index⁆) {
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
            let mut combined_params: ArrayList<utf8> = ArrayList::new(owner_params.length() + 1)
            combined_params.push("Self")
            let mut combined_args: ArrayList<utf8> = ArrayList::new(owner_params.length() + 1)
            combined_args.push(effective_prefix)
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
            call_return_type = valkyrie_substitute_type(call_return_type, combined_params.to_array(), combined_args.to_array())
        }
        self.set_expr_type(call_expr_id, call_return_type)
        return call_return_type
    }

    micro find_call_candidate(self, name: utf8, prefix: utf8, arity: usize) -> i32 {
        let mut cursor: i64 = self._symbol_index.lookup(name)
        while cursor >= 0 {
            let index: usize = cursor as usize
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
            cursor = self._symbol_next⁅index⁆
        }
        return -1
    }

    micro variant_prefix_allows(self, prefix: utf8, item: ValkyrieUnite) -> bool {
        if prefix.length() == 0 {
            return true
        }
        let normalized: utf8 = valkyrie_normalize_separators(prefix)
        let last: utf8 = valkyrie_last_segment_after_dot(normalized)
        if item.name.name == prefix || item.name.name == normalized || item.name.name == last {
            return true
        }
        if valkyrie_namespace_path_equal(item.namespace_path, normalized) {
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
        let mut found_key: utf8 = ""
        let mut found_fields: [ValkyrieField] = []
        let mut found_params: [utf8] = []
        let mut candidate_types: ArrayList<utf8> = ArrayList::new(4)
        let mut candidate_fields: ArrayList<[ValkyrieField]> = ArrayList::new(4)
        let mut candidate_params: ArrayList<[utf8]> = ArrayList::new(4)
        # 候选类型的声明身份键（命名空间.名字）：提示类型按声明匹配，不按短名。
        let mut candidate_keys: ArrayList<utf8> = ArrayList::new(4)
        let mut variant_cursor: i64 = self._variant_index.lookup(call_name)
        while variant_cursor >= 0 {
            let entry: ValkyrieVariantIndexEntry = self._variant_entries⁅variant_cursor as usize⁆
            if entry.name == call_name {
                let module: ValkyrieModule = self._modules⁅entry.module_index⁆
                let item: ValkyrieUnite = module.unites⁅entry.unite_index⁆
                let allowed: bool = if call_prefix.length() == 0 {
                    self.variant_namespace_allowed(module.namespace_path, item.name.name, call_name, entry.module_index)
                }
                else {
                    self.variant_prefix_allows(call_prefix, item)
                        && self.type_scope_allowed(module.namespace_path, item.name.name, entry.module_index)
                }
                if allowed {
                    let variant: ValkyrieVariant = item.variants⁅entry.variant_index⁆
                    if variant.name == call_name && self.variant_has_constructor(variant) {
                        matches = matches + 1
                        found_type = item.name.name
                        found_key = valkyrie_normalize_separators(self.module_namespace(entry.module_index)) ++ "." ++ item.name.name
                        found_fields = variant.fields
                        found_params = item.type_parameters
                        candidate_types.push(item.name.name)
                        candidate_fields.push(variant.fields)
                        candidate_params.push(item.type_parameters)
                        candidate_keys.push(valkyrie_normalize_separators(self.module_namespace(entry.module_index)) ++ "." ++ item.name.name)
                    }
                }
            }
            variant_cursor = self._variant_next⁅variant_cursor as usize⁆
        }
        if matches == 0 {
            return ""
        }
        if matches > 1 && self._expected_type_hint.length() > 0 {
            let hint_key: utf8 = self.type_declaration_key(self._expected_type_hint)
            let mut filtered: i32 = 0
            let mut filtered_type: utf8 = ""
            let mut filtered_key: utf8 = ""
            let mut filtered_fields: [ValkyrieField] = []
            let mut filtered_params: [utf8] = []
            let mut candidate_index: usize = 0
            while candidate_index < candidate_types.length() {
                let candidate_key: utf8 = candidate_keys⁅candidate_index⁆
                if hint_key.length() > 0 && candidate_key == hint_key {
                    filtered = filtered + 1
                    filtered_type = candidate_types⁅candidate_index⁆
                    filtered_key = candidate_key
                    filtered_fields = candidate_fields⁅candidate_index⁆
                    filtered_params = candidate_params⁅candidate_index⁆
                }
                candidate_index = candidate_index + 1
            }
            if filtered == 1 {
                matches = 1
                found_type = filtered_type
                found_key = filtered_key
                found_fields = filtered_fields
                found_params = filtered_params
            }
        }
        if matches > 1 {
            self.fail_at_with_arguments(
                Typecheck,
                "valkyrie.typecheck.ambiguous_variant_construction",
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
                "valkyrie.typecheck.variant_construction_arity",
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
                    "valkyrie.typecheck.variant_construction_args",
                    "",
                    [DiagnosticArgument { name: "variant", value: found_type ++ "." ++ call_name }],
                    self._current_module,
                    span
                )
                return ""
            }
            let mut slot_index: usize = 0
            while slot_index < found_params.length() {
                if binding_args⁅slot_index⁆ < 0 && outcome.bindings⁅slot_index⁆.length() > 0 {
                    binding_args⁅slot_index⁆ = argument_ids⁅index⁆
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
                                "valkyrie.typecheck.variant_generic_conflict",
                                "",
                                [DiagnosticArgument { name: "variant", value: found_type ++ "." ++ call_name }],
                                self._current_module,
                                span
                            )
                            return ""
                        }
                        else if self.type_is_numeric_identity(expected) && valkyrie_type_is_default_integer(bound)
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
                        "valkyrie.typecheck.variant_generic_infer",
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
                    "valkyrie.typecheck.variant_construction_args",
                    "",
                    [DiagnosticArgument { name: "variant", value: found_type ++ "." ++ call_name }],
                    self._current_module,
                    span
                )
                return ""
            }
            if self.type_is_numeric_identity(declared) && valkyrie_type_is_default_integer(argument_types⁅index⁆) && self.ast_expr_is_unsuffixed_integer(argument_ids⁅index⁆) {
                self.set_expr_type(argument_ids⁅index⁆, declared)
            }
            index = index + 1
        }
        let mut result_type: utf8 = found_type
        if found_key.length() > 0 {
            result_type = found_key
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
        self.set_expr_type(call_expr_id, result_type)
        if call_expr_id >= 0 && call_expr_id < self._variant_types.length() as i32 {
            self._variant_types⁅call_expr_id as usize⁆ = found_type
            if found_key.length() > 0 {
                self._variant_types⁅call_expr_id as usize⁆ = found_key
            }
            self._variant_names⁅call_expr_id as usize⁆ = call_name
        }
        return result_type
    }

    # 结构化类型形状码：把已解析到声明终点的类型文本一次性归类为数组/引用/函数/名义四种节点，
    # 调用方按节点种类分派，不再在绑定规则里反复比较前缀。0=名义，1=数组，2=引用，3=函数。
    micro type_shape_kind(self, ty: utf8) -> i32 {
        let trimmed: utf8 = valkyrie_trim_type_text(ty)
        if trimmed.starts_with("[") && trimmed.ends_with("]") && trimmed.length() >= 3 { return 1 }
        if trimmed.starts_with("&") && trimmed.length() >= 2 { return 2 }
        if (trimmed.starts_with("micro(") || trimmed.starts_with("fn(")) && valkyrie_type_arrow_index(trimmed) > 0 { return 3 }
        return 0
    }

    micro type_shape_inner(self, ty: utf8, kind: i32) -> utf8 {
        let trimmed: utf8 = valkyrie_trim_type_text(ty)
        if kind == 1 { return valkyrie_trim_type_text(trimmed.slice(1, trimmed.length() - 2)) }
        if kind == 2 { return valkyrie_trim_type_text(trimmed.slice(1, trimmed.length() - 1)) }
        return trimmed
    }

    micro type_shape_prefix(self, ty: utf8) -> usize {
        let trimmed: utf8 = valkyrie_trim_type_text(ty)
        if trimmed.starts_with("micro(") { return 6 as usize }
        return 3 as usize
    }

    micro bind_generic_pattern(self, declared: utf8, actual: utf8, argument_id: i32, type_params: [utf8], bindings: [utf8]) -> ValkyrieBindOutcome {
        # 形参和实参都先沿透明别名解析到结构类型，再按数组、引用、函数结构本身绑定泛型；
        # 别名只是声明侧的书签，不能决定这里的分派。
        let resolved_declared: utf8 = self.resolve_transparent_alias(declared)
        let resolved_actual: utf8 = self.resolve_transparent_alias(actual)
        let declared_shape: i32 = self.type_shape_kind(resolved_declared)
        let actual_shape: i32 = self.type_shape_kind(resolved_actual)
        if type_params.length() == 0 && declared_shape == 0 {
            if !self.types_compatible(declared, actual, argument_id) {
                return ValkyrieBindOutcome { ok: false, bindings: bindings, expected: "", coerced: false }
            }
            return ValkyrieBindOutcome { ok: true, bindings: bindings, expected: declared, coerced: false }
        }
        let mut updated: [utf8] = bindings
        let mut used_coercion: bool = false
        let mut inner_name: utf8 = ""
        let mut inner_actual: utf8 = actual
        let direct_slot: i32 = valkan_string_list_index(type_params, declared)
        if direct_slot >= 0 {
            inner_name = declared
        }
        else if declared_shape == 1 {
            if resolved_actual == "[]" {
                return ValkyrieBindOutcome { ok: true, bindings: updated, expected: declared, coerced: false }
            }
            inner_name = valkyrie_trim_type_text(resolved_declared.slice(1, resolved_declared.length() - 2))
            if resolved_actual.starts_with("[") && resolved_actual.ends_with("]") && resolved_actual.length() >= 3 {
                inner_actual = valkyrie_trim_type_text(resolved_actual.slice(1, resolved_actual.length() - 2))
            }
            else if self.type_is_std_array_container(actual) {
                # 容器强制转换候选：保留可用性，但标记为非精确匹配，供重载消歧优先。
                inner_actual = valkyrie_type_generic_first_arg(actual)
                used_coercion = true
            }
            else {
                return ValkyrieBindOutcome { ok: false, bindings: bindings, expected: "", coerced: false }
            }
        }
        else if declared_shape == 2 {
            inner_name = valkyrie_trim_type_text(resolved_declared.slice(1, resolved_declared.length() - 1))
            inner_actual = valkyrie_unwrap_reference(actual)
        }
        else if declared_shape == 3 && actual_shape == 3 {
            let declared_arrow: i32 = valkyrie_type_arrow_index(resolved_declared)
            let actual_arrow: i32 = valkyrie_type_arrow_index(resolved_actual)
            if declared_arrow > 0 && actual_arrow > 0 {
                let declared_prefix: usize = self.type_shape_prefix(resolved_declared)
                let actual_prefix: usize = self.type_shape_prefix(resolved_actual)
                let declared_left: utf8 = resolved_declared.slice(0, declared_arrow as usize).trim()
                let actual_left: utf8 = resolved_actual.slice(0, actual_arrow as usize).trim()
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
                        let declared_ret: utf8 = resolved_declared.slice(declared_arrow as usize + 2, resolved_declared.length() - declared_arrow as usize - 2).trim()
                        let actual_ret: utf8 = resolved_actual.slice(actual_arrow as usize + 2, resolved_actual.length() - actual_arrow as usize - 2).trim()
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
        if symbol.type_parameters.length() == 0 {
            let mut expected_fast: ArrayList<utf8> = ArrayList::new(symbol.param_types.length())
            let mut coerced_fast: bool = false
            let mut fast_index: usize = 0
            while fast_index < symbol.param_types.length() {
                let declared_fast: utf8 = symbol.param_types⁅fast_index⁆
                let actual_fast: utf8 = argument_types⁅fast_index⁆
                let outcome_fast: ValkyrieBindOutcome = self.bind_generic_pattern(
                    declared_fast, actual_fast, argument_ids⁅fast_index⁆, symbol.type_parameters, [])
                if !outcome_fast.ok {
                    return ValkyrieCandidateMatch { ok: false, return_type: "", expected_types: [], coerced: false }
                }
                expected_fast.push(outcome_fast.expected)
                if outcome_fast.coerced {
                    coerced_fast = true
                }
                fast_index = fast_index + 1
            }
            return ValkyrieCandidateMatch {
                ok: true,
                return_type: symbol.return_type,
                expected_types: expected_fast.to_array(),
                coerced: coerced_fast
            }
        }
        let mut bindings: [utf8] = valkan_empty_strings(symbol.type_parameters.length())
        let mut expected_types: ArrayList<utf8> = ArrayList::new(symbol.param_types.length())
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
            expected_types.push(outcome_bind.expected)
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
            let mut used_params: ArrayList<utf8> = ArrayList::new(symbol.type_parameters.length())
            let mut used_args: ArrayList<utf8> = ArrayList::new(symbol.type_parameters.length())
            let mut tp_index: usize = 0
            while tp_index < symbol.type_parameters.length() {
                let bound: utf8 = bindings⁅tp_index⁆
                if bound.length() > 0 {
                    used_params.push(symbol.type_parameters⁅tp_index⁆)
                    used_args.push(bound)
                }
                tp_index = tp_index + 1
            }
            if used_params.length() > 0 {
                return_type = valkyrie_substitute_type(return_type, used_params.to_array(), used_args.to_array())
            }
        }
        return ValkyrieCandidateMatch {
            ok: true,
            return_type: return_type,
            expected_types: expected_types.to_array(),
            coerced: coerced
        }
    }
}
