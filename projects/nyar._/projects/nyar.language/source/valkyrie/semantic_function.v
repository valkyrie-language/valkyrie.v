namespace nyar.language.valkyrie;

using nyar.language.valkyrie;

using std.collection::{ArrayList};
using std.io;
using std.data.text.valkyrie;
using nyar.language.valkyrie.hir;

# Valkyrie 语义分析：跨包符号绑定、泛型实例化、类型检查与 HIR 构造。
# 每个失败仅记录首个诊断；调用方按 stage 判断失败归因。

imply ValkyrieAnalyzer {
    micro find_local(self, name: utf8) -> i32 {
        let mut index: i32 = self._current_locals.length() as i32 - 1
        while index >= 0 {
            if self._current_locals.get((index as usize + 1) as isize).unwrap().name == name {
                return index
            }
            index = index - 1
        }
        return -1
    }

    micro set_expr_type(mut self, expr_id: i32, ty: utf8) -> unit {
        if expr_id < 0 || expr_id as usize >= self._expr_types.length() {
            return
        }
        self._expr_types⁅expr_id as usize⁆ = ty
    }

    micro expr_type(self, expr_id: i32) -> utf8 {
        if expr_id < 0 || expr_id as usize >= self._expr_types.length() {
            return ""
        }
        return self._expr_types⁅expr_id as usize⁆
    }

    micro ast_expr_is_unsuffixed_integer(self, expr_id: i32) -> bool {
        if expr_id < 0 || expr_id as usize >= self._modules⁅self._current_module⁆.expressions.length() {
            return false
        }
        let expr: ValkyrieExpression = self._modules⁅self._current_module⁆.expressions⁅expr_id as usize⁆
        match expr.kind {
            case IntegerLiteral { value }:
                return !valkyrie_has_integer_suffix(value)
            case Unary { op, operand }:
                match op {
                    case Negate:
                        ()
                    else:
                        return false
                }
                return self.ast_expr_is_unsuffixed_integer(operand)
            case Binary { op, left, right }:
                if valkyrie_binary_operator_is_logical(op) || valkyrie_binary_operator_is_comparison(op)
                    || valkyrie_binary_operator_is_range(op) || valkyrie_binary_operator_is_concat(op) {
                    return false
                }
                return self.ast_expr_is_unsuffixed_integer(left) && self.ast_expr_is_unsuffixed_integer(right)
            else:
                return false
        }
    }

    micro ast_expr_is_unsuffixed_float(self, expr_id: i32) -> bool {
        if expr_id < 0 || expr_id as usize >= self._modules⁅self._current_module⁆.expressions.length() {
            return false
        }
        let expr: ValkyrieExpression = self._modules⁅self._current_module⁆.expressions⁅expr_id as usize⁆
        match expr.kind {
            case FloatLiteral { value }:
                return !value.ends_with("f32") && !value.ends_with("f64")
            else:
                return false
        }
    }

    micro normalize_common_type(self, left_id: i32, left_ty: utf8, right_id: i32, right_ty: utf8) -> utf8 {
        if left_ty == right_ty {
            return left_ty
        }
        if valkyrie_type_is_empty_array(left_ty) && right_ty.length() > 0 {
            return right_ty
        }
        if valkyrie_type_is_empty_array(right_ty) && left_ty.length() > 0 {
            return left_ty
        }
        let optional_left: utf8 = self.valkyrie_normalize_optional(left_ty)
        let optional_right: utf8 = self.valkyrie_normalize_optional(right_ty)
        if optional_left == optional_right {
            return optional_left
        }
        let mut resolved_left: utf8 = left_ty
        let mut resolved_right: utf8 = right_ty
        let mut alias_guard: i32 = 0
        while alias_guard < 8 {
            let left_alias: utf8 = self.valkyrie_alias_target(resolved_left)
            if left_alias.length() > 0 {
                resolved_left = left_alias
            }
            let right_alias: utf8 = self.valkyrie_alias_target(resolved_right)
            if right_alias.length() > 0 {
                resolved_right = right_alias
            }
            if left_alias.length() == 0 && right_alias.length() == 0 {
                break
            }
            alias_guard = alias_guard + 1
        }
        if resolved_left == resolved_right {
            return resolved_left
        }
        let left_base_norm: utf8 = self.type_declaration_key(resolved_left)
        let right_base_norm: utf8 = self.type_declaration_key(resolved_right)
        if left_base_norm.length() > 0 && left_base_norm == right_base_norm {
            let left_generic_args: [utf8] = valkyrie_type_arguments(resolved_left)
            let right_generic_args: [utf8] = valkyrie_type_arguments(resolved_right)
            if left_generic_args.length() == 0 || right_generic_args.length() == 0
                || left_generic_args.length() == right_generic_args.length() {
                return resolved_left
            }
        }
        if self.type_is_numeric_identity(left_ty) && self.type_is_numeric_identity(right_ty) {
            if valkyrie_type_is_default_integer(left_ty) && self.ast_expr_is_unsuffixed_integer(left_id) {
                self.set_expr_type(left_id, right_ty)
                return right_ty
            }
            if valkyrie_type_is_default_integer(right_ty) && self.ast_expr_is_unsuffixed_integer(right_id) {
                self.set_expr_type(right_id, left_ty)
                return left_ty
            }
            let resolved_left_numeric: utf8 = self.resolve_transparent_alias(left_ty)
            let resolved_right_numeric: utf8 = self.resolve_transparent_alias(right_ty)
            if resolved_left_numeric == "f32" && resolved_right_numeric == "f64" && self.ast_expr_is_unsuffixed_float(right_id) {
                self.set_expr_type(right_id, left_ty)
                return left_ty
            }
            if resolved_right_numeric == "f32" && resolved_left_numeric == "f64" && self.ast_expr_is_unsuffixed_float(left_id) {
                self.set_expr_type(left_id, right_ty)
                return right_ty
            }
        }
        let left_text_encoding: utf8 = self.type_text_encoding(left_ty)
        if left_text_encoding.length() > 0 && left_text_encoding == self.type_text_encoding(right_ty) {
            return left_text_encoding
        }
        return ""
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

    micro check_block(mut self, block_id: i32, tail_hint: utf8) -> utf8 {
        if block_id < 0 || block_id as usize >= self._modules⁅self._current_module⁆.blocks.length() {
            self.fail_at_with_arguments(
                Typecheck,
                "valkyrie.typecheck.block",
                "",
                [],
                self._current_module,
                ValkyrieSpan { start: 0, stop: 0 }
            )
            return ""
        }
        let block: ValkyrieBlock = self._modules⁅self._current_module⁆.blocks⁅block_id as usize⁆
        let saved_locals: [ValkyrieLocal] = self._current_locals.to_array()
        let mut index: usize = 0
        while index < block.statements.length() && !self._failed {
            self.check_statement(block.statements⁅index⁆)
            index = index + 1
        }
        if self._failed {
            self.restore_locals(saved_locals)
            return ""
        }
        if block.has_tail && block.tail >= 0 {
            let saved_hint: utf8 = self._expected_type_hint
            self._expected_type_hint = tail_hint
            let tail_type: utf8 = self.check_expr(block.tail)
            self._expected_type_hint = saved_hint
            self.restore_locals(saved_locals)
            return tail_type
        }
        self.restore_locals(saved_locals)
        return "unit"
    }
}
