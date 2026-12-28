namespace nyar.language.valkyrie;

using nyar.language.valkyrie;

using std.collection::{ArrayList};
using std.data.text.valkyrie;
using nyar.language.valkyrie.hir;
using nyar.language.valkyrie.type_table;
using std.types.{Option, Some, None};

imply ValkyrieAnalyzer {
    micro function_value_signature(mut self, symbol: ValkyrieFunctionSymbol) -> ValkyrieCheckedType {
        let signature: OpenSignature = self.candidate_signature(symbol, None)
        let decl: ValkyrieFunction = self._modules⁅symbol.module_index⁆.functions⁅symbol.function_index⁆
        return self.checked_signature(decl, signature.parameters, signature.result)
    }

    micro bind_named_function_value(mut self, expr_id: i32, path: utf8, expected: Option<TypeId>) -> utf8 {
        let normalized: utf8 = valkyrie_normalize_separators(path)
        let separator: i32 = valkyrie_last_separator_index(normalized)
        let name: utf8 = if separator >= 0 { normalized.slice(separator as usize + 1, normalized.length() - separator as usize - 1) } else { normalized }
        let prefix: utf8 = if separator > 0 { normalized.slice(0, separator as usize) } else { "" }
        let mut selected: Option<DeclarationId> = None
        let mut selected_signature: ValkyrieCheckedType = valkyrie_type_syntax("")
        let mut mismatch: utf8 = ""
        let mut selected_in_package: bool = false
        let mut ambiguous: bool = false
        let mut cursor: i64 = self._symbol_index.lookup(name)
        while cursor >= 0 {
            let symbol_index: usize = cursor as usize
            cursor = self._symbol_next⁅symbol_index⁆
            let symbol: ValkyrieFunctionSymbol = self._symbols⁅symbol_index⁆
            if symbol.name != name || symbol.owner_type.length() > 0 || symbol.has_self || symbol.type_parameters.length() > 0 {
                continue
            }
            let visible: bool = if prefix.length() > 0 {
                self.symbol_allowed_for_qualified(symbol, self._current_module, prefix)
            }
            else {
                self.symbol_allowed_for_unqualified(symbol, self._current_module)
            }
            if !visible {
                continue
            }
            let declaration: ValkyrieFunction = self._modules⁅symbol.module_index⁆.functions⁅symbol.function_index⁆
            if declaration.is_lambda || symbol.declaration_id < 0 || !self.method_candidate_has_form(symbol, Ordinary) {
                continue
            }
            let signature: ValkyrieCheckedType = self.function_value_signature(symbol)
            if signature.identity.is_none() { continue }
            if expected.is_some() && expected.unwrap().value != signature.identity.unwrap().value {
                if mismatch.length() == 0 { mismatch = signature.syntax }
                else { mismatch = path }
                continue
            }
            let in_package: bool = prefix.length() == 0 && self.same_package(symbol.module_index, self._current_module)
            if selected.is_none() || (in_package && !selected_in_package) {
                selected = Some(DeclarationId { index: symbol.declaration_id as usize })
                selected_signature = signature
                selected_in_package = in_package
                ambiguous = false
            }
            else if in_package == selected_in_package {
                ambiguous = true
            }
        }
        if ambiguous {
            self.fail_at_with_arguments(
                Typecheck,
                "valkyrie.typecheck.ambiguous_call",
                "",
                [DiagnosticArgument { name: "callee", value: path }],
                self._current_module,
                self.span_of_expr(expr_id)
            )
            return ""
        }
        if selected.is_some() {
            let id: DeclarationId = selected.unwrap()
            self._function_value_declarations⁅expr_id as usize⁆ = Some(id)
            self._demand.request(id)
            self.set_checked_type(expr_id, selected_signature)
        }
        else if mismatch.length() > 0 {
            self.fail_at_with_arguments(Typecheck, "valkyrie.typecheck.initialization_mismatch", "", [
                DiagnosticArgument {name: "expected", value: type_table_display(self._hir_types, expected.unwrap())},
                DiagnosticArgument {name: "actual", value: mismatch}
            ], self._current_module, self.span_of_expr(expr_id))
        }
        return selected_signature.syntax
    }

    micro check_expr(mut self, expr_id: i32) -> utf8 {
        return self.check_expr_expected(expr_id, None)
    }

    micro check_expr_expected(mut self, expr_id: i32, projected: Option<TypeId>) -> utf8 {
        let module: ValkyrieBodySyntax = self._body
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
                return self.check_integer_literal(expr_id, value, expr.span, self._expected_type_hint, None)
            case FloatLiteral { value }:
                return self.check_float_literal(expr_id, value, expr.span, self._expected_type_hint, None)
            case StringLiteral { value, quote, quote_prefix, template }:
                let hint: utf8 = valkyrie_trim_type_text(self._expected_type_hint)
                let mut expected: Option<TypeId> = projected
                if expected.is_none() && hint.length() > 0 { expected = Some(self.hir_type_id(hint)) }
                let is_char: bool = expected.is_some() && type_table_is_char(self._hir_types, expected.unwrap())
                let is_text: bool = expected.is_some() && type_table_is_utf8(self._hir_types, expected.unwrap())
                let wants_char: bool = quote_prefix == "b" || is_char || (!is_text && !template && quote == '\u0027')
                if wants_char {
                    if template || value.length() != 1 as usize {
                        self.fail_at_with_arguments(
                            Typecheck,
                            "valkyrie.typecheck.char_literal",
                            "character literal must encode exactly one Unicode scalar value",
                            [
                                DiagnosticArgument { name: "quote_prefix", value: quote_prefix },
                                DiagnosticArgument { name: "hint", value: hint },
                                DiagnosticArgument { name: "value", value: value }
                            ],
                            self._current_module,
                            expr.span
                        )
                        return ""
                    }
                    if is_char { return self.finish_literal(expr_id, ValkyrieCheckedType { syntax: hint, identity: expected }) }
                    return self.finish_literal(expr_id, self.foundation_type(self._hir_types.characters))
                }
                self.request_utf8_boundary(self._current_module, false)
                if is_text { return self.finish_literal(expr_id, ValkyrieCheckedType { syntax: hint, identity: expected }) }
                return self.finish_literal(expr_id, self.foundation_type(self._hir_types.utf8_values))
            case BoolLiteral { value }:
                return self.finish_literal(expr_id, self.foundation_type(self._hir_types.truth))
            case UnitLiteral:
                return self.finish_literal(expr_id, self.foundation_type(self._hir_types.unit_values))
            case NullLiteral:
                return self.finish_literal(expr_id, self.foundation_type(self._hir_types.null_values))
            case Name { path, applied_types }:
                if applied_types.length() > 0 || !valkyrie_function_form_is_ordinary(expr.form) {
                    self.fail_at_with_arguments(Typecheck, "valkyrie.typecheck.call_target_invalid", "", [], self._current_module, expr.span)
                    return ""
                }
                let local_index: i32 = self.find_local(path)
                if local_index >= 0 {
                    self.bind_local_use(expr_id, local_index as usize)
                    let ty: ValkyrieCheckedType = self._current_locals⁅local_index as usize⁆.ty
                    self.set_checked_type(expr_id, ty)
                    return ty.syntax
                }
                let constant_type: utf8 = self.try_constant_type(path)
                if constant_type.length() > 0 {
                    self.set_expr_type(expr_id, constant_type)
                    return constant_type
                }
                let bare_variant: utf8 = self.try_bare_variant(expr_id, path, projected)
                if bare_variant.length() > 0 {
                    return bare_variant
                }
                let normalized_enum_path: utf8 = valkyrie_normalize_separators(path)
                let enum_sep: i32 = valkyrie_last_separator_index(normalized_enum_path)
                if enum_sep > 0 {
                    let flags_path: utf8 = normalized_enum_path.slice(0, enum_sep as usize)
                    let member_name: utf8 = normalized_enum_path.slice(enum_sep as usize + 1, normalized_enum_path.length() - enum_sep as usize - 1)
                    match self.flag_declaration(flags_path) {
                        case Some(owner): return self.bind_flag_read(expr_id, owner, member_name)
                        case None: ()
                    }
                }
                if enum_sep > 0 {
                    let enum_path: utf8 = normalized_enum_path.slice(0, enum_sep as usize)
                    let variant_name: utf8 = normalized_enum_path.slice(enum_sep as usize + 1, normalized_enum_path.length() - enum_sep as usize - 1)
                    if self.enum_type_exists(enum_path) {
                        return self.bind_enum_member(expr_id, enum_path, variant_name)
                    }
                }
                let expected: Option<TypeId> = self.expected_signature(projected)
                let function_value_type: utf8 = self.bind_named_function_value(expr_id, path, expected)
                if self._failed || function_value_type.length() > 0 {
                    return function_value_type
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
            case PrefixCall { spelling, operator_span, operand }:
                return self.check_member_call(expr_id, -1, operand, spelling, [], operator_span, Prefix, projected)
            case InfixCall { spelling, operator_span, left, right }:
                return self.check_member_call(expr_id, -1, left, spelling, [right], operator_span, Infix, projected)
            case Call { callee, arguments }:
                return self.check_call(expr_id, callee, arguments, projected)
            case LocaleRef { key, arguments }:
                let mut argument_index: usize = 0
                while argument_index < arguments.length() && !self._failed {
                    let ignored: utf8 = self.check_with_hint(arguments⁅argument_index⁆, "")
                    argument_index = argument_index + 1
                }
                if self._failed {
                    return ""
                }
                return self.finish_literal(expr_id, self.foundation_type(self._hir_types.utf8_values))
            case Field { object, field }:
                if !valkyrie_function_form_is_ordinary(expr.form) {
                    self.fail_at_with_arguments(Typecheck, "valkyrie.typecheck.call_target_invalid", "", [], self._current_module, expr.span)
                    return ""
                }
                let object_id: i32 = object
                if object_id >= 0 && object_id < module.expressions.length() as i32 {
                    let object_expr: ValkyrieExpression = module.expressions⁅object_id as usize⁆
                    match object_expr.kind {
                        case Name { path, applied_types }:
                            if self.find_local(path) < 0 && self.enum_type_exists(path) {
                                return self.bind_enum_member(expr_id, path, field)
                            }
                        else:
                            ()
                    }
                }
                let object_type: utf8 = self.check_with_hint(object_id, "")
                if self._failed {
                    return ""
                }
                match self.bind_struct_field(self.checked_result(object_id, object_type), field) {
                    case Some(bound):
                        self.record_field_projection(expr_id, bound)
                        return bound.field_type.syntax
                    case None:
                        ()
                }
                let owner: TypeId = self.checked_id(self.checked_result(object_id, object_type))
                match self.bind_tuple_position(expr_id, owner, field) {
                    case Some(child): return child.syntax
                    case None: return self.zero_arg_property_type(expr_id, object_id, object_type, field)
                }
            case Deref { value, mutable }:
                let pointer_type: utf8 = self.resolve_transparent_alias(self.check_with_hint(value, ""))
                if self._failed {
                    return ""
                }
                if !self.type_shape_is_pointer(pointer_type) {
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
                if mutable && !self.type_mutable_of(pointer_type) {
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
                let pointee_type: utf8 = valkyrie_pointer_pointee(pointer_type)
                self.set_expr_type(expr_id, pointee_type)
                return pointee_type
            case Index { object, index, cardinal }:
                let spelling: utf8 = if cardinal { "⁅ ⁆" } else { "[ ]" }
                return self.check_member_call(expr_id, -1, object, spelling, [index], expr.span, Suffix, projected)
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
                let source: TypeId = self.checked_id(self.checked_result(value, value_type))
                let target: TypeId = self.hir_type_id(target_type)
                let mut permitted: bool = type_table_explicit_cast(self._hir_types, source, target)
                if !permitted && type_table_is_closed(self._hir_types, source)
                    && type_table_data_pointer(self._hir_types, target).is_some()
                    && type_table_is_integer(self._hir_types, source) {
                    match module.expressions⁅value as usize⁆.kind {
                        case IntegerLiteral { value: spelling }:
                            match self._literals.integer_value(value, spelling) {
                                case Some(magnitude): permitted = magnitude.bit_length == 0
                                case None: ()
                            }
                        else: ()
                    }
                }
                if !permitted {
                    self.fail_at_with_arguments(
                        Typecheck,
                        "valkyrie.typecheck.cast",
                        "",
                        [
                            DiagnosticArgument { name: "from", value: type_table_display(self._hir_types, source) },
                            DiagnosticArgument { name: "to", value: target_type }
                        ],
                        self._current_module,
                        expr.span
                    )
                    return ""
                }
                self.set_checked_type(expr_id, ValkyrieCheckedType { syntax: target_type, identity: Some(target) })
                return target_type
            case StructLiteral { type_name, field_names, field_values }:
                return self.check_struct_literal(expr_id, type_name, field_names, field_values, expr.span, projected)
            case ArrayLiteral { elements }:
                return self.check_array_literal(expr_id, elements, expr.span, projected)
            case TupleLiteral { elements }:
                return self.check_tuple_literal(expr_id, elements, projected)
            case Lambda { function_index }:
                let expected: Option<TypeId> = self.expected_signature(projected)
                self.check_lambda_body(function_index, expected)
                if self._failed { return "" }
                let closure_type: ValkyrieCheckedType = self.lambda_expression_type(function_index)
                self.set_checked_type(expr_id, closure_type)
                return closure_type.syntax
            case BlockExpr { block }:
                let block_type: ValkyrieCheckedType = self.check_value_block(block, self._expected_type_hint, projected)
                if self._failed {
                    return ""
                }
                self.set_checked_type(expr_id, block_type)
                return block_type.syntax
            case IfExpr { condition, then_block, has_else, else_block }:
                let condition_type: utf8 = self.check_with_hint(condition, "")
                if self._failed {
                    return ""
                }
                if !self.checked_truth(self.checked_result(condition, condition_type)) {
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
                let then_type: ValkyrieCheckedType = self.check_value_block(then_block, self._expected_type_hint, projected)
                if self._failed {
                    return ""
                }
                if !has_else || else_block < 0 {
                    let then_id: TypeId = self.checked_id(then_type)
                    if type_table_is_unit(self._hir_types, then_id) {
                        self.set_checked_type(expr_id, then_type)
                        return then_type.syntax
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
                let else_type: ValkyrieCheckedType = self.check_value_block(else_block, self._expected_type_hint, projected)
                if self._failed {
                    return ""
                }
                if self.block_exits(module, then_block) {
                    self.set_checked_type(expr_id, else_type)
                    return else_type.syntax
                }
                if self.block_exits(module, else_block) {
                    self.set_checked_type(expr_id, then_type)
                    return then_type.syntax
                }
                if !self.compatible_checked(then_type, else_type) {
                    self.fail_at_with_arguments(
                        Typecheck,
                        "valkyrie.typecheck.if_expr_branch_mismatch",
                        "",
                        [
                            DiagnosticArgument { name: "first", value: then_type.syntax },
                            DiagnosticArgument { name: "second", value: else_type.syntax }
                        ],
                        self._current_module,
                        expr.span
                    )
                    return ""
                }
                self.set_checked_type(expr_id, then_type)
                return then_type.syntax
            case MatchExpr { scrutinee, arms }:
                let context: ValkyrieCheckedType = ValkyrieCheckedType { syntax: self._expected_type_hint, identity: projected }
                return self.check_match_expression(expr_id, scrutinee, arms, expr.span, Some(context))
            case Interpolation { segments }:
                self.fail_at_with_arguments(Typecheck, "valkyrie.typecheck.interpolation_not_desugared", "", [], self._current_module, expr.span)
                return ""
            case InterpolationHole { value }:
                # 语言层展开后仅保留未被引用的插值洞记录；按内部表达式定型，避免孤儿槽阻断整模块检查。
                let hole_type: utf8 = self.check_expr(value)
                self.set_checked_type(expr_id, self.checked_result(value, hole_type))
                return hole_type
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
