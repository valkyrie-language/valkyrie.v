namespace nyar.language.valkyrie;

using nyar.language.valkyrie;

using std.collection::{ArrayList};
using std.io;
using std.data.text.valkyrie;
using nyar.language.valkyrie.hir;
using nyar.language.valkyrie.type_table;
using std.types.{Some, None, Option};

micro valkyrie_type_syntax(ty: utf8) -> ValkyrieCheckedType {
    return ValkyrieCheckedType { syntax: ty, identity: None }
}

# Valkyrie 语义分析：跨包符号绑定、泛型实例化、类型检查与 HIR 构造。
# 每个失败仅记录首个诊断；调用方按 stage 判断失败归因。

imply ValkyrieAnalyzer {
    micro expected_signature(mut self, projected: Option<TypeId>) -> Option<TypeId> {
        let mut expected: Option<TypeId> = projected
        if expected.is_none() && self._expected_type_hint.length() > 0 { expected = Some(self.hir_type_id(self._expected_type_hint)) }
        if expected.is_some() && type_table_function(self._hir_types, expected.unwrap()).is_some() { return expected }
        return None
    }

    # Construct identity from bound children. Text is only a diagnostic rendering.
    micro checked_signature(mut self, decl: ValkyrieFunction, parameters: [TypeId], result: TypeId) -> ValkyrieCheckedType {
        if decl.parameters.length() != parameters.length() { return valkyrie_type_syntax("") }
        let mut positions: ArrayList<u32> = ArrayList::new(0)
        let mut children: ArrayList<u32> = ArrayList::new(parameters.length() + 1)
        let mut display: utf8 = "micro("
        let mut index: usize = 0
        while index < parameters.length() {
            if index != 0 { display = display ++ "," }
            if decl.parameters⁅index⁆.is_mutable {
                positions.push(index as u32)
                display = display ++ "mut "
            }
            display = display ++ type_table_display(self._hir_types, parameters⁅index⁆)
            children.push(parameters⁅index⁆.value)
            index = index + 1
        }
        children.push(result.value)
        display = display ++ ")->" ++ type_table_display(self._hir_types, result)
        let id: TypeId = type_table_intern(self._hir_types, TypeRecord {
            kind: TypeKind::Function, declaration: TypeDeclId { value: 0 }, child_ids: children.to_array(),
            writable_params: positions.to_array(), tuple_labels: [], mutable: false, parameter_index: 0, binder_kind: TypeDeclaration,
            binder_id: 0, unknown_token: 0, display: display
        })
        if !type_table_is_closed(self._hir_types, id) { return valkyrie_type_syntax("") }
        return ValkyrieCheckedType { syntax: display, identity: Some(id) }
    }

    micro find_local(self, name: utf8) -> i32 {
        let mut index: i32 = self._current_locals.length() as i32 - 1
        while index >= 0 {
            if self._current_locals⁅index as usize⁆.name == name {
                return index
            }
            index = index - 1
        }
        return -1
    }

    micro set_expr_type(mut self, expr_id: i32, ty: utf8) -> unit {
        self.set_checked_type(expr_id, valkyrie_type_syntax(ty))
    }

    micro checked_id(mut self, ty: ValkyrieCheckedType) -> TypeId {
        match ty.identity {
            case Some(id): return id
            case None: return self.hir_type_id(ty.syntax)
        }
    }

    # Retain the identity from this declaration scope. An alias may impose
    # obligations that are not present on its expanded target.
    micro body_annotation(mut self, syntax: utf8, span: ValkyrieSpan) -> ValkyrieCheckedType {
        if self._applications.constrained && syntax.length() > 0 {
            self.check_alias_uses(syntax, self._current_module, self._substitution, DeclarationSite { source: self._current_module, span: span })
        }
        return ValkyrieCheckedType { syntax: syntax, identity: Some(self.hir_type_id(syntax)) }
    }

    micro compatible_checked(mut self, expected: ValkyrieCheckedType, actual: ValkyrieCheckedType) -> bool {
        self._prof_types_count = self._prof_types_count + 1
        let left: TypeId = self.checked_id(expected)
        let right: TypeId = self.checked_id(actual)
        return left.value == right.value && type_table_is_closed(self._hir_types, left)
    }

    micro set_checked_type(mut self, expr_id: i32, ty: ValkyrieCheckedType) -> unit {
        if expr_id < 0 || expr_id as usize >= self._expr_types.length() { return }
        let previous: ValkyrieCheckedType = self._expr_types⁅expr_id as usize⁆
        if previous.syntax.length() > 0 || previous.identity.is_some() {
            if !self.compatible_checked(previous, ty) {
                self.fail_at_with_arguments(Typecheck, "valkyrie.typecheck.expression_retyped", "", [
                    DiagnosticArgument { name: "first", value: previous.syntax },
                    DiagnosticArgument { name: "second", value: ty.syntax }
                ], self._current_module, self.span_of_expr(expr_id))
            }
            return
        }
        self.check_value_application(ty, self.span_of_expr(expr_id))
        self._expr_types⁅expr_id as usize⁆ = ty
    }

    micro checked_expr(self, expr_id: i32) -> ValkyrieCheckedType {
        if expr_id < 0 || expr_id as usize >= self._expr_types.length() { return valkyrie_type_syntax("") }
        return self._expr_types⁅expr_id as usize⁆
    }

    micro checked_result(self, expr_id: i32, syntax: utf8) -> ValkyrieCheckedType {
        return ValkyrieCheckedType { syntax: syntax, identity: self.checked_expr(expr_id).identity }
    }

    micro expr_type(self, expr_id: i32) -> utf8 {
        return self.checked_expr(expr_id).syntax
    }

    micro checked_truth(mut self, ty: ValkyrieCheckedType) -> bool {
        let id: TypeId = self.checked_id(ty)
        return type_table_is_bool(self._hir_types, id)
    }

    # No value reaches the join. No literal declaration is needed here.
    micro no_block_value(mut self) -> ValkyrieCheckedType {
        return ValkyrieCheckedType { syntax: "", identity: Some(self.hir_type_id("")) }
    }

    micro check_value_block(mut self, block_id: i32, tail_hint: utf8, projected: Option<TypeId>) -> ValkyrieCheckedType {
        let result: ValkyrieCheckedType = self.check_bound_block(block_id, ValkyrieCheckedType { syntax: tail_hint, identity: projected })
        if self._failed { return result }
        let module: ValkyrieBodySyntax = self._body
        let block: ValkyrieBlock = module.blocks⁅block_id as usize⁆
        if block.has_tail || self.block_exits(module, block_id) { return result }
        # A reachable block without a tail supplies the same value as ().
        let empty: ValkyrieCheckedType = self.foundation_type(self._hir_types.unit_values)
        if empty.identity.is_none() {
            self.fail_at_with_arguments(Typecheck, "valkyrie.typecheck.literal_domain", "", [], self._current_module, block.span)
        }
        return empty
    }

    micro pending_number(self, expr_id: i32) -> bool {
        if expr_id < 0 || expr_id as usize >= self._body.expressions.length()
            || self.checked_expr(expr_id).identity.is_some() || self.expr_type(expr_id).length() > 0 { return false }
        let expr: ValkyrieExpression = self._body.expressions⁅expr_id as usize⁆
        match expr.kind {
            case IntegerLiteral { value }: return !valkyrie_has_integer_suffix(value)
            case FloatLiteral { value }: return valkyrie_float_suffix(value).length() == 0
            else: return false
        }
    }

    micro check_with_hint(mut self, expr_id: i32, hint: utf8) -> utf8 {
        let saved: utf8 = self._expected_type_hint
        self._expected_type_hint = hint
        let ty: utf8 = self.check_expr(expr_id)
        self._expected_type_hint = saved
        return ty
    }

    micro try_constant_type(mut self, path: utf8) -> utf8 {
        self._prof_const_count = self._prof_const_count + 1
        return self.try_constant_type_impl(path)
    }

    micro try_constant_type_impl(self, path: utf8) -> utf8 {
        let normalized: utf8 = valkyrie_normalize_separators(path)
        let last: utf8 = valkyrie_last_segment_after_dot(normalized)
        let mut matches: i32 = 0
        let mut found_type: utf8 = ""
        let mut index: usize = 0
        while index < self._constant_names.length() {
            let name: utf8 = self._constant_names⁅index⁆
            let name_matches: bool = name == normalized
                || (valkyrie_last_separator_index(normalized) < 0 && valkyrie_last_segment_after_dot(name) == last)
            if name_matches {
                matches = matches + 1
                found_type = self._constant_types⁅index⁆
            }
            index = index + 1
        }
        if matches == 1 {
            return found_type
        }
        return ""
    }

    micro return_constraint(self) -> ValkyrieCheckedType {
        match self._current_return_type {
            case Some(ty): return ty
            case None: return valkyrie_type_syntax("")
        }
    }

    micro constrain_return(mut self, actual: ValkyrieCheckedType, span: ValkyrieSpan) -> unit {
        if self._failed { return }
        match self._current_return_type {
            case None:
                let id: TypeId = self.checked_id(actual)
                if type_table_is_closed(self._hir_types, id) {
                    self._current_return_type = Some(ValkyrieCheckedType { syntax: actual.syntax, identity: Some(id) })
                    return
                }
                self.fail_at_with_arguments(Typecheck, "valkyrie.typecheck.unknown_return_type", "",
                    [DiagnosticArgument { name: "type", value: actual.syntax }], self._current_module, span)
            case Some(expected):
                if !self.compatible_checked(expected, actual) {
                    self.fail_at_with_arguments(Typecheck, "valkyrie.typecheck.return_mismatch", "", [
                        DiagnosticArgument { name: "expected", value: expected.syntax },
                        DiagnosticArgument { name: "actual", value: actual.syntax }
                    ], self._current_module, span)
                }
        }
    }

    micro constrain_empty_return(mut self, span: ValkyrieSpan) -> unit {
        match self._current_return_type {
            case Some(expected):
                if !self.checked_unit(expected) {
                    self.fail_at_with_arguments(Typecheck, "valkyrie.typecheck.return_missing", "",
                        [DiagnosticArgument { name: "expected", value: expected.syntax }], self._current_module, span)
                }
            case None:
                let unit_value: ValkyrieCheckedType = self.foundation_type(self._hir_types.unit_values)
                if unit_value.identity.is_none() {
                    self.fail_at_with_arguments(Typecheck, "valkyrie.typecheck.literal_domain", "", [], self._current_module, span)
                    return
                }
                self.constrain_return(unit_value, span)
        }
    }

    micro check_statement_block(mut self, block_id: i32) -> unit {
        let ignored: ValkyrieCheckedType = self.check_block_contents(block_id, None)
    }

    micro checked_unit(mut self, ty: ValkyrieCheckedType) -> bool {
        let id: TypeId = self.checked_id(ty)
        return type_table_is_unit(self._hir_types, id)
    }

    micro check_bound_block(mut self, block_id: i32, tail: ValkyrieCheckedType) -> ValkyrieCheckedType {
        return self.check_block_contents(block_id, Some(tail))
    }

    micro check_block_contents(mut self, block_id: i32, result: Option<ValkyrieCheckedType>) -> ValkyrieCheckedType {
        if block_id < 0 || block_id as usize >= self._body.blocks.length() {
            self.fail_at_with_arguments(
                Typecheck,
                "valkyrie.typecheck.block",
                "",
                [],
                self._current_module,
                ValkyrieSpan { start: 0, stop: 0 }
            )
            return valkyrie_type_syntax("")
        }
        let block: ValkyrieBlock = self._body.blocks⁅block_id as usize⁆
        let saved_locals: usize = self._current_locals.length()
        let outer_hint: utf8 = self._expected_type_hint
        self.clear_expected_type_hint()
        let mut index: usize = 0
        while index < block.statements.length() && !self._failed {
            self.check_statement(block.statements⁅index⁆)
            index = index + 1
        }
        self._expected_type_hint = outer_hint
        if self._failed {
            self._current_locals.truncate(saved_locals)
            return valkyrie_type_syntax("")
        }
        if block.has_tail && block.tail >= 0 {
            match result {
                case Some(tail):
                    let tail_type: utf8 = self.check_bound_argument(block.tail, tail.syntax, tail.identity)
                    self._current_locals.truncate(saved_locals)
                    return self.checked_result(block.tail, tail_type)
                case None: self.check_discarded_expr(block.tail)
            }
        }
        self._current_locals.truncate(saved_locals)
        return self.no_block_value()
    }
}
