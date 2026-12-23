namespace nyar.language.valkyrie;

using nyar.language.valkyrie;

using std.collection::{ArrayList};
using std.data.text.valkyrie;
using nyar.language.valkyrie.hir;

imply ValkyrieAnalyzer {
    micro check_match_expression(mut self, expr_id: i32, scrutinee: i32, arms: [i32], span: ValkyrieSpan) -> utf8 {
        let module: ValkyrieModule = self._modules⁅self._current_module⁆
        let scrutinee_type: utf8 = self.check_expr(scrutinee)
        if self._failed {
            return ""
        }
        if self.flags_type_exists(scrutinee_type) {
            self.fail_at_with_arguments(
                Typecheck,
                "valkyrie.typecheck.flags_match",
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
                "valkyrie.typecheck.match_empty",
                "",
                [],
                self._current_module,
                span
            )
            return ""
        }
        let saved_locals: [ValkyrieLocal] = self._current_locals.to_array()
        let mut covered: ArrayList<utf8> = ArrayList::new(0)
        let mut has_else: bool = false
        let mut result_type: utf8 = ""
        let mut index: usize = 0
        while index < arms.length() && !self._failed {
            let arm_id: i32 = arms⁅index⁆
            if arm_id < 0 || arm_id as usize >= module.match_arms.length() {
                self.fail_at_with_arguments(
                    Typecheck,
                    "valkyrie.typecheck.match_unknown_arm",
                    "",
                    [],
                    self._current_module,
                    span
                )
                return ""
            }
            let arm: ValkyrieMatchArm = module.match_arms⁅arm_id as usize⁆
            self.restore_locals(saved_locals)
            if arm.pattern < 0 {
                if index + 1 != arms.length() {
                    self.fail_at_with_arguments(
                        Typecheck,
                        "valkyrie.typecheck.match_else_not_last",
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
                        "valkyrie.typecheck.match_unknown_pattern",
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
                    if !self.type_is_bool_identity(guard_type) {
                        self.fail_at_with_arguments(
                            Typecheck,
                            "valkyrie.typecheck.match_guard",
                            "",
                            [DiagnosticArgument { name: "actual", value: guard_type }],
                            self._current_module,
                            arm.span
                        )
                        return ""
                    }
                }
                if !val_pattern_is_literal(pattern) && arm.guard < 0 {
                    covered.push(pattern.text)
                }
            }
            let body_type: utf8 = self.check_expr(arm.body)
            if self._failed {
                return ""
            }
            if index == 0 {
                result_type = body_type
            }
            else if self.type_is_unit_identity(body_type) {
                # 发散分支不约束 match 结果类型
            }
            else if self.type_is_unit_identity(result_type) {
                result_type = body_type
            }
            else {
                let unified: utf8 = self.normalize_common_type(-1, result_type, -1, body_type)
                if result_type != body_type && unified.length() == 0 {
                    self.fail_at_with_arguments(
                        Typecheck,
                        "valkyrie.typecheck.match_arms",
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
        self.restore_locals(saved_locals)
        if self._failed {
            return ""
        }
        if !has_else {
            let enum_variants: [utf8] = self.enum_declaration_variants(scrutinee_type)
            let mut enum_variant_index: usize = 0
            while enum_variant_index < enum_variants.length() {
                if valkan_text_list_index(covered, enum_variants⁅enum_variant_index⁆) < 0 {
                    self.fail_at_with_arguments(
                        Typecheck,
                        "valkyrie.typecheck.match_non_exhaustive",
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
                if valkan_text_list_index(covered, unite_variants⁅unite_variant_index⁆.name) < 0 {
                    self.fail_at_with_arguments(
                        Typecheck,
                        "valkyrie.typecheck.match_non_exhaustive",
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
        if valkyrie_type_is_default_integer(result_type) && self.type_is_integer_identity(self._expected_type_hint) {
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
        if self.type_text_encoding(ty).length() > 0 || self.type_is_char_identity(ty) {
            return true
        }
        if text == "true" || text == "false" {
            return self.type_is_bool_identity(ty)
        }
        let dot_index: i32 = valkyrie_last_separator_index(text)
        let float_like: bool = dot_index >= 0 || text.ends_with("f32") || text.ends_with("f64")
        if self.type_is_integer_identity(ty) {
            if float_like {
                return false
            }
            if valkyrie_has_integer_suffix(text) {
                return valkyrie_integer_literal_type(text) == self.resolve_transparent_alias(ty)
            }
            return true
        }
        if self.type_is_float_identity(ty) {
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
                        "valkyrie.typecheck.pattern_literal",
                        "",
                        [
                            DiagnosticArgument { name: "literal", value: pattern.text },
                            DiagnosticArgument { name: "type", value: scrutinee_type }
                        ],
                        self._current_module,
                        span
                    )
                    return
                }
                # 字面量模式携带被匹配类型的声明身份，供 HIR/MIR 按编码身份降低（01 §5.4）。
                if pattern_id >= 0 && pattern_id < self._pattern_types.length() as i32 {
                    let trimmed_scrutinee: utf8 = valkyrie_trim_type_text(scrutinee_type)
                    let resolved_scrutinee: utf8 = self.resolve_transparent_alias(trimmed_scrutinee)
                    if resolved_scrutinee.length() > 0 && resolved_scrutinee != trimmed_scrutinee {
                        # 透明别名按最终类型记录，避免 MIR 把字符/文本字面量误降成整数或其他类型。
                        self._pattern_types⁅pattern_id as usize⁆ = resolved_scrutinee
                    }
                    else {
                        let pattern_key: utf8 = self.type_declaration_key(scrutinee_type)
                        if pattern_key.length() > 0 {
                            self._pattern_types⁅pattern_id as usize⁆ = pattern_key
                        }
                    }
                }
                return
            case VariantName | VariantPositional | VariantRecord:
                ()
        }
        let scrutinee_base: utf8 = valkyrie_type_base(scrutinee_type)
        let base_type: utf8 = valkyrie_type_last_segment(scrutinee_base)
        # 被匹配表达式的类型已经结算：带限定路径时先按完整路径定位枚举声明，
        # 不能截成末段再按当前文件导入的短名重查（01 §4.17）。
        let mut enum_lookup: utf8 = base_type
        if self.type_declaration_key(scrutinee_base).length() > 0 {
            enum_lookup = scrutinee_base
        }
        if self.enum_type_exists(enum_lookup) {
            if !val_pattern_is_variant_name(pattern) {
                self.fail_at_with_arguments(
                    Typecheck,
                    "valkyrie.typecheck.pattern_variant_binding",
                    "",
                    [DiagnosticArgument { name: "variant", value: pattern.text }],
                    self._current_module,
                    span
                )
                return
            }
            if !self.enum_has_variant(enum_lookup, pattern.text) {
                self.fail_at_with_arguments(
                    Typecheck,
                    "valkyrie.typecheck.pattern_unknown_variant",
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
        let mut unite_lookup: utf8 = base_type
        if self.type_declaration_key(scrutinee_base).length() > 0 {
            unite_lookup = scrutinee_base
        }
        if !self.unite_has_variant(unite_lookup, pattern.text) {
            self.fail_at_with_arguments(
                Typecheck,
                "valkyrie.typecheck.pattern_unknown_variant",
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
                "valkyrie.typecheck.pattern",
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
            self._current_locals.push(ValkyrieLocal {
                name: pattern.bindings⁅binding_index⁆,
                ty: layout.binding_types⁅binding_index⁆,
                is_mutable: false
            })
            binding_index = binding_index + 1
        }
    }
}
