namespace nyar.language.valkyrie;

using nyar.language.valkyrie;

using std.collection::{ArrayList};
using std.data.text.valkyrie;
using nyar.language.valkyrie.hir;

imply ValkyrieAnalyzer {
    micro check_expr(mut self, expr_id: i32) -> utf8 {
        let module: ValkyrieModule = self._modules⁅self._current_module⁆
        if expr_id < 0 || expr_id as usize >= module.expressions.length() {
            self.fail_at_with_arguments(
                Typecheck,
                "valkyrie.typecheck.expr",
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
                let mut ty: utf8 = valkyrie_integer_literal_type(value)
                let literal_hint: utf8 = valkyrie_trim_type_text(self._expected_type_hint)
                if self.type_is_numeric_identity(literal_hint) && valkyrie_type_is_default_integer(ty)
                    && !valkyrie_has_integer_suffix(value) {
                    ty = literal_hint
                }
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
                    if self.type_is_char_identity(hint_unwrapped) {
                        wants_char = true
                    }
                    else if self.type_text_encoding(hint_unwrapped) == "utf8" {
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
                            "valkyrie.typecheck.char_literal",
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
                    let ty: utf8 = self._current_locals.get((local_index as usize + 1) as isize).unwrap().ty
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
                let normalized_enum_path: utf8 = valkyrie_normalize_separators(path)
                let enum_sep: i32 = valkyrie_last_separator_index(normalized_enum_path)
                if enum_sep > 0 {
                    let flags_path: utf8 = normalized_enum_path.slice(0, enum_sep as usize)
                    let member_name: utf8 = normalized_enum_path.slice(enum_sep as usize + 1, normalized_enum_path.length() - enum_sep as usize - 1)
                    if self.flags_type_exists(flags_path) {
                        if !self.flags_has_member(flags_path, member_name) {
                            self.fail_at_with_arguments(
                                Typecheck,
                                "valkyrie.typecheck.flags_member",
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
                        let flags_type: utf8 = self.type_declaration_key(flags_path)
                        self.set_expr_type(expr_id, flags_type)
                        if expr_id >= 0 && expr_id < self._call_symbols.length() as i32 {
                            self._call_symbols⁅expr_id as usize⁆ = valkyrie_flags_symbol("member")
                            self._call_synthetic⁅expr_id as usize⁆ = FlagsMember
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
                                "valkyrie.typecheck.enum_variant",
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
                        let enum_type: utf8 = self.type_declaration_key(enum_path)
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
                    "valkyrie.typecheck.undefined",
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
                        if !self.type_is_numeric_identity(operand_type) {
                            self.fail_at_with_arguments(
                                Typecheck,
                                "valkyrie.typecheck.unary_negate",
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
                        if !self.type_is_bool_identity(operand_type) {
                            self.fail_at_with_arguments(
                                Typecheck,
                                "valkyrie.typecheck.unary_logical_not",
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
                let saved_binary_hint: utf8 = self._expected_type_hint
                self.clear_expected_type_hint()
                let left_type: utf8 = self.check_expr(left)
                if self._failed {
                    self._expected_type_hint = saved_binary_hint
                    return ""
                }
                let right_type: utf8 = self.check_expr(right)
                self._expected_type_hint = saved_binary_hint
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
                                        "valkyrie.typecheck.enum_variant",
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
                                let enum_type: utf8 = self.type_declaration_key(path)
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
                    || self.type_is_std_array_container(trimmed_object)) {
                    self.set_expr_type(expr_id, "usize")
                    return "usize"
                }
                let mut field_type: utf8 = self.struct_field_type(object_type, field)
                if field_type.length() == 0 {
                    field_type = self.tuple_field_type(object_type, field)
                }
                if field_type.length() == 0 {
                    field_type = self.zero_arg_property_type(expr_id, object_id, object_type, field)
                }
                if field_type.length() == 0 {
                    self.fail_at_with_arguments(
                        Typecheck,
                        "valkyrie.typecheck.field_missing",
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
            case Deref { value, mutable }:
                let pointer_type: utf8 = valkyrie_trim_type_text(self.check_expr(value))
                if self._failed {
                    return ""
                }
                let pointer_node: ValkyrieTypeNode = valkyrie_type_node(pointer_type)
                if !valkyrie_node_is_pointer(pointer_node) {
                    self.fail_at_with_arguments(
                        Typecheck,
                        "valkyrie.typecheck.deref",
                        "",
                        [DiagnosticArgument { name: "type", value: pointer_type }],
                        self._current_module,
                        expr.span
                    )
                    return ""
                }
                if mutable && !pointer_node.mutable {
                    self.fail_at_with_arguments(
                        Typecheck,
                        "valkyrie.typecheck.deref_mutable",
                        "",
                        [DiagnosticArgument { name: "type", value: pointer_type }],
                        self._current_module,
                        expr.span
                    )
                    return ""
                }
                let pointee_type: utf8 = pointer_node.inner
                self.set_expr_type(expr_id, pointee_type)
                return pointee_type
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
                    element_type = self.try_index_operator(expr_id, object, object_type, index, expr.span)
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
                self.set_expr_type(expr_id, element_type)
                return element_type
            case Cast { value, ty }:
                let saved_cast_hint: utf8 = self._expected_type_hint
                self.clear_expected_type_hint()
                let value_type: utf8 = self.check_expr(value)
                self._expected_type_hint = saved_cast_hint
                if self._failed {
                    return ""
                }
                let target_type: utf8 = valkyrie_trim_type_text(ty)
                if !self.type_is_known(target_type) {
                    self.fail_at_with_arguments(
                        Typecheck,
                        "valkyrie.typecheck.unknown_cast_type",
                        "",
                        [DiagnosticArgument { name: "type", value: target_type }],
                        self._current_module,
                        expr.span
                    )
                    return ""
                }
                let value_castable: bool = self.type_is_numeric_identity(value_type)
                    || self.type_is_char_identity(value_type)
                    || valkyrie_type_is_raw_pointer(value_type)
                    || valkyrie_trim_type_text(value_type) == "any"
                let target_castable: bool = self.type_is_numeric_identity(target_type)
                    || self.type_is_char_identity(target_type)
                    || valkyrie_type_is_raw_pointer(target_type)
                    || target_type == "any"
                if !value_castable || !target_castable {
                    self.fail_at_with_arguments(
                        Typecheck,
                        "valkyrie.typecheck.cast",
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
                if !self.type_is_bool_identity(condition_type) {
                    self.fail_at_with_arguments(
                        Typecheck,
                        "valkyrie.typecheck.if_expr_condition",
                        "",
                        [DiagnosticArgument { name: "actual", value: condition_type }],
                        self._current_module,
                        expr.span
                    )
                    return ""
                }
                let if_hint: utf8 = valkyrie_trim_type_text(self._expected_type_hint)
                let then_type: utf8 = self.check_block(then_block, self._expected_type_hint)
                if self._failed {
                    return ""
                }
                if !has_else || else_block < 0 {
                    if self.type_is_unit_identity(then_type) {
                        self.set_expr_type(expr_id, "unit")
                        return "unit"
                    }
                    self.fail_at_with_arguments(
                        Typecheck,
                        "valkyrie.typecheck.if_expr_missing_else",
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
                    # 语句位置的 if-else：无值期望且一侧为 unit 时整体按 unit 处理。
                    if (if_hint.length() == 0 || self.type_is_unit_identity(if_hint))
                        && (self.type_is_unit_identity(then_type) || self.type_is_unit_identity(else_type)) {
                        self.set_expr_type(expr_id, "unit")
                        return "unit"
                    }
                    self.fail_at_with_arguments(
                        Typecheck,
                        "valkyrie.typecheck.if_expr_branch_mismatch",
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
                    "valkyrie.typecheck.missing",
                    "",
                    [],
                    self._current_module,
                    expr.span
                )
                return ""
        }
    }

}
