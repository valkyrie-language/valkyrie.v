namespace nyar.language.valkyrie;

using std.data.text.valkyrie;
using nyar.language.valkyrie.hir;

imply ValkyrieAnalyzer {
    micro check_statement(mut self, stmt_id: i32) -> unit {
        let module: ValkyrieModule = self._modules⁅self._current_module⁆
        if stmt_id < 0 || stmt_id as usize >= module.statements.length() {
            self.fail_at_with_arguments(
                Typecheck,
                "VAL_TYPECHECK_STATEMENT",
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
                            "VAL_TYPECHECK_UNKNOWN_TYPE",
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
                            "VAL_TYPECHECK_INITIALIZATION_MISMATCH",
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
                    if valkyrie_is_numeric_type(declared) && valkyrie_type_is_default_integer(init_type) && self.ast_expr_is_unsuffixed_integer(init) {
                        self.set_expr_type(init, declared)
                    }
                    if declared.starts_with("[") && valkyrie_type_is_empty_array(init_type) {
                        self.set_expr_type(init, declared)
                    }
                }
                self._current_locals = valkan_push(self._current_locals, ValkyrieLocal {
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
                            "VAL_TYPECHECK_ASSIGNMENT_MISMATCH",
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
                    if valkyrie_is_numeric_type(target_type) && valkyrie_type_is_default_integer(value_type) && self.ast_expr_is_unsuffixed_integer(value) {
                        self.set_expr_type(value, target_type)
                    }
                    if target_type.starts_with("[") && valkyrie_type_is_empty_array(value_type) {
                        self.set_expr_type(value, target_type)
                    }
                }
                else {
                    if !valkyrie_is_numeric_type(target_type) {
                        self.fail_at_with_arguments(
                            Typecheck,
                            "VAL_TYPECHECK_COMPOUND_ASSIGNMENT_NUMERIC_TARGET",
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
                            "VAL_TYPECHECK_COMPOUND_ASSIGNMENT_MISMATCH",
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
                    if valkyrie_type_is_unit(self._current_return_type) {
                        if !valkyrie_type_is_unit(value_type) {
                            self.fail_at_with_arguments(
                                Typecheck,
                                "VAL_TYPECHECK_RETURN_VALUE_IN_UNIT",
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
                            "VAL_TYPECHECK_RETURN_MISMATCH",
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
                    if valkyrie_is_numeric_type(self._current_return_type) && valkyrie_type_is_default_integer(value_type) && self.ast_expr_is_unsuffixed_integer(value) {
                        self.set_expr_type(value, self._current_return_type)
                    }
                    if self._current_return_type.starts_with("[") && valkyrie_type_is_empty_array(value_type) {
                        self.set_expr_type(value, self._current_return_type)
                    }
                    self._current_has_return = true
                }
                else {
                    if !valkyrie_type_is_unit(self._current_return_type) {
                        self.fail_at_with_arguments(
                            Typecheck,
                            "VAL_TYPECHECK_RETURN_MISSING",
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
                if !valkyrie_type_is_bool(condition_type) {
                    self.fail_at_with_arguments(
                        Typecheck,
                        "VAL_TYPECHECK_IF_CONDITION",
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
                if !valkyrie_type_is_bool(condition_type) {
                    self.fail_at_with_arguments(
                        Typecheck,
                        "VAL_TYPECHECK_WHILE_CONDITION",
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
                let saved_locals: [ValkyrieLocal] = self._current_locals
                self._current_locals = valkan_push(self._current_locals, ValkyrieLocal {
                    name: name,
                    ty: element_type,
                    is_mutable: false
                })
                self._current_loop_depth = self._current_loop_depth + 1
                let ignored_loop_body: utf8 = self.check_block(body, "")
                self._current_loop_depth = self._current_loop_depth - 1
                self._current_locals = saved_locals
            case Break:
                if self._current_loop_depth <= 0 {
                    self.fail_at_with_arguments(
                        Typecheck,
                        "VAL_TYPECHECK_BREAK",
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
                        "VAL_TYPECHECK_CONTINUE",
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
                "VAL_TYPECHECK_INVALID_ASSIGNMENT_TARGET",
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
                        "VAL_TYPECHECK_UNDEFINED_LOCAL",
                        "",
                        [DiagnosticArgument { name: "name", value: path }],
                        self._current_module,
                        expr.span
                    )
                    return ""
                }
                let local: ValkyrieLocal = self._current_locals⁅local_index as usize⁆
                if !local.is_mutable {
                    self.fail_at_with_arguments(
                        Typecheck,
                        "VAL_TYPECHECK_IMMUTABLE",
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
                    if !valkyrie_is_integer_type(index_type) {
                        self.fail_at_with_arguments(
                            Typecheck,
                            "VAL_TYPECHECK_INDEX_NOT_INTEGER",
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
                        "VAL_TYPECHECK_INDEX_NOT_INDEXABLE",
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
                    "VAL_TYPECHECK_ASSIGNMENT_TARGET_NOT_LVALUE",
                    "",
                    [],
                    self._current_module,
                    expr.span
                )
                return ""
        }
    }

    micro types_compatible(self, expected: utf8, actual: utf8, expr_id: i32) -> bool {
        let exp_norm: utf8 = valkyrie_type_canonical(valkyrie_normalize_optional(expected))
        let act_norm: utf8 = valkyrie_type_canonical(valkyrie_normalize_optional(actual))
        if exp_norm == act_norm {
            return true
        }
        if self._current_owner_type.length() > 0 {
            if valkyrie_type_is_self(valkyrie_trim_type_text(exp_norm))
                && valkyrie_type_last_segment(valkyrie_type_base(self._current_owner_type))
                    == valkyrie_type_last_segment(valkyrie_type_base(act_norm)) {
                return true
            }
            if valkyrie_type_is_self(valkyrie_trim_type_text(act_norm))
                && valkyrie_type_last_segment(valkyrie_type_base(self._current_owner_type))
                    == valkyrie_type_last_segment(valkyrie_type_base(exp_norm)) {
                return true
            }
        }
        if valkyrie_type_is_text(exp_norm) && valkyrie_type_is_text(act_norm) {
            return true
        }
        if valkyrie_type_is_unit(exp_norm) && valkyrie_type_is_unit(act_norm) {
            return true
        }
        if valkyrie_type_is_null(act_norm) && valkyrie_type_is_option(exp_norm) {
            return true
        }
        if valkyrie_type_is_option(exp_norm) && !valkyrie_type_is_option(act_norm) {
            let exp_option_inner: utf8 = valkyrie_type_generic_first_arg(exp_norm)
            if exp_option_inner.length() > 0 && self.types_compatible(exp_option_inner, act_norm, expr_id) {
                return true
            }
        }
        if valkyrie_is_numeric_type(exp_norm) && valkyrie_type_is_default_integer(act_norm) && self.ast_expr_is_unsuffixed_integer(expr_id) {
            return true
        }
        if exp_norm.starts_with("[") && exp_norm.ends_with("]") && valkyrie_type_is_empty_array(act_norm) {
            return true
        }
        if valkyrie_type_is_array_sugar(exp_norm) && valkyrie_type_is_array_container(act_norm) {
            let exp_element: utf8 = exp_norm.slice(1, exp_norm.length() - 2)
            let act_element: utf8 = valkyrie_type_generic_first_arg(act_norm)
            if self.types_compatible(exp_element, act_element, expr_id) {
                return true
            }
        }
        if valkyrie_type_is_array_sugar(act_norm) && valkyrie_type_is_array_container(exp_norm) {
            let act_element: utf8 = act_norm.slice(1, act_norm.length() - 2)
            let exp_element: utf8 = valkyrie_type_generic_first_arg(exp_norm)
            if self.types_compatible(exp_element, act_element, expr_id) {
                return true
            }
        }
        if exp_norm.starts_with("&") {
            let exp_inner: utf8 = valkyrie_unwrap_reference(exp_norm)
            if self.types_compatible(exp_inner, act_norm, expr_id) {
                return true
            }
        }
        if act_norm.starts_with("&") {
            let act_inner: utf8 = valkyrie_unwrap_reference(act_norm)
            if self.types_compatible(exp_norm, act_inner, expr_id) {
                return true
            }
        }
        let exp_is_fn: bool = exp_norm.starts_with("micro(") || exp_norm.starts_with("fn(")
        let act_is_fn: bool = act_norm.starts_with("micro(") || act_norm.starts_with("fn(")
        if exp_is_fn && act_is_fn {
            let exp_arrow: i32 = valkyrie_type_arrow_index(exp_norm)
            let act_arrow: i32 = valkyrie_type_arrow_index(act_norm)
            if exp_arrow > 0 && act_arrow > 0 {
                let exp_prefix: usize = if exp_norm.starts_with("micro(") { 6 as usize } else { 3 as usize }
                let act_prefix: usize = if act_norm.starts_with("micro(") { 6 as usize } else { 3 as usize }
                let exp_left: utf8 = exp_norm.slice(0, exp_arrow as usize).trim()
                let act_left: utf8 = act_norm.slice(0, act_arrow as usize).trim()
                if exp_left.length() >= exp_prefix + 1 && act_left.length() >= act_prefix + 1 {
                    let exp_params: [utf8] = valkyrie_split_type_list(
                        exp_left.slice(exp_prefix, exp_left.length() - exp_prefix - 1))
                    let act_params: [utf8] = valkyrie_split_type_list(
                        act_left.slice(act_prefix, act_left.length() - act_prefix - 1))
                    let exp_ret: utf8 = exp_norm.slice(exp_arrow as usize + 2, exp_norm.length() - exp_arrow as usize - 2).trim()
                    let act_ret: utf8 = act_norm.slice(act_arrow as usize + 2, act_norm.length() - act_arrow as usize - 2).trim()
                    if exp_params.length() == act_params.length() && self.types_compatible(exp_ret, act_ret, expr_id) {
                        let mut all_params_ok: bool = true
                        let mut fn_param_index: usize = 0
                        while fn_param_index < exp_params.length() {
                            if !self.types_compatible(
                                valkyrie_strip_mut_prefix(exp_params⁅fn_param_index⁆),
                                valkyrie_strip_mut_prefix(act_params⁅fn_param_index⁆), -1) {
                                all_params_ok = false
                            }
                            fn_param_index = fn_param_index + 1
                        }
                        if all_params_ok {
                            return true
                        }
                    }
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
        let exp_base: utf8 = valkyrie_type_last_segment(valkyrie_type_base(exp_resolved))
        let act_base: utf8 = valkyrie_type_last_segment(valkyrie_type_base(act_resolved))
        if exp_base == act_base {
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
                        let inferred_literal: bool = valkyrie_is_integer_type(exp_arg) && valkyrie_type_is_default_integer(act_arg)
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
        let base: utf8 = valkyrie_type_last_segment(valkyrie_type_base(ty))
        # 64 位目标上指针宽度别名与固定宽度整数共享 impl/provider。
        if base == "usize" {
            return "u64"
        }
        if base == "isize" {
            return "i64"
        }
        let alias_slot: i32 = valkan_string_list_index(self._alias_names, base)
        let alias_index: usize = alias_slot as usize
        if alias_slot >= 0 && alias_index < self._alias_targets.length() {
            let target: utf8 = self._alias_targets⁅alias_index⁆
            if target.length() > 0 && target != ty {
                return target
            }
        }
        return ""
    }

    micro tuple_field_type(self, raw_type: utf8, field: utf8) -> utf8 {
        let ty: utf8 = valkyrie_trim_type_text(raw_type)
        if !ty.starts_with("(") || !ty.ends_with(")") || ty.length() < 3 {
            return ""
        }
        if field.length() == 0 {
            return ""
        }
        let digits: [utf8] = ["0", "1", "2", "3", "4", "5", "6", "7", "8", "9"]
        let mut index: i32 = 0
        let mut cursor: usize = 0
        while cursor < field.length() {
            let ch: utf8 = field.slice(cursor, 1)
            let mut digit_value: i32 = -1
            let mut d_index: usize = 0
            while d_index < digits.length() {
                if digits⁅d_index⁆ == ch {
                    digit_value = d_index as i32
                }
                d_index = d_index + 1
            }
            if digit_value < 0 {
                return ""
            }
            index = index * 10 + digit_value
            cursor = cursor + 1
        }
        let inner: utf8 = ty.slice(1, ty.length() - 2)
        let parts: [utf8] = inner.split(",")
        if index as usize >= parts.length() {
            return ""
        }
        return parts⁅index as usize⁆.trim()
    }

    micro check_expr(mut self, expr_id: i32) -> utf8 {
        let module: ValkyrieModule = self._modules⁅self._current_module⁆
        if expr_id < 0 || expr_id as usize >= module.expressions.length() {
            self.fail_at_with_arguments(
                Typecheck,
                "VAL_TYPECHECK_EXPR",
                "",
                [],
                self._current_module,
                ValkyrieSpan { start: 0, stop: 0 }
            )
            return ""
        }
        let expr: ValkyrieExpression = module.expressions⁅expr_id as usize⁆
        match expr.kind {
            case IntegerLiteral { value }:
                let ty: utf8 = valkyrie_integer_literal_type(value)
                self.set_expr_type(expr_id, ty)
                return ty
            case FloatLiteral { value }:
                let ty: utf8 = if value.ends_with("f32") { "f32" } else { "f64" }
                self.set_expr_type(expr_id, ty)
                return ty
            case StringLiteral { value, quote, quote_prefix, template }:
                let hint: utf8 = valkyrie_trim_type_text(self._expected_type_hint)
                let hint_unwrapped: utf8 = valkyrie_trim_type_text(valkyrie_unwrap_reference(hint))
                let mut wants_char: bool = false
                let mut text_type: utf8 = ""
                if quote_prefix == "b" {
                    wants_char = true
                }
                else if hint_unwrapped.length() > 0 {
                    if valkyrie_type_is_char(hint_unwrapped) {
                        wants_char = true
                    }
                    else if valkyrie_type_is_text(hint_unwrapped) {
                        text_type = hint
                    }
                    else if template {
                        text_type = "utf8"
                    }
                    else if quote == '\u0027' {
                        wants_char = true
                    }
                    else {
                        text_type = "utf8"
                    }
                }
                else if template {
                    text_type = "utf8"
                }
                else if quote == '\u0027' {
                    wants_char = true
                }
                else {
                    text_type = "utf8"
                }
                if wants_char {
                    if template || value.length() != 1 as usize {
                        self.fail_at_with_arguments(
                            Typecheck,
                            "VAL_TYPECHECK_CHAR_LITERAL",
                            "character literal must encode exactly one Unicode scalar value",
                            [],
                            self._current_module,
                            expr.span
                        )
                        return ""
                    }
                    self.set_expr_type(expr_id, "char")
                    return "char"
                }
                if text_type.length() == 0 {
                    text_type = "utf8"
                }
                self.set_expr_type(expr_id, text_type)
                return text_type
            case BoolLiteral { value }:
                let ty: utf8 = "bool"
                self.set_expr_type(expr_id, ty)
                return ty
            case UnitLiteral:
                let unit_ty: utf8 = "unit"
                self.set_expr_type(expr_id, unit_ty)
                return unit_ty
            case NullLiteral:
                self.set_expr_type(expr_id, "null")
                return "null"
            case Name { path }:
                let local_index: i32 = self.find_local(path)
                if local_index >= 0 {
                    let ty: utf8 = self._current_locals⁅local_index as usize⁆.ty
                    self.set_expr_type(expr_id, ty)
                    return ty
                }
                let constant_type: utf8 = self.try_constant_type(path)
                if constant_type.length() > 0 {
                    self.set_expr_type(expr_id, constant_type)
                    return constant_type
                }
                let bare_variant: utf8 = self.try_bare_variant(expr_id, path)
                if bare_variant.length() > 0 {
                    return bare_variant
                }
                let normalized_enum_path: utf8 = path.replace("::", ".")
                let enum_sep: i32 = valkyrie_last_separator_index(normalized_enum_path)
                if enum_sep > 0 {
                    let flags_path: utf8 = normalized_enum_path.slice(0, enum_sep as usize)
                    let member_name: utf8 = normalized_enum_path.slice(enum_sep as usize + 1, normalized_enum_path.length() - enum_sep as usize - 1)
                    if self.flags_type_exists(flags_path) {
                        if !self.flags_has_member(flags_path, member_name) {
                            self.fail_at_with_arguments(
                                Typecheck,
                                "VAL_TYPECHECK_FLAGS_MEMBER",
                                "",
                                [
                                    DiagnosticArgument { name: "flags", value: valkyrie_type_last_segment(valkyrie_type_base(flags_path)) },
                                    DiagnosticArgument { name: "member", value: member_name }
                                ],
                                self._current_module,
                                expr.span
                            )
                            return ""
                        }
                        let flags_type: utf8 = valkyrie_type_last_segment(valkyrie_type_base(flags_path))
                        self.set_expr_type(expr_id, flags_type)
                        if expr_id >= 0 && expr_id < self._call_symbols.length() as i32 {
                            self._call_symbols⁅expr_id as usize⁆ = "__flags.member"
                        }
                        return flags_type
                    }
                }
                if enum_sep > 0 {
                    let enum_path: utf8 = normalized_enum_path.slice(0, enum_sep as usize)
                    let variant_name: utf8 = normalized_enum_path.slice(enum_sep as usize + 1, normalized_enum_path.length() - enum_sep as usize - 1)
                    if self.enum_type_exists(enum_path) {
                        if !self.enum_has_variant(enum_path, variant_name) {
                            self.fail_at_with_arguments(
                                Typecheck,
                                "VAL_TYPECHECK_ENUM_VARIANT",
                                "",
                                [
                                    DiagnosticArgument { name: "enum", value: valkyrie_type_last_segment(valkyrie_type_base(enum_path)) },
                                    DiagnosticArgument { name: "variant", value: variant_name }
                                ],
                                self._current_module,
                                expr.span
                            )
                            return ""
                        }
                        let enum_type: utf8 = valkyrie_type_last_segment(valkyrie_type_base(enum_path))
                        self.set_expr_type(expr_id, enum_type)
                        if expr_id >= 0 && expr_id < self._variant_types.length() as i32 {
                            self._variant_types⁅expr_id as usize⁆ = enum_type
                            self._variant_names⁅expr_id as usize⁆ = variant_name
                        }
                        return enum_type
                    }
                }
                self.fail_at_with_arguments(
                    Typecheck,
                    "VAL_TYPECHECK_UNDEFINED",
                    "",
                    [DiagnosticArgument { name: "name", value: path }],
                    self._current_module,
                    expr.span
                )
                return ""
            case Unary { op, operand }:
                let operand_type: utf8 = self.check_expr(operand)
                if self._failed {
                    return ""
                }
                match op {
                    case Negate:
                        if !valkyrie_is_numeric_type(operand_type) {
                            self.fail_at_with_arguments(
                                Typecheck,
                                "VAL_TYPECHECK_UNARY_NEGATE",
                                "",
                                [DiagnosticArgument { name: "actual", value: operand_type }],
                                self._current_module,
                                expr.span
                            )
                            return ""
                        }
                        self.set_expr_type(expr_id, operand_type)
                        return operand_type
                    case LogicalNot:
                        if !valkyrie_type_is_bool(operand_type) {
                            self.fail_at_with_arguments(
                                Typecheck,
                                "VAL_TYPECHECK_UNARY_LOGICAL_NOT",
                                "",
                                [DiagnosticArgument { name: "actual", value: operand_type }],
                                self._current_module,
                                expr.span
                            )
                            return ""
                        }
                        self.set_expr_type(expr_id, "bool")
                        return "bool"
                }
            case Binary { op, left, right }:
                let left_type: utf8 = self.check_expr(left)
                if self._failed {
                    return ""
                }
                let right_type: utf8 = self.check_expr(right)
                if self._failed {
                    return ""
                }
                let result_type: utf8 = self.check_binary_type(expr_id, op, left, left_type, right, right_type)
                self.set_expr_type(expr_id, result_type)
                return result_type
            case Call { callee, arguments }:
                return self.check_call(expr_id, callee, arguments)
            case LocaleRef { key, arguments }:
                let mut argument_index: usize = 0
                while argument_index < arguments.length() && !self._failed {
                    let ignored: utf8 = self.check_expr(arguments⁅argument_index⁆)
                    argument_index = argument_index + 1
                }
                if self._failed {
                    return ""
                }
                self.set_expr_type(expr_id, "utf8")
                return "utf8"
            case Field { object, field }:
                let object_id: i32 = object
                if object_id >= 0 && object_id < module.expressions.length() as i32 {
                    let object_expr: ValkyrieExpression = module.expressions⁅object_id as usize⁆
                    match object_expr.kind {
                        case Name { path }:
                            if self.find_local(path) < 0 && self.enum_type_exists(path) {
                                if !self.enum_has_variant(path, field) {
                                    self.fail_at_with_arguments(
                                        Typecheck,
                                        "VAL_TYPECHECK_ENUM_VARIANT",
                                        "",
                                        [
                                            DiagnosticArgument { name: "enum", value: valkyrie_type_last_segment(valkyrie_type_base(path)) },
                                            DiagnosticArgument { name: "variant", value: field }
                                        ],
                                        self._current_module,
                                        expr.span
                                    )
                                    return ""
                                }
                                let enum_type: utf8 = valkyrie_type_last_segment(valkyrie_type_base(path))
                                self.set_expr_type(expr_id, enum_type)
                                if expr_id >= 0 && expr_id < self._variant_types.length() as i32 {
                                    self._variant_types⁅expr_id as usize⁆ = enum_type
                                    self._variant_names⁅expr_id as usize⁆ = field
                                }
                                return enum_type
                            }
                        else:
                            ()
                    }
                }
                let object_type: utf8 = self.check_expr(object_id)
                if self._failed {
                    return ""
                }
                let trimmed_object: utf8 = valkyrie_trim_type_text(object_type)
                if field == "length" && (valkyrie_type_is_array_sugar(trimmed_object)
                    || valkyrie_type_is_array_container(trimmed_object)) {
                    self.set_expr_type(expr_id, "usize")
                    return "usize"
                }
                let mut field_type: utf8 = self.struct_field_type(object_type, field)
                if field_type.length() == 0 {
                    field_type = self.tuple_field_type(object_type, field)
                }
                if field_type.length() == 0 {
                    field_type = self.zero_arg_property_type(object_type, field)
                }
                if field_type.length() == 0 {
                    self.fail_at_with_arguments(
                        Typecheck,
                        "VAL_TYPECHECK_FIELD_MISSING",
                        "",
                        [
                            DiagnosticArgument { name: "type", value: object_type },
                            DiagnosticArgument { name: "field", value: field }
                        ],
                        self._current_module,
                        expr.span
                    )
                    return ""
                }
                self.set_expr_type(expr_id, field_type)
                return field_type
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
                    if !valkyrie_is_integer_type(index_type) {
                        self.fail_at_with_arguments(
                            Typecheck,
                            "VAL_TYPECHECK_INDEX_NOT_INTEGER",
                            "",
                            [DiagnosticArgument { name: "actual", value: index_type }],
                            self._current_module,
                            expr.span
                        )
                        return ""
                    }
                }
                else {
                    element_type = self.try_index_operator(expr_id, object, object_type, index, expr.span)
                    if self._failed {
                        return ""
                    }
                }
                if element_type.length() == 0 {
                    self.fail_at_with_arguments(
                        Typecheck,
                        "VAL_TYPECHECK_INDEX_NOT_INDEXABLE",
                        "",
                        [DiagnosticArgument { name: "type", value: object_type }],
                        self._current_module,
                        expr.span
                    )
                    return ""
                }
                self.set_expr_type(expr_id, element_type)
                return element_type
            case Cast { value, ty }:
                let value_type: utf8 = self.check_expr(value)
                if self._failed {
                    return ""
                }
                let target_type: utf8 = valkyrie_trim_type_text(ty)
                if !self.type_is_known(target_type) {
                    self.fail_at_with_arguments(
                        Typecheck,
                        "VAL_TYPECHECK_UNKNOWN_CAST_TYPE",
                        "",
                        [DiagnosticArgument { name: "type", value: target_type }],
                        self._current_module,
                        expr.span
                    )
                    return ""
                }
                let value_castable: bool = valkyrie_is_numeric_type(value_type) || valkyrie_type_is_char(value_type)
                let target_castable: bool = valkyrie_is_numeric_type(target_type) || valkyrie_type_is_char(target_type)
                if !value_castable || !target_castable {
                    self.fail_at_with_arguments(
                        Typecheck,
                        "VAL_TYPECHECK_CAST",
                        "",
                        [
                            DiagnosticArgument { name: "from", value: value_type },
                            DiagnosticArgument { name: "to", value: target_type }
                        ],
                        self._current_module,
                        expr.span
                    )
                    return ""
                }
                self.set_expr_type(expr_id, target_type)
                return target_type
            case StructLiteral { type_name, field_names, field_values }:
                return self.check_struct_literal(expr_id, type_name, field_names, field_values, expr.span)
            case ArrayLiteral { elements }:
                return self.check_array_literal(expr_id, elements, expr.span)
            case TupleLiteral { elements }:
                return self.check_tuple_literal(expr_id, elements)
            case Lambda { function_index }:
                let lambda_type: utf8 = self.lambda_expression_type(function_index)
                self.check_lambda_body(function_index)
                if self._failed {
                    return ""
                }
                self.set_expr_type(expr_id, lambda_type)
                return lambda_type
            case BlockExpr { block }:
                let block_type: utf8 = self.check_block(block, self._expected_type_hint)
                if self._failed {
                    return ""
                }
                self.set_expr_type(expr_id, block_type)
                return block_type
            case IfExpr { condition, then_block, has_else, else_block }:
                let condition_type: utf8 = self.check_expr(condition)
                if self._failed {
                    return ""
                }
                if !valkyrie_type_is_bool(condition_type) {
                    self.fail_at_with_arguments(
                        Typecheck,
                        "VAL_TYPECHECK_IF_EXPR_CONDITION",
                        "",
                        [DiagnosticArgument { name: "actual", value: condition_type }],
                        self._current_module,
                        expr.span
                    )
                    return ""
                }
                let then_type: utf8 = self.check_block(then_block, self._expected_type_hint)
                if self._failed {
                    return ""
                }
                if !has_else || else_block < 0 {
                    self.fail_at_with_arguments(
                        Typecheck,
                        "VAL_TYPECHECK_IF_EXPR_MISSING_ELSE",
                        "",
                        [],
                        self._current_module,
                        expr.span
                    )
                    return ""
                }
                let else_type: utf8 = self.check_block(else_block, self._expected_type_hint)
                if self._failed {
                    return ""
                }
                let unified: utf8 = self.normalize_common_type(-1, then_type, -1, else_type)
                if then_type != else_type && unified.length() == 0 {
                    self.fail_at_with_arguments(
                        Typecheck,
                        "VAL_TYPECHECK_IF_EXPR_BRANCH_MISMATCH",
                        "",
                        [
                            DiagnosticArgument { name: "first", value: then_type },
                            DiagnosticArgument { name: "second", value: else_type }
                        ],
                        self._current_module,
                        expr.span
                    )
                    return ""
                }
                let result_type: utf8 = if unified.length() > 0 { unified } else { then_type }
                self.set_expr_type(expr_id, result_type)
                return result_type
            case MatchExpr { scrutinee, arms }:
                return self.check_match_expression(expr_id, scrutinee, arms, expr.span)
            case Missing:
                self.fail_at_with_arguments(
                    Typecheck,
                    "VAL_TYPECHECK_MISSING",
                    "",
                    [],
                    self._current_module,
                    expr.span
                )
                return ""
        }
    }

    micro check_match_expression(mut self, expr_id: i32, scrutinee: i32, arms: [i32], span: ValkyrieSpan) -> utf8 {
        let module: ValkyrieModule = self._modules⁅self._current_module⁆
        let scrutinee_type: utf8 = self.check_expr(scrutinee)
        if self._failed {
            return ""
        }
        if self.flags_type_exists(scrutinee_type) {
            self.fail_at_with_arguments(
                Typecheck,
                "VAL_TYPECHECK_FLAGS_MATCH",
                "",
                [DiagnosticArgument { name: "type", value: scrutinee_type }],
                self._current_module,
                span
            )
            return ""
        }
        if arms.length() == 0 {
            self.fail_at_with_arguments(
                Typecheck,
                "VAL_TYPECHECK_MATCH_EMPTY",
                "",
                [],
                self._current_module,
                span
            )
            return ""
        }
        let saved_locals: [ValkyrieLocal] = self._current_locals
        let mut covered: [utf8] = []
        let mut has_else: bool = false
        let mut result_type: utf8 = ""
        let mut index: usize = 0
        while index < arms.length() && !self._failed {
            let arm_id: i32 = arms⁅index⁆
            if arm_id < 0 || arm_id as usize >= module.match_arms.length() {
                self.fail_at_with_arguments(
                    Typecheck,
                    "VAL_TYPECHECK_MATCH_UNKNOWN_ARM",
                    "",
                    [],
                    self._current_module,
                    span
                )
                return ""
            }
            let arm: ValkyrieMatchArm = module.match_arms⁅arm_id as usize⁆
            self._current_locals = saved_locals
            if arm.pattern < 0 {
                if index + 1 != arms.length() {
                    self.fail_at_with_arguments(
                        Typecheck,
                        "VAL_TYPECHECK_MATCH_ELSE_NOT_LAST",
                        "",
                        [],
                        self._current_module,
                        arm.span
                    )
                    return ""
                }
                has_else = true
            }
            else {
                if arm.pattern as usize >= module.patterns.length() {
                    self.fail_at_with_arguments(
                        Typecheck,
                        "VAL_TYPECHECK_MATCH_UNKNOWN_PATTERN",
                        "",
                        [],
                        self._current_module,
                        arm.span
                    )
                    return ""
                }
                let pattern: ValkyriePattern = module.patterns⁅arm.pattern as usize⁆
                self.check_match_pattern(arm.pattern, pattern, scrutinee_type, arm.span)
                if self._failed {
                    return ""
                }
                if arm.guard >= 0 {
                    let guard_type: utf8 = self.check_expr(arm.guard)
                    if self._failed {
                        return ""
                    }
                    if !valkyrie_type_is_bool(guard_type) {
                        self.fail_at_with_arguments(
                            Typecheck,
                            "VAL_TYPECHECK_MATCH_GUARD",
                            "",
                            [DiagnosticArgument { name: "actual", value: guard_type }],
                            self._current_module,
                            arm.span
                        )
                        return ""
                    }
                }
                if !val_pattern_is_literal(pattern) && arm.guard < 0 {
                    covered = valkan_push(covered, pattern.text)
                }
            }
            let body_type: utf8 = self.check_expr(arm.body)
            if self._failed {
                return ""
            }
            if index == 0 {
                result_type = body_type
            }
            else if valkyrie_type_is_unit(body_type) {
                # 发散分支不约束 match 结果类型
            }
            else if valkyrie_type_is_unit(result_type) {
                result_type = body_type
            }
            else {
                let unified: utf8 = self.normalize_common_type(-1, result_type, -1, body_type)
                if result_type != body_type && unified.length() == 0 {
                    self.fail_at_with_arguments(
                        Typecheck,
                        "VAL_TYPECHECK_MATCH_ARMS",
                        "",
                        [
                            DiagnosticArgument { name: "first", value: result_type },
                            DiagnosticArgument { name: "second", value: body_type }
                        ],
                        self._current_module,
                        arm.span
                    )
                    return ""
                }
                if unified.length() > 0 {
                    result_type = unified
                }
            }
            index = index + 1
        }
        self._current_locals = saved_locals
        if self._failed {
            return ""
        }
        if !has_else {
            let enum_variants: [utf8] = self.enum_declaration_variants(scrutinee_type)
            let mut enum_variant_index: usize = 0
            while enum_variant_index < enum_variants.length() {
                if !valkan_string_list_contains(covered, enum_variants⁅enum_variant_index⁆) {
                    self.fail_at_with_arguments(
                        Typecheck,
                        "VAL_TYPECHECK_MATCH_NON_EXHAUSTIVE",
                        "",
                        [DiagnosticArgument { name: "variant", value: enum_variants⁅enum_variant_index⁆ }],
                        self._current_module,
                        span
                    )
                    return ""
                }
                enum_variant_index = enum_variant_index + 1
            }
            let unite_variants: [ValkyrieVariant] = self.unite_declaration_variants(scrutinee_type)
            let mut unite_variant_index: usize = 0
            while unite_variant_index < unite_variants.length() {
                if !valkan_string_list_contains(covered, unite_variants⁅unite_variant_index⁆.name) {
                    self.fail_at_with_arguments(
                        Typecheck,
                        "VAL_TYPECHECK_MATCH_NON_EXHAUSTIVE",
                        "",
                        [DiagnosticArgument { name: "variant", value: unite_variants⁅unite_variant_index⁆.name }],
                        self._current_module,
                        span
                    )
                    return ""
                }
                unite_variant_index = unite_variant_index + 1
            }
        }
        if valkyrie_type_is_default_integer(result_type) && valkyrie_is_integer_type(self._expected_type_hint) {
            result_type = self._expected_type_hint
        }
        self.set_expr_type(expr_id, result_type)
        return result_type
    }

    micro literal_pattern_matches(self, scrutinee_type: utf8, text: utf8) -> bool {
        let ty: utf8 = valkyrie_trim_type_text(scrutinee_type)
        if text.length() == 0 {
            return false
        }
        if valkyrie_type_is_text(ty) || valkyrie_type_is_char(ty) {
            return true
        }
        if text == "true" || text == "false" {
            return valkyrie_type_is_bool(ty)
        }
        let dot_index: i32 = valkyrie_last_separator_index(text)
        let float_like: bool = dot_index >= 0 || text.ends_with("f32") || text.ends_with("f64")
        if valkyrie_is_integer_type(ty) {
            if float_like {
                return false
            }
            if valkyrie_has_integer_suffix(text) {
                return valkyrie_integer_literal_type(text) == ty
            }
            return true
        }
        if valkyrie_is_float_type(ty) {
            return float_like || !valkyrie_has_integer_suffix(text)
        }
        return false
    }

    micro check_match_pattern(mut self, pattern_id: i32, pattern: ValkyriePattern, scrutinee_type: utf8, span: ValkyrieSpan) -> unit {
        match pattern.kind {
            case Literal:
                if !self.literal_pattern_matches(scrutinee_type, pattern.text) {
                    self.fail_at_with_arguments(
                        Typecheck,
                        "VAL_TYPECHECK_PATTERN_LITERAL",
                        "",
                        [
                            DiagnosticArgument { name: "literal", value: pattern.text },
                            DiagnosticArgument { name: "type", value: scrutinee_type }
                        ],
                        self._current_module,
                        span
                    )
                }
                return
            case VariantName | VariantPositional | VariantRecord:
                ()
        }
        let base_type: utf8 = valkyrie_type_last_segment(valkyrie_type_base(scrutinee_type))
        if self.enum_type_exists(base_type) {
            if !val_pattern_is_variant_name(pattern) {
                self.fail_at_with_arguments(
                    Typecheck,
                    "VAL_TYPECHECK_PATTERN_VARIANT_BINDING",
                    "",
                    [DiagnosticArgument { name: "variant", value: pattern.text }],
                    self._current_module,
                    span
                )
                return
            }
            if !self.enum_has_variant(base_type, pattern.text) {
                self.fail_at_with_arguments(
                    Typecheck,
                    "VAL_TYPECHECK_PATTERN_UNKNOWN_VARIANT",
                    "",
                    [
                        DiagnosticArgument { name: "type", value: base_type },
                        DiagnosticArgument { name: "variant", value: pattern.text }
                    ],
                    self._current_module,
                    span
                )
                return
            }
            if pattern_id >= 0 && pattern_id < self._pattern_types.length() as i32 {
                self._pattern_types⁅pattern_id as usize⁆ = base_type
            }
            return
        }
        if !self.unite_has_variant(base_type, pattern.text) {
            self.fail_at_with_arguments(
                Typecheck,
                "VAL_TYPECHECK_PATTERN_UNKNOWN_VARIANT",
                "",
                [
                    DiagnosticArgument { name: "type", value: scrutinee_type },
                    DiagnosticArgument { name: "variant", value: pattern.text }
                ],
                self._current_module,
                span
            )
            return
        }
        let layout: ValkyriePatternLayout = self.pattern_binding_layout(pattern, scrutinee_type)
        if !layout.ok {
            self.fail_at_with_arguments(
                Typecheck,
                "VAL_TYPECHECK_PATTERN",
                "",
                [DiagnosticArgument { name: "detail", value: layout.message }],
                self._current_module,
                span
            )
            return
        }
        if pattern_id >= 0 && pattern_id < self._pattern_types.length() as i32 {
            self._pattern_types⁅pattern_id as usize⁆ = scrutinee_type
        }
        let mut binding_index: usize = 0
        while binding_index < pattern.bindings.length() {
            self._current_locals = valkan_push(self._current_locals, ValkyrieLocal {
                name: pattern.bindings⁅binding_index⁆,
                ty: layout.binding_types⁅binding_index⁆,
                is_mutable: false
            })
            binding_index = binding_index + 1
        }
    }
}
