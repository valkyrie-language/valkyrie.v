namespace nyar.language.valkyrie;

using nyar.language.valkyrie;

using std.collection::{ArrayList};
using std.io;
using std.data.text.valkyrie;
using nyar.language.valkyrie.hir;

imply ValkyrieAnalyzer {
    micro check_statement(mut self, stmt_id: i32) -> unit {
        let module: ValkyrieModule = self._modules⁅self._current_module⁆
        if stmt_id < 0 || stmt_id as usize >= module.statements.length() {
            self.fail_at_with_arguments(
                Typecheck,
                "valkyrie.typecheck.statement",
                "",
                [],
                self._current_module,
                ValkyrieSpan { start: 0, stop: 0 }
            )
            return
        }
        let stmt: ValkyrieStatement = module.statements⁅stmt_id as usize⁆
        match stmt.kind {
            case Let { is_mutable, name, ty, has_type, has_init, init }:
                let mut declared: utf8 = valkyrie_trim_type_text(ty)
                if valkyrie_type_is_self(declared) && self._current_owner_type.length() > 0 {
                    declared = self._current_owner_type
                }
                if has_type {
                    declared = valkyrie_type_canonical(declared)
                    if !self.type_is_known(declared) {
                        self.fail_at_with_arguments(
                            Typecheck,
                            "valkyrie.typecheck.unknown_type",
                            "",
                            [DiagnosticArgument { name: "type", value: declared }],
                            self._current_module,
                            stmt.span
                        )
                        return
                    }
                }
                let mut init_type: utf8 = "unit"
                if has_init && init >= 0 {
                    if has_type {
                        self._expected_type_hint = declared
                    }
                    init_type = self.check_expr(init)
                    self.clear_expected_type_hint()
                    if self._failed {
                        return
                    }
                }
                if !has_type {
                    declared = init_type
                }
                else if has_init {
                    let compatible: bool = self.types_compatible(declared, init_type, init)
                    if !compatible {
                        self.fail_at_with_arguments(
                            Typecheck,
                            "valkyrie.typecheck.initialization_mismatch",
                            "",
                            [
                                DiagnosticArgument { name: "expected", value: declared },
                                DiagnosticArgument { name: "actual", value: init_type }
                            ],
                            self._current_module,
                            stmt.span
                        )
                        return
                    }
                    if self.type_is_numeric_identity(declared) && valkyrie_type_is_default_integer(init_type) && self.ast_expr_is_unsuffixed_integer(init) {
                        self.set_expr_type(init, declared)
                    }
                    if self.type_is_array_sugar_identity(declared) && valkyrie_type_is_empty_array(init_type) {
                        self.set_expr_type(init, declared)
                    }
                }
                self._current_locals.push(ValkyrieLocal {
                    name: name,
                    ty: declared,
                    is_mutable: is_mutable
                })
            case Assign { target, op, value }:
                let target_type: utf8 = self.check_lvalue_type(target)
                if self._failed {
                    return
                }
                self._expected_type_hint = target_type
                let value_type: utf8 = self.check_expr(value)
                self.clear_expected_type_hint()
                if self._failed {
                    return
                }
                if valkyrie_assign_operator_is_plain(op) {
                    if !self.types_compatible(target_type, value_type, value) {
                        self.fail_at_with_arguments(
                            Typecheck,
                            "valkyrie.typecheck.assignment_mismatch",
                            "",
                            [
                                DiagnosticArgument { name: "expected", value: target_type },
                                DiagnosticArgument { name: "actual", value: value_type }
                            ],
                            self._current_module,
                            stmt.span
                        )
                        return
                    }
                    if self.type_is_numeric_identity(target_type) && valkyrie_type_is_default_integer(value_type) && self.ast_expr_is_unsuffixed_integer(value) {
                        self.set_expr_type(value, target_type)
                    }
                    if self.type_is_array_sugar_identity(target_type) && valkyrie_type_is_empty_array(value_type) {
                        self.set_expr_type(value, target_type)
                    }
                }
                else {
                    if !self.type_is_numeric_identity(target_type) {
                        self.fail_at_with_arguments(
                            Typecheck,
                            "valkyrie.typecheck.compound_assignment_numeric_target",
                            "",
                            [DiagnosticArgument { name: "target", value: target_type }],
                            self._current_module,
                            stmt.span
                        )
                        return
                    }
                    if !self.types_compatible(target_type, value_type, value) {
                        self.fail_at_with_arguments(
                            Typecheck,
                            "valkyrie.typecheck.compound_assignment_mismatch",
                            "",
                            [
                                DiagnosticArgument { name: "expected", value: target_type },
                                DiagnosticArgument { name: "actual", value: value_type }
                            ],
                            self._current_module,
                            stmt.span
                        )
                        return
                    }
                }
            case Expr { expr }:
                let ignored: utf8 = self.check_expr(expr)
            case Return { has_value, value }:
                if has_value {
                    self._expected_type_hint = self._current_return_type
                    let value_type: utf8 = self.check_expr(value)
                    self.clear_expected_type_hint()
                    if self._failed {
                        return
                    }
                    if self.type_is_unit_identity(self._current_return_type) {
                        if !self.type_is_unit_identity(value_type) {
                            self.fail_at_with_arguments(
                                Typecheck,
                                "valkyrie.typecheck.return_value_in_unit",
                                "",
                                [DiagnosticArgument { name: "actual", value: value_type }],
                                self._current_module,
                                stmt.span
                            )
                            return
                        }
                        self._current_has_return = true
                        return
                    }
                    if !self.types_compatible(self._current_return_type, value_type, value) {
                        self.fail_at_with_arguments(
                            Typecheck,
                            "valkyrie.typecheck.return_mismatch",
                            "",
                            [
                                DiagnosticArgument { name: "expected", value: self._current_return_type },
                                DiagnosticArgument { name: "actual", value: value_type }
                            ],
                            self._current_module,
                            stmt.span
                        )
                        return
                    }
                    if self.type_is_numeric_identity(self._current_return_type) && valkyrie_type_is_default_integer(value_type) && self.ast_expr_is_unsuffixed_integer(value) {
                        self.set_expr_type(value, self._current_return_type)
                    }
                    if self.type_is_array_sugar_identity(self._current_return_type) && valkyrie_type_is_empty_array(value_type) {
                        self.set_expr_type(value, self._current_return_type)
                    }
                    self._current_has_return = true
                }
                else {
                    if !self.type_is_unit_identity(self._current_return_type) {
                        self.fail_at_with_arguments(
                            Typecheck,
                            "valkyrie.typecheck.return_missing",
                            "",
                            [DiagnosticArgument { name: "expected", value: self._current_return_type }],
                            self._current_module,
                            stmt.span
                        )
                        return
                    }
                    self._current_has_return = true
                }
            case If { condition, then_block, has_else, else_block }:
                let condition_type: utf8 = self.check_expr(condition)
                if self._failed {
                    return
                }
                if !self.type_is_bool_identity(condition_type) {
                    self.fail_at_with_arguments(
                        Typecheck,
                        "valkyrie.typecheck.if_condition",
                        "",
                        [DiagnosticArgument { name: "actual", value: condition_type }],
                        self._current_module,
                        stmt.span
                    )
                    return
                }
                let ignored_then: utf8 = self.check_block(then_block, "")
                if self._failed {
                    return
                }
                if has_else && else_block >= 0 {
                    let ignored_else: utf8 = self.check_block(else_block, "")
                }
            case While { condition, body }:
                let condition_type: utf8 = self.check_expr(condition)
                if self._failed {
                    return
                }
                if !self.type_is_bool_identity(condition_type) {
                    self.fail_at_with_arguments(
                        Typecheck,
                        "valkyrie.typecheck.while_condition",
                        "",
                        [DiagnosticArgument { name: "actual", value: condition_type }],
                        self._current_module,
                        stmt.span
                    )
                    return
                }
                self._current_loop_depth = self._current_loop_depth + 1
                let ignored_body: utf8 = self.check_block(body, "")
                self._current_loop_depth = self._current_loop_depth - 1
            case LoopIn { name, iterable, body }:
                let iterable_type: utf8 = self.check_expr(iterable)
                if self._failed {
                    return
                }
                let element_type: utf8 = self.iterable_element_type(iterable, iterable_type)
                let saved_locals: [ValkyrieLocal] = self._current_locals.to_array()
                self._current_locals.push(ValkyrieLocal {
                    name: name,
                    ty: element_type,
                    is_mutable: false
                })
                self._current_loop_depth = self._current_loop_depth + 1
                let ignored_loop_body: utf8 = self.check_block(body, "")
                self._current_loop_depth = self._current_loop_depth - 1
                self.restore_locals(saved_locals)
            case Break:
                if self._current_loop_depth <= 0 {
                    self.fail_at_with_arguments(
                        Typecheck,
                        "valkyrie.typecheck.break",
                        "",
                        [],
                        self._current_module,
                        stmt.span
                    )
                }
            case Continue:
                if self._current_loop_depth <= 0 {
                    self.fail_at_with_arguments(
                        Typecheck,
                        "valkyrie.typecheck.continue",
                        "",
                        [],
                        self._current_module,
                        stmt.span
                    )
                }
            case NestedFunction { function_index }:
                ()
        }
    }

    micro check_lvalue_type(mut self, target_id: i32) -> utf8 {
        let module: ValkyrieModule = self._modules⁅self._current_module⁆
        if target_id < 0 || target_id as usize >= module.expressions.length() {
            self.fail_at_with_arguments(
                Typecheck,
                "valkyrie.typecheck.invalid_assignment_target",
                "",
                [],
                self._current_module,
                ValkyrieSpan { start: 0, stop: 0 }
            )
            return ""
        }
        let expr: ValkyrieExpression = module.expressions⁅target_id as usize⁆
        match expr.kind {
            case Name { path }:
                let local_index: i32 = self.find_local(path)
                if local_index < 0 {
                    self.fail_at_with_arguments(
                        Typecheck,
                        "valkyrie.typecheck.undefined_local",
                        "",
                        [DiagnosticArgument { name: "name", value: path }],
                        self._current_module,
                        expr.span
                    )
                    return ""
                }
                let local: ValkyrieLocal = self._current_locals.get((local_index as usize + 1) as isize).unwrap()
                if !local.is_mutable {
                    self.fail_at_with_arguments(
                        Typecheck,
                        "valkyrie.typecheck.immutable",
                        "",
                        [DiagnosticArgument { name: "name", value: path }],
                        self._current_module,
                        expr.span
                    )
                    return ""
                }
                self.set_expr_type(target_id, local.ty)
                return local.ty
            case Field { object, field }:
                return self.check_expr(target_id)
            case Deref { value, mutable }:
                return self.check_expr(target_id)
            case Index { object, index, cardinal }:
                let object_type: utf8 = self.check_expr(object)
                if self._failed {
                    return ""
                }
                let index_type: utf8 = self.check_expr(index)
                if self._failed {
                    return ""
                }
                let mut element_type: utf8 = self.index_result_type(object_type)
                if element_type.length() > 0 {
                    if !self.type_is_integer_identity(index_type) {
                        self.fail_at_with_arguments(
                            Typecheck,
                            "valkyrie.typecheck.index_not_integer",
                            "",
                            [DiagnosticArgument { name: "actual", value: index_type }],
                            self._current_module,
                            expr.span
                        )
                        return ""
                    }
                }
                else {
                    element_type = self.index_set_operator_type(object_type, cardinal, expr.span)
                    if self._failed {
                        return ""
                    }
                }
                if element_type.length() == 0 {
                    self.fail_at_with_arguments(
                        Typecheck,
                        "valkyrie.typecheck.index_not_indexable",
                        "",
                        [DiagnosticArgument { name: "type", value: object_type }],
                        self._current_module,
                        expr.span
                    )
                    return ""
                }
                self.set_expr_type(target_id, element_type)
                return element_type
            else:
                self.fail_at_with_arguments(
                    Typecheck,
                    "valkyrie.typecheck.assignment_target_not_lvalue",
                    "",
                    [],
                    self._current_module,
                    expr.span
                )
                return ""
        }
    }

    micro types_compatible(mut self, expected: utf8, actual: utf8, expr_id: i32) -> bool {
        self._prof_types_count = self._prof_types_count + 1
        return self.types_compatible_impl(expected, actual, expr_id)
    }

    # ── 标准库类型的声明身份 ─────────────────────────────────
    # 只有解析到指定标准命名空间声明的类型名，才获得 Option / 数组容器的特殊类型规则。
    # 其他包或本文件中的同名类型不能仅凭短名相同取得这些待遇。

    micro type_namespace_resolves_to(self, type_name: utf8, expected_namespace: utf8) -> bool {
        let normalized: utf8 = valkyrie_normalize_separators(valkyrie_trim_type_text(type_name))
        let base_text: utf8 = valkyrie_type_base_without_whitespace(normalized)
        let base: utf8 = valkyrie_type_last_segment(base_text)
        if base.length() == 0 {
            return false
        }
        let mut cursor: i64 = self._type_index.lookup(base)
        let mut expected_visible: bool = false
        let mut other_visible: bool = false
        while cursor >= 0 {
            let entry: ValkyrieTypeIndexEntry = self._type_entries⁅cursor as usize⁆
            if entry.name == base && self.type_declaration_matches_key(type_name, entry.module_index, entry.name) {
                let entry_namespace: utf8 = valkyrie_normalize_separators(self.module_namespace(entry.module_index))
                let is_expected: bool = valkyrie_namespace_path_equal(entry_namespace, expected_namespace)
                if self.same_file_scope(entry.module_index, self._current_module) {
                    # 本文件声明遮蔽导入的标准类型。
                    return is_expected
                }
                if is_expected {
                    expected_visible = true
                }
                else {
                    other_visible = true
                }
            }
            cursor = self._type_next⁅cursor as usize⁆
        }
        return expected_visible && !other_visible
    }

    micro type_is_std_option(self, type_name: utf8) -> bool {
        if !valkyrie_type_is_option(type_name) {
            return false
        }
        return self.type_namespace_resolves_to(type_name, "std.types")
    }

    micro type_is_std_array_container(self, type_name: utf8) -> bool {
        if !valkyrie_type_is_array_container(type_name) {
            return false
        }
        return self.type_namespace_resolves_to(type_name, "std.collection")
    }

    # 文本类型的编码身份：内建文本拼写与标准文本声明的规范限定名共用同一编码，
    # 其他同名用户类型不因短名取得文本待遇（01 §5.4）。
    micro type_text_encoding(self, type_name: utf8) -> utf8 {
        # 别名先按声明可见性解析到最终类型，再按唯一编码身份判定；同名用户别名不因短名取得文本待遇。
        let mut resolved: utf8 = type_name
        let mut alias_guard: i32 = 0
        while alias_guard < 8 {
            let alias_target: utf8 = self.valkyrie_alias_target(resolved)
            if alias_target.length() == 0 {
                break
            }
            resolved = alias_target
            alias_guard = alias_guard + 1
        }
        if resolved == "utf8" || resolved == "string" {
            return "utf8"
        }
        if resolved == "utf16" {
            return "utf16"
        }
        if !resolved.ends_with("Utf8Text") && !resolved.ends_with("Utf16Text") {
            return ""
        }
        let key: utf8 = self.type_declaration_key(resolved)
        return valkyrie_text_encoding_for_key(key)
    }

    # 类型名的声明身份键：限定名取规范化路径；未限定名解析到当前作用域可见声明的命名空间。
    # 不同命名空间的同名声明得到不同键；内建类型与泛型参数不进索引，按自身短名返回；无法解析时为空串。
    # 期望类型文本是否指向该命名空间中的这份声明：限定名按完整路径，未限定名按当前作用域唯一解析。
    micro type_declaration_matches_key(self, type_name: utf8, module_index: usize, decl_name: utf8) -> bool {
        let expected_key: utf8 = self.type_declaration_key(type_name)
        if expected_key.length() == 0 {
            return false
        }
        let candidate_key: utf8 = valkyrie_normalize_separators(self.module_namespace(module_index)) ++ "." ++ decl_name
        return expected_key == candidate_key
    }

    micro type_declaration_key(self, type_name: utf8) -> utf8 {
        let normalized: utf8 = valkyrie_normalize_separators(valkyrie_trim_type_text(type_name))
        let base_text: utf8 = valkyrie_type_base_without_whitespace(normalized)
        let base: utf8 = valkyrie_type_last_segment(base_text)
        if base.length() == 0 {
            return ""
        }
        if base_text.length() > base.length() {
            return base_text
        }
        let mut cursor: i64 = self._type_index.lookup(base)
        let mut found_key: utf8 = ""
        while cursor >= 0 {
            let entry: ValkyrieTypeIndexEntry = self._type_entries⁅cursor as usize⁆
            let module: ValkyrieModule = self._modules⁅entry.module_index⁆
            if entry.name == base && self.type_scope_allowed(module.namespace_path, normalized, entry.module_index) {
                let key: utf8 = valkyrie_normalize_separators(self.module_namespace(entry.module_index)) ++ "." ++ entry.name
                if self.same_file_scope(entry.module_index, self._current_module) {
                    # 本文件声明优先于导入。
                    return key
                }
                if found_key.length() == 0 {
                    found_key = key
                }
                else if found_key != key {
                    # 同名类型在不同命名空间同时可见时身份不唯一。
                    return ""
                }
            }
            cursor = self._type_next⁅cursor as usize⁆
        }
        if found_key.length() > 0 {
            return found_key
        }
        let primitive_slot: i32 = self.primitive_entry_for_type(normalized)
        if primitive_slot >= 0 {
            return self._primitive_entries⁅primitive_slot as usize⁆.declaration_key
        }
        return base
    }

    # 方法所有者键按声明身份：用户类型解析为规范限定名，
    # 内建文本/数组糖经自举身份表与类型节点映射到标准声明全名。
    micro method_owner_key_resolved(self, ty: utf8) -> utf8 {
        let trimmed: utf8 = valkyrie_trim_type_text(ty)
        let arity: i32 = valkyrie_type_tuple_arity(trimmed)
        if arity > 0 {
            return valkyrie_trim_type_text(ty)
        }
        if self.type_shape_is_array(trimmed) {
            return "std.collection.Array"
        }
        let primitive_slot: i32 = self.primitive_entry_for_type(trimmed)
        if primitive_slot >= 0 {
            let entry: ValkyriePrimitiveEntry = self._primitive_entries⁅primitive_slot as usize⁆
            if entry.identity == "std.text.utf8" || entry.identity == "std.text.Utf8Text" {
                return "std.text.Utf8Text"
            }
            if entry.identity == "std.text.utf16" || entry.identity == "std.text.Utf16Text" {
                return "std.text.Utf16Text"
            }
            return entry.declaration_key
        }
        let key: utf8 = self.type_declaration_key(trimmed)
        let base_key: utf8 = valkyrie_normalize_separators(valkyrie_type_base(key))
        if key.length() > 0 && base_key.length() > valkyrie_type_last_segment(base_key).length() {
            return base_key
        }
        let base_text: utf8 = valkyrie_normalize_separators(valkyrie_type_base(trimmed))
        let base: utf8 = valkyrie_type_last_segment(base_text)
        if base_text.length() > base.length() {
            return base_text
        }
        return base
    }

    # 把类型文本顶层与泛型实参中、在指定模块作用域可见的名义类型改写为限定身份（命名空间.名字）。
    # 供跨模块函数符号携带声明身份，避免不同命名空间的同名类型在文本上相撞。
    # 内建类型、类型参数、指针/函数/元组等形式保持原样。
    micro qualify_type_identity(self, type_text: utf8, module_index: usize, type_params: [utf8]) -> utf8 {
        let trimmed: utf8 = valkyrie_trim_type_text(type_text)
        if trimmed.length() == 0 {
            return trimmed
        }
        if self.type_shape_is_reference(trimmed) || self.type_shape_is_function(trimmed) || self.type_shape_is_tuple(trimmed) || self.type_shape_is_pointer(trimmed) || self.type_shape_is_optional(trimmed) {
            return trimmed
        }
        let raw_base: utf8 = valkyrie_type_base(trimmed)
        let base: utf8 = valkyrie_type_last_segment(raw_base)
        if base.length() == 0 {
            return trimmed
        }
        let mut rewritten_base: utf8 = raw_base
        if raw_base == base && valkan_string_list_index(type_params, base) < 0 {
            let mut resolved: utf8 = ""
            let mut ambiguous: bool = false
            let mut cursor: i64 = self._type_index.lookup(base)
            while cursor >= 0 {
                let entry: ValkyrieTypeIndexEntry = self._type_entries⁅cursor as usize⁆
                let module: ValkyrieModule = self._modules⁅entry.module_index⁆
                if entry.name == base && self.type_scope_allowed_in(module.namespace_path, trimmed, entry.module_index, module_index) {
                    let key: utf8 = valkyrie_normalize_separators(self.module_namespace(entry.module_index)) ++ "." ++ entry.name
                    if resolved.length() == 0 {
                        resolved = key
                    }
                    else if resolved != key {
                        ambiguous = true
                    }
                }
                cursor = self._type_next⁅cursor as usize⁆
            }
            if !ambiguous && resolved.length() > 0 {
                rewritten_base = resolved
            }
        }
        let args: [utf8] = valkyrie_type_arguments(trimmed)
        if args.length() == 0 {
            return rewritten_base
        }
        let mut out: utf8 = rewritten_base ++ "<"
        let mut arg_index: usize = 0
        while arg_index < args.length() {
            if arg_index > 0 {
                out = out ++ ", "
            }
            out = out ++ self.qualify_type_identity(args⁅arg_index⁆, module_index, type_params)
            arg_index = arg_index + 1
        }
        return out ++ ">"
    }

    micro types_compatible_impl(self, expected: utf8, actual: utf8, expr_id: i32) -> bool {
        if valkyrie_trim_type_text(expected) == valkyrie_trim_type_text(actual) {
            return true
        }
        let exp_norm: utf8 = if valkyrie_type_is_canonical_text(valkyrie_trim_type_text(expected)) {
            valkyrie_trim_type_text(expected)
        }
        else {
            valkyrie_type_canonical(self.valkyrie_normalize_optional(expected))
        }
        let act_norm: utf8 = if valkyrie_type_is_canonical_text(valkyrie_trim_type_text(actual)) {
            valkyrie_trim_type_text(actual)
        }
        else {
            valkyrie_type_canonical(self.valkyrie_normalize_optional(actual))
        }
        if exp_norm == act_norm {
            return true
        }
        if self._current_owner_type.length() > 0 {
            if valkyrie_type_is_self(valkyrie_trim_type_text(exp_norm))
                && self.method_owner_key_resolved(self._current_owner_type) == self.method_owner_key_resolved(act_norm) {
                return true
            }
            if valkyrie_type_is_self(valkyrie_trim_type_text(act_norm))
                && self.method_owner_key_resolved(self._current_owner_type) == self.method_owner_key_resolved(exp_norm) {
                return true
            }
        }
        let exp_is_builtin_text: bool = exp_norm == "utf8" || exp_norm == "string"
        let act_is_builtin_text: bool = act_norm == "utf8" || act_norm == "string"
        if exp_is_builtin_text && act_is_builtin_text {
            return true
        }
        let exp_may_be_text: bool = exp_is_builtin_text || exp_norm == "utf16" || exp_norm == "std.text.Utf8Text" || exp_norm == "std.text.Utf16Text" || exp_norm == "Utf8Text" || exp_norm == "Utf16Text"
        if exp_may_be_text {
            let exp_text_encoding: utf8 = self.type_text_encoding(exp_norm)
            if exp_text_encoding.length() > 0 && exp_text_encoding == self.type_text_encoding(act_norm) {
                return true
            }
        }
        else if self.valkyrie_alias_target(exp_norm).length() > 0 {
            let exp_text_encoding: utf8 = self.type_text_encoding(exp_norm)
            if exp_text_encoding.length() > 0 && exp_text_encoding == self.type_text_encoding(act_norm) {
                return true
            }
        }
        if self.type_is_unit_identity(exp_norm) && self.type_is_unit_identity(act_norm) {
            return true
        }
        if self.type_is_primitive_kind(act_norm, 10) && self.type_is_std_option(exp_norm) {
            return true
        }
        if self.type_is_std_option(exp_norm) && !self.type_is_std_option(act_norm) {
            let exp_option_inner: utf8 = valkyrie_type_generic_first_arg(exp_norm)
            if exp_option_inner.length() > 0 && self.types_compatible(exp_option_inner, act_norm, expr_id) {
                return true
            }
        }
        if self.type_is_numeric_identity(exp_norm) && valkyrie_type_is_default_integer(act_norm) && self.ast_expr_is_unsuffixed_integer(expr_id) {
            return true
        }
        if self.type_is_array_sugar_identity(exp_norm) && valkyrie_type_is_empty_array(act_norm) {
            return true
        }
        if self.type_shape_is_array(exp_norm) && self.type_is_std_array_container(act_norm) {
            let act_element: utf8 = valkyrie_type_generic_first_arg(act_norm)
            if self.types_compatible(self.type_inner_text(exp_norm), act_element, expr_id) {
                return true
            }
        }
        if self.type_shape_is_array(act_norm) && self.type_is_std_array_container(exp_norm) {
            let exp_element: utf8 = valkyrie_type_generic_first_arg(exp_norm)
            if self.types_compatible(exp_element, self.type_inner_text(act_norm), expr_id) {
                return true
            }
        }
        if self.type_shape_is_reference(exp_norm) {
            if self.types_compatible(self.type_inner_text(exp_norm), act_norm, expr_id) {
                return true
            }
        }
        if self.type_shape_is_reference(act_norm) {
            if self.types_compatible(exp_norm, self.type_inner_text(act_norm), expr_id) {
                return true
            }
        }
        if self.type_shape_is_function(exp_norm) && self.type_shape_is_function(act_norm) {
            let exp_param_count: usize = self.type_parameter_count(exp_norm)
            let act_param_count: usize = self.type_parameter_count(act_norm)
            if exp_param_count == act_param_count
                && self.types_compatible(self.type_return_text(exp_norm), self.type_return_text(act_norm), expr_id) {
                let mut all_params_ok: bool = true
                let mut fn_param_index: usize = 0
                while fn_param_index < exp_param_count {
                    if !self.types_compatible(
                        valkyrie_strip_mut_prefix(self.type_parameter_text(exp_norm, fn_param_index)),
                        valkyrie_strip_mut_prefix(self.type_parameter_text(act_norm, fn_param_index)), -1) {
                        all_params_ok = false
                    }
                    fn_param_index = fn_param_index + 1
                }
                if all_params_ok {
                    return true
                }
            }
        }
        let mut exp_resolved: utf8 = exp_norm
        let mut act_resolved: utf8 = act_norm
        let mut guard: i32 = 0
        while guard < 8 {
            let exp_alias: utf8 = self.valkyrie_alias_target(exp_resolved)
            if exp_alias.length() > 0 {
                exp_resolved = exp_alias
            }
            let act_alias: utf8 = self.valkyrie_alias_target(act_resolved)
            if act_alias.length() > 0 {
                act_resolved = act_alias
            }
            if exp_alias.length() == 0 && act_alias.length() == 0 {
                break
            }
            guard = guard + 1
        }
        if exp_resolved == act_resolved {
            return true
        }
        let exp_base: utf8 = self.type_declaration_key(exp_resolved)
        let act_base: utf8 = self.type_declaration_key(act_resolved)
        if exp_base.length() > 0 && exp_base == act_base {
            let exp_args: [utf8] = valkyrie_type_arguments(exp_resolved)
            let act_args: [utf8] = valkyrie_type_arguments(act_resolved)
            if exp_args.length() == 0 || act_args.length() == 0 {
                return true
            }
            if exp_args.length() == act_args.length() {
                let mut all_ok: bool = true
                let mut arg_index: usize = 0
                while arg_index < exp_args.length() {
                    let exp_arg: utf8 = exp_args⁅arg_index⁆
                    let act_arg: utf8 = act_args⁅arg_index⁆
                    if exp_arg != act_arg {
                        let inferred_literal: bool = self.type_is_integer_identity(exp_arg) && valkyrie_type_is_default_integer(act_arg)
                            && self.expr_has_unsuffixed_integer_literal(expr_id)
                        if !inferred_literal && !self.types_compatible(exp_arg, act_arg, -1) {
                            all_ok = false
                        }
                    }
                    arg_index = arg_index + 1
                }
                if all_ok {
                    return true
                }
            }
        }
        return false
    }

    micro expr_has_unsuffixed_integer_literal(self, expr_id: i32) -> bool {
        let module: ValkyrieModule = self._modules⁅self._current_module⁆
        let count: i32 = module.expressions.length() as i32
        if expr_id < 0 || expr_id >= count {
            return false
        }
        let expr: ValkyrieExpression = module.expressions⁅expr_id as usize⁆
        match expr.kind {
            case Call { callee, arguments }:
                let mut index: usize = 0
                while index < arguments.length() {
                    if self.ast_expr_is_unsuffixed_integer(arguments⁅index⁆) {
                        return true
                    }
                    index = index + 1
                }
                return false
            else:
                return false
        }
    }

    micro valkyrie_alias_target(self, ty: utf8) -> utf8 {
        let normalized: utf8 = valkyrie_normalize_separators(valkyrie_trim_type_text(ty))
        let base_text: utf8 = valkyrie_type_base_without_whitespace(normalized)
        let base: utf8 = valkyrie_type_last_segment(base_text)
        # 64 位目标上指针宽度别名与固定宽度整数共享 impl/provider；仅在没有同名声明时作为内建回落。
        if self._type_index.lookup(base) < 0 {
            if base_text == base {
                if base == "usize" {
                    return "u64"
                }
                if base == "isize" {
                    return "i64"
                }
            }
        }
        # 别名按声明作用域解析：限定名要求声明命名空间一致，未限定名要求声明对当前文件可见；
        # 同名别名指向不同目标时不作替换。
        let mut cursor: i64 = self._alias_index.lookup(base)
        let mut resolved: utf8 = ""
        while cursor >= 0 {
            let slot: usize = cursor as usize
            if slot < self._alias_targets.length() && slot < self._alias_modules.length() {
                let owner_module: usize = self._alias_modules⁅slot⁆
                let owner: ValkyrieModule = self._modules⁅owner_module⁆
                if self.type_scope_allowed_in(owner.namespace_path, ty, owner_module, self._current_module) {
                    let target: utf8 = self._alias_targets⁅slot⁆
                    if target.length() > 0 && target != ty {
                        if resolved.length() == 0 {
                            resolved = target
                        }
                        else if resolved != target {
                            return ""
                        }
                    }
                }
            }
            cursor = self._alias_next⁅slot⁆
        }
        return resolved
    }

    # 透明别名按声明可见性解析到最终类型；供内建方法与自由调用按结构身份判定。
    micro resolve_transparent_alias(self, raw_type: utf8) -> utf8 {
        let mut cache: ArrayList<ValkyrieAliasResolutionEntry> = self._alias_resolution_cache
        if cache.length() == 0 || raw_type.byte_length() == 0 {
            return self.resolve_transparent_alias_uncached(raw_type)
        }
        # Spelling only indexes the lookup in this analyzer's current module scope.
        # A collision replaces a cached answer; it never establishes type identity.
        let module_index: usize = self._current_module
        let slot: usize = (ValkyrieNameTable::hash_key(raw_type) + module_index) % cache.length()
        let entry: ValkyrieAliasResolutionEntry = cache.get_cardinal(slot)
        if entry.occupied && entry.module_index == module_index && entry.spelling == raw_type {
            return entry.resolved
        }
        let resolved: utf8 = self.resolve_transparent_alias_uncached(raw_type)
        cache.set_cardinal(slot, ValkyrieAliasResolutionEntry {
            occupied: true,
            module_index: module_index,
            spelling: raw_type,
            resolved: resolved
        })
        return resolved
    }

    micro resolve_transparent_alias_uncached(self, raw_type: utf8) -> utf8 {
        let mut resolved: utf8 = valkyrie_trim_type_text(raw_type)
        let mut alias_guard: i32 = 0
        while alias_guard < 8 {
            let target: utf8 = self.valkyrie_alias_target(resolved)
            if target.length() == 0 {
                break
            }
            resolved = target
            alias_guard = alias_guard + 1
        }
        return resolved
    }

    # 布尔身份的声明判定：透明别名沿声明链解析到 bool 身份；同名用户类型不因拼写获得布尔待遇。
    micro type_is_bool_identity(self, type_name: utf8) -> bool {
        let resolved: utf8 = self.resolve_transparent_alias(type_name)
        return valkyrie_type_is_bool(resolved) || self.type_is_primitive_kind(resolved, 3)
    }

    # 字符身份的声明判定：透明别名沿声明链解析到 char 身份；同名用户类型不因拼写获得字符待遇。
    micro type_is_char_identity(self, type_name: utf8) -> bool {
        let resolved: utf8 = self.resolve_transparent_alias(type_name)
        return self.type_is_primitive_kind(resolved, 4)
    }

    # 数值身份的声明判定：透明别名沿声明链解析到最终数值类型；同名用户类型不因拼写获得数值待遇。
    micro type_is_integer_identity(self, type_name: utf8) -> bool {
        let resolved: utf8 = self.resolve_transparent_alias(type_name)
        return self.type_is_primitive_kind(resolved, 1)
    }

    micro type_is_float_identity(self, type_name: utf8) -> bool {
        let resolved: utf8 = self.resolve_transparent_alias(type_name)
        return self.type_is_primitive_kind(resolved, 2)
    }

    micro type_is_numeric_identity(self, type_name: utf8) -> bool {
        let resolved: utf8 = self.resolve_transparent_alias(type_name)
        return self.type_is_primitive_kind(resolved, 1) || self.type_is_primitive_kind(resolved, 2)
    }

    # 单元身份的声明判定：透明别名沿声明链解析到 unit/void 身份；同名用户类型不获得单元待遇。
    micro type_is_unit_identity(self, type_name: utf8) -> bool {
        let resolved: utf8 = self.resolve_transparent_alias(type_name)
        return valkyrie_type_is_unit(resolved)
            || self.type_is_primitive_kind(resolved, 6)
            || self.type_is_primitive_kind(resolved, 7)
    }

    # 数组结构身份的声明判定：透明别名沿声明链解析到最终数组类型；用户类别名不因别名取得数组待遇。
    micro type_is_array_sugar_identity(self, type_name: utf8) -> bool {
        let resolved: utf8 = self.resolve_transparent_alias(type_name)
        return self.type_shape_is_array(resolved)
    }

    micro tuple_field_type(self, raw_type: utf8, field: utf8) -> utf8 {
        let ty: utf8 = valkyrie_trim_type_text(raw_type)
        if !self.type_shape_is_tuple(ty) || ty.length() < 3 {
            return ""
        }
        if field.length() == 0 {
            return ""
        }
        let mut index: i32 = 0
        let field_bytes: usize = field.byte_length()
        let mut cursor: usize = 0
        while cursor < field_bytes {
            let byte: u8 = field.byte_at(cursor)
            if byte < 48 as u8 || byte > 57 as u8 {
                return ""
            }
            index = index * 10 + (byte as i32 - 48)
            cursor = cursor + 1
        }
        let part_count: usize = self.type_parameter_count(ty)
        if index as usize >= part_count {
            return ""
        }
        return self.type_parameter_text(ty, index as usize).trim()
    }

}

structure ValkyrieAliasResolutionEntry {
    occupied: bool
    module_index: usize
    spelling: utf8
    resolved: utf8
}

private micro valkyrie_alias_resolution_cache_capacity() -> usize { return 4096 }

private micro valkyrie_new_alias_resolution_cache() -> ArrayList<ValkyrieAliasResolutionEntry> {
    let capacity: usize = valkyrie_alias_resolution_cache_capacity()
    let mut cache: ArrayList<ValkyrieAliasResolutionEntry> = ArrayList::new(capacity)
    let empty: ValkyrieAliasResolutionEntry = ValkyrieAliasResolutionEntry { occupied: false, module_index: 0, spelling: "", resolved: "" }
    let mut slot: usize = 0
    while slot < capacity {
        cache.push(empty)
        slot = slot + 1
    }
    return cache
}
