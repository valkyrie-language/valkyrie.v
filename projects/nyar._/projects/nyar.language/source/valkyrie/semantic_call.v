namespace nyar.language.valkyrie;

using nyar.language.valkyrie;

using std.collection::{ArrayList};
using std.io;
using std.data.text.valkyrie;
using nyar.language.valkyrie.hir;

imply ValkyrieAnalyzer {
    micro candidate_bound_assoc(self, candidate: ValkyrieFunctionSymbol, full_ids: [i32], full_types: [utf8]) -> ValkyrieBoundMap {
        let mut result_params: ArrayList<utf8> = ArrayList::new(4)
        let mut result_args: ArrayList<utf8> = ArrayList::new(4)
        if candidate.module_index < 0 || candidate.function_index < 0 {
            return ValkyrieBoundMap { params: result_params.to_array(), args: result_args.to_array() }
        }
        let candidate_module_index: usize = candidate.module_index as usize
        if candidate_module_index >= self._modules.length() {
            return ValkyrieBoundMap { params: result_params.to_array(), args: result_args.to_array() }
        }
        let candidate_module: ValkyrieModule = self._modules⁅candidate_module_index⁆
        let candidate_function_index: usize = candidate.function_index as usize
        if candidate_function_index >= candidate_module.functions.length() {
            return ValkyrieBoundMap { params: result_params.to_array(), args: result_args.to_array() }
        }
        let candidate_decl: ValkyrieFunction = candidate_module.functions⁅candidate_function_index⁆
        if candidate_decl.bounds.length() == 0 {
            return ValkyrieBoundMap { params: result_params.to_array(), args: result_args.to_array() }
        }
        let mut preliminary: [utf8] = valkan_empty_strings(candidate.type_parameters.length())
        let mut bind_index: usize = 0
        while bind_index < candidate.param_types.length() && bind_index < full_types.length() {
            let outcome: ValkyrieBindOutcome = self.bind_generic_pattern(
                candidate.param_types⁅bind_index⁆, full_types⁅bind_index⁆,
                full_ids⁅bind_index⁆, candidate.type_parameters, preliminary)
            if !outcome.ok {
                return ValkyrieBoundMap { params: result_params.to_array(), args: result_args.to_array() }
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
                let actual_base: utf8 = valkyrie_method_owner_key(actual_ty)
                let actual_args: [utf8] = valkyrie_type_arguments(actual_ty)
                let mut trait_texts: ArrayList<utf8> = ArrayList::new(2)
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
                            trait_texts.push(segment)
                        }
                        trait_start = trait_scan + 1
                    }
                    trait_scan = trait_scan + 1
                }
                let mut trait_text_index: usize = 0
                while trait_text_index < trait_texts.length() {
                    let trait_text: utf8 = trait_texts.get((trait_text_index + 1) as isize).unwrap()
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
                                let mut impl_cursor: i64 = valkan_name_table_find(self._impl_owner_index, actual_base)
                                while impl_cursor >= 0 {
                                    let impl_entry: ValkyrieTraitImplIndexEntry = self._impl_entries⁅impl_cursor as usize⁆
                                    let impl_module: ValkyrieModule = self._modules⁅impl_entry.module_index⁆
                                    let impl_item: ValkyrieTraitImpl = impl_module.trait_impls⁅impl_entry.impl_index⁆
                                    let item_owner_base: utf8 = valkyrie_method_owner_key(impl_item.owner_type)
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
                                                    result_params.push(assoc_target)
                                                    result_args.push(resolved)
                                                }
                                            }
                                            assoc_index = assoc_index + 1
                                        }
                                    }
                                    impl_cursor = self._impl_next⁅impl_cursor as usize⁆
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
        return ValkyrieBoundMap { params: result_params.to_array(), args: result_args.to_array() }
    }

    # 按所有者键从 trait 实现索引收集关联类型绑定与 trait 方法候选。
    micro collect_impl_candidates_for_owner(
        self,
        owner_key: utf8,
        method_name: utf8,
        arity: usize,
        receiver_type_for_args: utf8,
        mut candidate_indices: ArrayList<i32>,
        mut bound_assoc_params: ArrayList<utf8>,
        mut bound_assoc_args: ArrayList<utf8>
    ) -> unit {
        let mut cursor: i64 = valkan_name_table_find(self._impl_owner_index, owner_key)
        while cursor >= 0 {
            let entry: ValkyrieTraitImplIndexEntry = self._impl_entries⁅cursor as usize⁆
            let impl_module: ValkyrieModule = self._modules⁅entry.module_index⁆
            let impl_item: ValkyrieTraitImpl = impl_module.trait_impls⁅entry.impl_index⁆
            let impl_owner_base: utf8 = valkyrie_method_owner_key(impl_item.owner_type)
            if impl_owner_base == owner_key {
                let trait_base: utf8 = valkyrie_type_last_segment(valkyrie_type_base(impl_item.trait_name))
                let impl_owner_params: [utf8] = valkyrie_owner_type_parameters(impl_item.owner_type)
                let impl_receiver_args: [utf8] = valkyrie_type_arguments(receiver_type_for_args)
                let mut impl_assoc_index: usize = 0
                while impl_assoc_index < impl_item.assoc_names.length() {
                    let assoc_name: utf8 = impl_item.assoc_names⁅impl_assoc_index⁆
                    let mut assoc_raw: utf8 = ""
                    if impl_assoc_index < impl_item.assoc_types.length() {
                        assoc_raw = impl_item.assoc_types⁅impl_assoc_index⁆
                    }
                    let assoc_value: utf8 = valkyrie_substitute_type(assoc_raw, impl_owner_params, impl_receiver_args)
                    bound_assoc_params.push(assoc_name)
                    bound_assoc_args.push(assoc_value)
                    impl_assoc_index = impl_assoc_index + 1
                }
                let mut trait_symbol_cursor: i64 = valkan_name_table_find(self._symbol_index, method_name)
                while trait_symbol_cursor >= 0 {
                    let trait_symbol_index: usize = trait_symbol_cursor as usize
                    let symbol: ValkyrieFunctionSymbol = self._symbols⁅trait_symbol_index⁆
                    if symbol.name == method_name && symbol.param_types.length() == arity + 1 {
                        let owner_base: utf8 = valkyrie_method_owner_key(symbol.owner_type)
                        if owner_base == trait_base && self.symbol_visible_from(symbol, self._current_module) {
                            candidate_indices.push(trait_symbol_index as i32)
                        }
                    }
                    trait_symbol_cursor = self._symbol_next⁅trait_symbol_index⁆
                }
            }
            cursor = self._impl_next⁅cursor as usize⁆
        }
    }

    micro check_method_call(
        mut self,
        call_expr_id: i32,
        receiver_id: i32,
        method_name: utf8,
        argument_ids: [i32],
        span: ValkyrieSpan
    ) -> utf8 {
        self._prof_method_count = self._prof_method_count + 1
        return self.check_method_call_impl(call_expr_id, receiver_id, method_name, argument_ids, span)
    }

    micro check_method_call_impl(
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
        let mut hint_symbol_cursor: i64 = valkan_name_table_find(self._symbol_index, method_name)
        while hint_symbol_cursor >= 0 {
            let hint_symbol_index: usize = hint_symbol_cursor as usize
            let hint_symbol: ValkyrieFunctionSymbol = self._symbols⁅hint_symbol_index⁆
            if hint_symbol.name == method_name && hint_symbol.param_types.length() == argument_ids.length() + 1 {
                let hint_owner_base: utf8 = valkyrie_method_owner_key(hint_symbol.owner_type)
                if hint_owner_base.length() > 0 && hint_owner_base == hint_receiver_base
                    && self.symbol_visible_from(hint_symbol, self._current_module) {
                    hint_candidate_count = hint_candidate_count + 1
                    hint_candidate_index = hint_symbol_index as i32
                }
            }
            hint_symbol_cursor = self._symbol_next⁅hint_symbol_index⁆
        }
        let mut argument_types: ArrayList<utf8> = ArrayList::new(argument_ids.length())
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
            argument_types.push(arg_type)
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
                        if !self.types_compatible(flags_receiver, argument_types.get(1).unwrap(), argument_ids⁅0⁆) {
                            self.fail_at_with_arguments(
                                Typecheck,
                                "valkyrie.typecheck.flags_member_test_domain",
                                "",
                                [
                                    DiagnosticArgument { name: "flags", value: flags_receiver },
                                    DiagnosticArgument { name: "other", value: argument_types.get(1).unwrap() }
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
                        if !self.types_compatible(flags_receiver, argument_types.get(1).unwrap(), argument_ids⁅0⁆) {
                            self.fail_at_with_arguments(
                                Typecheck,
                                "valkyrie.typecheck.flags_member_test_domain",
                                "",
                                [
                                    DiagnosticArgument { name: "flags", value: flags_receiver },
                                    DiagnosticArgument { name: "other", value: argument_types.get(1).unwrap() }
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
                        if !self.types_compatible(flags_receiver, argument_types.get(1).unwrap(), argument_ids⁅0⁆) {
                            self.fail_at_with_arguments(
                                Typecheck,
                                "valkyrie.typecheck.flags_combine_domain",
                                "",
                                [
                                    DiagnosticArgument { name: "flags", value: flags_receiver },
                                    DiagnosticArgument { name: "other", value: argument_types.get(1).unwrap() }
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
                        if !self.types_compatible(flags_receiver, argument_types.get(1).unwrap(), argument_ids⁅0⁆) {
                            self.fail_at_with_arguments(
                                Typecheck,
                                "valkyrie.typecheck.flags_combine_domain",
                                "",
                                [
                                    DiagnosticArgument { name: "flags", value: flags_receiver },
                                    DiagnosticArgument { name: "other", value: argument_types.get(1).unwrap() }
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
                && self.types_compatible(array_element_type, argument_types.get(1).unwrap(), argument_ids⁅0⁆) {
                self._call_symbols⁅call_expr_id as usize⁆ = "__builtin.array_push"
                if call_expr_id >= 0 && call_expr_id < self._method_receivers.length() as i32 {
                    self._method_receivers⁅call_expr_id as usize⁆ = receiver_id
                }
                self.set_expr_type(call_expr_id, trimmed_receiver)
                return trimmed_receiver
            }
            if method_name == "concat" && argument_ids.length() == 1
                && self.types_compatible(trimmed_receiver, argument_types.get(1).unwrap(), argument_ids⁅0⁆) {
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
                call_expr_id, "__closure." ++ method_name, field_function_type, argument_ids, argument_types.to_array())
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
        let raw_receiver_base: utf8 = valkyrie_method_owner_key(
            valkyrie_normalize_optional(valkyrie_unwrap_reference(receiver_type)))
        let mut receiver_base: utf8 = valkyrie_method_owner_key(resolved_receiver)
        let mut receiver_args: [utf8] = valkyrie_type_arguments(unwrapped_receiver)
        if valkyrie_type_is_array_sugar(resolved_receiver) {
            receiver_base = "Array"
            receiver_args = [valkyrie_trim_type_text(resolved_receiver.slice(1, resolved_receiver.length() - 2))]
        }
        let mut candidate_indices: ArrayList<i32> = ArrayList::new(4)
        let mut method_chain: i64 = self.method_candidates_head(receiver_base, method_name)
        while method_chain >= 0 {
            let symbol_index: usize = self._method_entries⁅method_chain as usize⁆ as usize
            let symbol: ValkyrieFunctionSymbol = self._symbols⁅symbol_index⁆
            if symbol.name == method_name && symbol.param_types.length() == argument_ids.length() + 1 {
                if self.symbol_visible_from(symbol, self._current_module) {
                    candidate_indices.push(symbol_index as i32)
                }
            }
            method_chain = self._method_next⁅method_chain as usize⁆
        }
        if raw_receiver_base != receiver_base {
            let mut raw_chain: i64 = self.method_candidates_head(raw_receiver_base, method_name)
            while raw_chain >= 0 {
                let symbol_index: usize = self._method_entries⁅raw_chain as usize⁆ as usize
                let symbol: ValkyrieFunctionSymbol = self._symbols⁅symbol_index⁆
                if symbol.name == method_name && symbol.param_types.length() == argument_ids.length() + 1 {
                    if self.symbol_visible_from(symbol, self._current_module) {
                        candidate_indices.push(symbol_index as i32)
                    }
                }
                raw_chain = self._method_next⁅raw_chain as usize⁆
            }
        }
        let mut bound_assoc_params: ArrayList<utf8> = ArrayList::new(4)
        let mut bound_assoc_args: ArrayList<utf8> = ArrayList::new(4)
        if candidate_indices.length() == 0 {
            let mut free_symbol_cursor: i64 = self.method_candidates_head("", method_name)
            while free_symbol_cursor >= 0 {
                let free_symbol_index: usize = self._method_entries⁅free_symbol_cursor as usize⁆ as usize
                let symbol: ValkyrieFunctionSymbol = self._symbols⁅free_symbol_index⁆
                if symbol.name == method_name && symbol.param_types.length() == argument_ids.length() + 1
                    && symbol.owner_type.length() == 0 && symbol.has_self
                    && symbol.param_names.length() > 0 && symbol.param_names⁅0⁆ == "self"
                    && self.symbol_visible_from(symbol, self._current_module) {
                    candidate_indices.push(free_symbol_index as i32)
                }
                free_symbol_cursor = self._method_next⁅free_symbol_cursor as usize⁆
            }
        }
        if candidate_indices.length() == 0 {
            self.collect_impl_candidates_for_owner(
                receiver_base,
                method_name,
                argument_ids.length(),
                unwrapped_receiver,
                candidate_indices,
                bound_assoc_params,
                bound_assoc_args)
            if raw_receiver_base != receiver_base {
                self.collect_impl_candidates_for_owner(
                    raw_receiver_base,
                    method_name,
                    argument_ids.length(),
                    unwrapped_receiver,
                    candidate_indices,
                    bound_assoc_params,
                    bound_assoc_args)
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
                        let mut trait_texts: ArrayList<utf8> = ArrayList::new(2)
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
                                    trait_texts.push(segment)
                                }
                                trait_start = trait_scan + 1
                            }
                            trait_scan = trait_scan + 1
                        }
                        let mut trait_text_index: usize = 0
                        while trait_text_index < trait_texts.length() {
                            let trait_text: utf8 = trait_texts.get((trait_text_index + 1) as isize).unwrap()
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
                                        bound_assoc_params.push(assoc_name)
                                        bound_assoc_args.push(assoc_value)
                                    }
                                }
                                trait_arg_index = trait_arg_index + 1
                            }
                            let mut bound_symbol_cursor: i64 = self.method_candidates_head(trait_base, method_name)
                            while bound_symbol_cursor >= 0 {
                                let bound_symbol_index: usize = self._method_entries⁅bound_symbol_cursor as usize⁆ as usize
                                let symbol: ValkyrieFunctionSymbol = self._symbols⁅bound_symbol_index⁆
                                if symbol.name == method_name && symbol.param_types.length() == argument_ids.length() + 1 {
                                    if self.symbol_visible_from(symbol, self._current_module) {
                                        candidate_indices.push(bound_symbol_index as i32)
                                    }
                                }
                                bound_symbol_cursor = self._method_next⁅bound_symbol_cursor as usize⁆
                            }
                            trait_text_index = trait_text_index + 1
                        }
                    }
                    bound_index = bound_index + 1
                }
            }
        }
        if candidate_indices.length() == 0 && valkan_string_list_contains(self._current_type_parameters, receiver_type) {
            let mut trait_symbol_cursor: i64 = valkan_name_table_find(self._symbol_index, method_name)
            while trait_symbol_cursor >= 0 {
                let trait_symbol_index: usize = trait_symbol_cursor as usize
                let symbol: ValkyrieFunctionSymbol = self._symbols⁅trait_symbol_index⁆
                if symbol.name == method_name && symbol.param_types.length() == argument_ids.length() + 1
                    && self.symbol_visible_from(symbol, self._current_module) {
                    let owner_base: utf8 = valkyrie_method_owner_key(symbol.owner_type)
                    if owner_base.length() > 0 && self.trait_type_exists(owner_base)
                        && self.type_scope_allowed(symbol.namespace_name, owner_base, symbol.module_index) {
                        candidate_indices.push(trait_symbol_index as i32)
                    }
                }
                trait_symbol_cursor = self._symbol_next⁅trait_symbol_index⁆
            }
        }
        if candidate_indices.length() == 0 {
            self.fail_at_with_arguments(
                Typecheck,
                "valkyrie.typecheck.unresolved_method",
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
        let mut full_ids: ArrayList<i32> = ArrayList::new(argument_ids.length() + 1)
        full_ids.push(receiver_id)
        let mut full_types: ArrayList<utf8> = ArrayList::new(argument_ids.length() + 1)
        full_types.push(receiver_type)
        index = 0
        while index < argument_ids.length() {
            full_ids.push(argument_ids⁅index⁆)
            full_types.push(argument_types.get((index + 1) as isize).unwrap())
            index = index + 1
        }
        let full_ids_array: [i32] = full_ids.to_array()
        let full_types_array: [utf8] = full_types.to_array()
        let mut selected: i32 = -1
        let mut selected_match: ValkyrieCandidateMatch = ValkyrieCandidateMatch { ok: false, return_type: "", expected_types: [], coerced: false }
        let mut candidate_pos: usize = 0
        while candidate_pos < candidate_indices.length() {
            let candidate: ValkyrieFunctionSymbol = self._symbols⁅candidate_indices.get((candidate_pos + 1) as isize).unwrap() as usize⁆
            let mut simple_self: bool = false
            let mut simple_param_index: usize = 1
            while simple_param_index < candidate.param_types.length() {
                if valkyrie_type_mentions_self(candidate.param_types⁅simple_param_index⁆) {
                    simple_self = true
                }
                simple_param_index = simple_param_index + 1
            }
            if !valkyrie_type_has_generic_args(candidate.owner_type)
                && candidate.type_parameters.length() == 0
                && bound_assoc_params.length() == 0
                && bound_assoc_args.length() == 0
                && !valkyrie_type_mentions_self(candidate.return_type)
                && !simple_self {
                let mut adjusted_simple: ValkyrieFunctionSymbol = candidate
                if candidate.param_types.length() > 0 && candidate.param_types⁅0⁆ != receiver_type {
                    let mut simple_params: ArrayList<utf8> = ArrayList::new(candidate.param_types.length())
                    simple_params.push(receiver_type)
                    let mut copy_index: usize = 1
                    while copy_index < candidate.param_types.length() {
                        simple_params.push(candidate.param_types⁅copy_index⁆)
                        copy_index = copy_index + 1
                    }
                    adjusted_simple.param_types = simple_params.to_array()
                }
                let simple_outcome: ValkyrieCandidateMatch = self.match_candidate(adjusted_simple, full_ids_array, full_types_array)
                if simple_outcome.ok {
                    if selected < 0 {
                        selected = candidate_indices.get((candidate_pos + 1) as isize).unwrap()
                        selected_match = simple_outcome
                    }
                    else if simple_outcome.coerced == selected_match.coerced {
                        self.fail_at_with_arguments(
                            Typecheck,
                            "valkyrie.typecheck.ambiguous_method",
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
                    else if !simple_outcome.coerced {
                        selected = candidate_indices.get((candidate_pos + 1) as isize).unwrap()
                        selected_match = simple_outcome
                    }
                }
                candidate_pos = candidate_pos + 1
                continue
            }
            let owner_params: [utf8] = valkyrie_owner_type_parameters(candidate.owner_type)
            let mut method_type_params: ArrayList<utf8> = ArrayList::new(candidate.type_parameters.length())
            let mut method_tp_index: usize = 0
            while method_tp_index < candidate.type_parameters.length() {
                if valkan_string_list_index(owner_params, candidate.type_parameters⁅method_tp_index⁆) < 0 {
                    method_type_params.push(candidate.type_parameters⁅method_tp_index⁆)
                }
                method_tp_index = method_tp_index + 1
            }
            let mut loop_params: ArrayList<utf8> = ArrayList::new(owner_params.length() + 2)
            loop_params.push("Self")
            let mut loop_args: ArrayList<utf8> = ArrayList::new(owner_params.length() + 2)
            loop_args.push(unwrapped_receiver)
            let mut owner_index: usize = 0
            while owner_index < owner_params.length() {
                loop_params.push(owner_params⁅owner_index⁆)
                owner_index = owner_index + 1
            }
            owner_index = 0
            while owner_index < owner_params.length() && owner_index < receiver_args.length() {
                loop_args.push(receiver_args⁅owner_index⁆)
                owner_index = owner_index + 1
            }
            let mut assoc_index: usize = 0
            while assoc_index < bound_assoc_params.length() {
                loop_params.push(bound_assoc_params.get((assoc_index + 1) as isize).unwrap())
                loop_args.push(bound_assoc_args.get((assoc_index + 1) as isize).unwrap())
                assoc_index = assoc_index + 1
            }
            let bound_map: ValkyrieBoundMap = self.candidate_bound_assoc(candidate, full_ids_array, full_types_array)
            let mut bound_map_index: usize = 0
            while bound_map_index < bound_map.params.length() {
                loop_params.push(bound_map.params⁅bound_map_index⁆)
                loop_args.push(bound_map.args⁅bound_map_index⁆)
                bound_map_index = bound_map_index + 1
            }
            let loop_params_array: [utf8] = loop_params.to_array()
            let loop_args_array: [utf8] = loop_args.to_array()
            let mut adjusted_params: ArrayList<utf8> = ArrayList::new(candidate.param_types.length())
            let mut param_index: usize = 0
            while param_index < candidate.param_types.length() {
                if param_index == 0 {
                    adjusted_params.push(receiver_type)
                }
                else {
                    adjusted_params.push(
                        valkyrie_substitute_type(candidate.param_types⁅param_index⁆, loop_params_array, loop_args_array))
                }
                param_index = param_index + 1
            }
            let adjusted: ValkyrieFunctionSymbol = ValkyrieFunctionSymbol {
                declaration_id: candidate.declaration_id,
                symbol: candidate.symbol,
                package_name: candidate.package_name,
                namespace_name: candidate.namespace_name,
                owner_type: candidate.owner_type,
                name: candidate.name,
                module_index: candidate.module_index,
                function_index: candidate.function_index,
                param_names: candidate.param_names,
                param_types: adjusted_params.to_array(),
                return_type: valkyrie_substitute_type(candidate.return_type, loop_params_array, loop_args_array),
                type_parameters: method_type_params.to_array(),
                is_private: candidate.is_private,
                is_exported: candidate.is_exported,
                has_self: candidate.has_self
            }
            let outcome: ValkyrieCandidateMatch = self.match_candidate(adjusted, full_ids_array, full_types_array)
            if outcome.ok {
                if selected < 0 {
                    selected = candidate_indices.get((candidate_pos + 1) as isize).unwrap()
                    selected_match = outcome
                }
                else if outcome.coerced == selected_match.coerced {
                    self.fail_at_with_arguments(
                        Typecheck,
                        "valkyrie.typecheck.ambiguous_method",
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
                    selected = candidate_indices.get((candidate_pos + 1) as isize).unwrap()
                    selected_match = outcome
                }
            }
            candidate_pos = candidate_pos + 1
        }
        if selected < 0 {
            self.fail_at_with_arguments(
                Typecheck,
                "valkyrie.typecheck.method_call_args",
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
        let mut chosen: ValkyrieFunctionSymbol = self._symbols⁅selected as usize⁆
        let dispatched: i32 = self.dispatch_trait_method(chosen, unwrapped_receiver)
        if dispatched >= 0 {
            chosen = self._symbols⁅dispatched as usize⁆
        }
        let mut method_target: utf8 = self.resolve_target_symbol(chosen)
        let specialized_method: utf8 = self.specialize_method_target(chosen, unwrapped_receiver)
        if specialized_method.length() > 0 {
            method_target = specialized_method
        }
        self._call_symbols⁅call_expr_id as usize⁆ = method_target
        self._call_declarations⁅call_expr_id as usize⁆ = self.valkan_declaration_of_symbol(method_target)
        if call_expr_id >= 0 && call_expr_id < self._method_receivers.length() as i32 {
            self._method_receivers⁅call_expr_id as usize⁆ = receiver_id
        }
        index = 0
        while index < argument_ids.length() {
            let expected: utf8 = selected_match.expected_types⁅index + 1⁆
            if valkyrie_is_numeric_type(expected) && valkyrie_type_is_default_integer(argument_types.get((index + 1) as isize).unwrap()) && self.ast_expr_is_unsuffixed_integer(argument_ids⁅index⁆) {
                self.set_expr_type(argument_ids⁅index⁆, expected)
            }
            index = index + 1
        }
        let return_type: utf8 = selected_match.return_type
        self.set_expr_type(call_expr_id, return_type)
        return return_type
    }

    # 泛型约束选中的 trait 方法槽在具体接收者上派发到对应 impl 方法；
    # 无具体实现时保持 trait 方法槽，由后续结构化失败处理。
    micro dispatch_trait_method(self, chosen: ValkyrieFunctionSymbol, receiver_type: utf8) -> i32 {
        let trait_base: utf8 = valkyrie_method_owner_key(chosen.owner_type)
        if trait_base.length() == 0 || !self.trait_type_exists(trait_base) {
            return -1
        }
        let receiver_base: utf8 = valkyrie_method_owner_key(valkyrie_unwrap_reference(receiver_type))
        if receiver_base.length() == 0 || receiver_base == trait_base {
            return -1
        }
        let mut impl_cursor: i64 = valkan_name_table_find(self._impl_owner_index, receiver_base)
        while impl_cursor >= 0 {
            let entry: ValkyrieTraitImplIndexEntry = self._impl_entries⁅impl_cursor as usize⁆
            let module: ValkyrieModule = self._modules⁅entry.module_index⁆
            let impl_item: ValkyrieTraitImpl = module.trait_impls⁅entry.impl_index⁆
            let impl_trait: utf8 = valkyrie_type_last_segment(valkyrie_type_base(impl_item.trait_name))
            if impl_trait == trait_base
                && valkyrie_method_owner_key(impl_item.owner_type) == receiver_base {
                let mut symbol_cursor: i64 = valkan_name_table_find(self._symbol_index, chosen.name)
                while symbol_cursor >= 0 {
                    let symbol_index: usize = symbol_cursor as usize
                    let candidate: ValkyrieFunctionSymbol = self._symbols⁅symbol_index⁆
                    if candidate.module_index == entry.module_index
                        && candidate.name == chosen.name
                        && candidate.param_types.length() == chosen.param_types.length()
                        && valkyrie_method_owner_key(candidate.owner_type) == receiver_base {
                        return symbol_index as i32
                    }
                    symbol_cursor = self._symbol_next⁅symbol_index⁆
                }
            }
            impl_cursor = self._impl_next⁅impl_cursor as usize⁆
        }
        return -1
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
        let normalized: utf8 = valkyrie_normalize_separators(effective_prefix)
        let prefix_last: utf8 = valkyrie_type_last_segment(valkyrie_type_base(normalized))
        if self.flags_type_exists(prefix_last) && call_name == "from_bits" && argument_ids.length() == 1 {
            if !valkyrie_is_integer_type(argument_types⁅0⁆) {
                self.fail_at_with_arguments(
                    Typecheck,
                    "valkyrie.typecheck.flags_bits_source",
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
                                "valkyrie.typecheck.flags_bits_out_of_range",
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
        let mut candidate_indices: ArrayList<i32> = ArrayList::new(4)
        let mut symbol_cursor: i64 = valkan_name_table_find(self._symbol_index, call_name)
        while symbol_cursor >= 0 {
            let symbol_index: usize = symbol_cursor as usize
            let symbol: ValkyrieFunctionSymbol = self._symbols⁅symbol_index⁆
            if symbol.name == call_name && symbol.param_types.length() == argument_ids.length() {
                let owner_base: utf8 = valkyrie_method_owner_key(symbol.owner_type)
                let prefix_owner: utf8 = valkyrie_method_owner_key(normalized)
                if owner_base.length() > 0 && owner_base == prefix_owner && self.symbol_visible_from(symbol, self._current_module) {
                    candidate_indices.push(symbol_index as i32)
                }
            }
            symbol_cursor = self._symbol_next⁅symbol_index⁆
        }
        let mut bound_assoc_params: ArrayList<utf8> = ArrayList::new(4)
        let mut bound_assoc_args: ArrayList<utf8> = ArrayList::new(4)
        if candidate_indices.length() == 0 && valkan_string_list_contains(self._current_type_parameters, effective_prefix) {
            let function_count: i32 = self._modules⁅self._current_module⁆.functions.length() as i32
            if self._current_function < function_count as usize {
                let fn_decl: ValkyrieFunction = self._modules⁅self._current_module⁆.functions⁅self._current_function⁆
                let mut bound_index: usize = 0
                while bound_index < fn_decl.bounds.length() {
                    let bound: ValkyrieTypeBound = fn_decl.bounds⁅bound_index⁆
                    if bound.parameter == effective_prefix {
                        let mut trait_texts: ArrayList<utf8> = ArrayList::new(2)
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
                                    trait_texts.push(segment)
                                }
                                trait_start = trait_scan + 1
                            }
                            trait_scan = trait_scan + 1
                        }
                        let mut trait_text_index: usize = 0
                        while trait_text_index < trait_texts.length() {
                            let trait_text: utf8 = trait_texts.get((trait_text_index + 1) as isize).unwrap()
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
                                        bound_assoc_params.push(assoc_name)
                                        bound_assoc_args.push(assoc_value)
                                    }
                                }
                                trait_arg_index = trait_arg_index + 1
                            }
                            let mut bound_symbol_cursor: i64 = valkan_name_table_find(self._symbol_index, call_name)
                            while bound_symbol_cursor >= 0 {
                                let bound_symbol_index: usize = bound_symbol_cursor as usize
                                let symbol: ValkyrieFunctionSymbol = self._symbols⁅bound_symbol_index⁆
                                if symbol.name == call_name && symbol.param_types.length() == argument_ids.length() {
                                    let owner_base: utf8 = valkyrie_method_owner_key(symbol.owner_type)
                                    if owner_base == trait_base && self.symbol_visible_from(symbol, self._current_module) {
                                        candidate_indices.push(bound_symbol_index as i32)
                                    }
                                }
                                bound_symbol_cursor = self._symbol_next⁅bound_symbol_index⁆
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
            let candidate: ValkyrieFunctionSymbol = self._symbols⁅candidate_indices.get((candidate_pos + 1) as isize).unwrap() as usize⁆
            let outcome: ValkyrieCandidateMatch = self.match_candidate(candidate, argument_ids, argument_types)
            if outcome.ok {
                if selected < 0 {
                    selected = candidate_indices.get((candidate_pos + 1) as isize).unwrap()
                    selected_match = outcome
                }
                else if outcome.coerced == selected_match.coerced {
                    self.fail_at_with_arguments(
                        Typecheck,
                        "valkyrie.typecheck.ambiguous_associated_call",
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
                    selected = candidate_indices.get((candidate_pos + 1) as isize).unwrap()
                    selected_match = outcome
                }
            }
            candidate_pos = candidate_pos + 1
        }
        if selected < 0 {
            self.fail_at_with_arguments(
                Typecheck,
                "valkyrie.typecheck.associated_call_args",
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
        self._call_declarations⁅call_expr_id as usize⁆ = chosen.declaration_id
        let owner_params: [utf8] = valkyrie_owner_type_parameters(chosen.owner_type)
        let owner_args: [utf8] = valkyrie_type_arguments(effective_prefix)
        let mut combined_params: ArrayList<utf8> = ArrayList::new(owner_params.length() + bound_assoc_params.length() + 1)
        combined_params.push("Self")
        let mut combined_args: ArrayList<utf8> = ArrayList::new(owner_params.length() + bound_assoc_params.length() + 1)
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
        let mut assoc_index: usize = 0
        while assoc_index < bound_assoc_params.length() {
            combined_params.push(bound_assoc_params.get((assoc_index + 1) as isize).unwrap())
            combined_args.push(bound_assoc_args.get((assoc_index + 1) as isize).unwrap())
            assoc_index = assoc_index + 1
        }
        let return_type: utf8 = valkyrie_substitute_type(selected_match.return_type, combined_params.to_array(), combined_args.to_array())
        self.set_expr_type(call_expr_id, return_type)
        return return_type
    }

}
