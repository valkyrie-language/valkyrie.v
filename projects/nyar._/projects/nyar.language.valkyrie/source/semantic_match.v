namespace nyar.language.valkyrie;

using nyar.language.valkyrie;
using nyar.analysis.integer.{nonnegative_integer};

using std.collection::{ArrayList, HashMap};
using std.data.text.valkyrie;
using std.types.{Option, Some, None, Fine, Fail};
using nyar.analysis.integer.{integer_magnitude_fits};
using nyar.analysis.floating.{DecimalInput, FloatingDomain, round_decimal};
using nyar.language.valkyrie.hir;
using nyar.language.valkyrie.type_table;

imply ValkyrieAnalyzer {
    micro check_match_expression(mut self, expr_id: i32, scrutinee: i32, arms: [i32], span: ValkyrieSpan, context: Option<ValkyrieCheckedType>) -> utf8 {
        let module: ValkyrieBodySyntax = self._body
        let scrutinee_type: utf8 = self.check_with_hint(scrutinee, "")
        if self._failed {
            return ""
        }
        let subject: TypeId = self.checked_id(self.checked_result(scrutinee, scrutinee_type))
        let operand: ValkyrieCheckedType = ValkyrieCheckedType { syntax: scrutinee_type, identity: Some(subject) }
        let mut members: ArrayList<utf8> = ArrayList::new(0)
        let mut flags: bool = false
        if type_table_is_closed(self._hir_types, subject) && type_table_kind_is_nominal(self._hir_types, subject) {
            let declaration: TypeDeclId = self._hir_types.records⁅subject.value as usize⁆.declaration
            let entry: ValkyrieTypeIndexEntry = self._type_entries⁅declaration.value as usize⁆
            let source: ValkyrieModule = self._modules⁅entry.module_index⁆
            flags = type_declaration_is_flag(entry.kind)
            if type_declaration_is_enum(entry.kind) {
                let names: [utf8] = source.enum_declarations⁅entry.decl_index⁆.variants
                while members.length() < names.length() { members.push(names⁅members.length()⁆) }
            } else if type_declaration_is_unite(entry.kind) {
                let variants: [ValkyrieVariant] = source.unites⁅entry.decl_index⁆.variants
                while members.length() < variants.length() { members.push(variants⁅members.length()⁆.name) }
            }
        }
        if flags {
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
        let saved_locals: usize = self._current_locals.length()
        let mut previous_body: Option<i32> = None
        let mut covered: ArrayList<bool> = ArrayList::new(members.length())
        while covered.length() < members.length() { covered.push(false) }
        let mut has_else: bool = false
        let mut result_type: Option<ValkyrieCheckedType> = None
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
            # Alternatives of one arm share a guard and a body syntax node. Bind
            # them once, with every incoming pattern writing the same slots.
            let alternative: bool = previous_body.is_some() && previous_body.unwrap() == arm.body
            previous_body = Some(arm.body)
            if !alternative { self._current_locals.truncate(saved_locals) }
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
                if alternative && self._current_locals.length() != saved_locals + pattern.bindings.length() {
                    self.fail_at_with_arguments(Typecheck, "valkyrie.typecheck.inconsistent_pattern_bindings", "", [], self._current_module, arm.span)
                    return ""
                }
                self.check_match_pattern(arm.pattern, pattern, operand, arm.span, alternative, saved_locals)
                if self._failed {
                    return ""
                }
                if !alternative && arm.guard >= 0 {
                    let guard_type: utf8 = self.check_with_hint(arm.guard, "")
                    if self._failed {
                        return ""
                    }
                    if !self.checked_truth(self.checked_result(arm.guard, guard_type)) {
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
                if arm.guard < 0 {
                    if valkyrie_pattern_is_wildcard(pattern) { has_else = true }
                    match self._pattern_variants⁅arm.pattern as usize⁆ {
                        case Some(bound): covered⁅bound.variant.index as usize⁆ = true
                        case None: ()
                    }
                }
            }
            if alternative {
                index = index + 1
                continue
            }
            let expected: ValkyrieCheckedType = match context {
                case Some(hint): hint
                case None:
                    self.check_discarded_expr(arm.body)
                    if self._failed { return "" }
                    index = index + 1
                    continue
            }
            let body_type: utf8 = self.check_bound_argument(arm.body, expected.syntax, expected.identity)
            if self._failed {
                return ""
            }
            if self.expression_exits(module, arm.body) {
                index = index + 1
                continue
            }
            let checked: ValkyrieCheckedType = self.checked_result(arm.body, body_type)
            if result_type.is_none() {
                result_type = Some(checked)
            }
            else {
                if !self.compatible_checked(result_type.unwrap(), checked) {
                    self.fail_at_with_arguments(
                        Typecheck,
                        "valkyrie.typecheck.match_arms",
                        "",
                        [
                            DiagnosticArgument { name: "first", value: result_type.unwrap().syntax },
                            DiagnosticArgument { name: "second", value: body_type }
                        ],
                        self._current_module,
                        arm.span
                    )
                    return ""
                }
            }
            index = index + 1
        }
        self._current_locals.truncate(saved_locals)
        if self._failed {
            return ""
        }
        if !has_else {
            if covered.length() == 0 {
                self.fail_at_with_arguments(Typecheck, "valkyrie.typecheck.match_requires_default", "", [], self._current_module, span)
                return ""
            }
            let mut member: usize = 0
            while member < covered.length() {
                if !covered⁅member⁆ {
                    self.fail_at_with_arguments(Typecheck, "valkyrie.typecheck.match_non_exhaustive", "",
                        [DiagnosticArgument { name: "variant", value: members⁅member⁆ }], self._current_module, span)
                    return ""
                }
                member = member + 1
            }
        }
        let mut coverage: HashMap<i32, bool> = match self._exhaustive_matches {
            case Some(existing): existing
            case None: HashMap::new(0)
        }
        let previous: Option<bool> = coverage.insert(expr_id, true)
        self._exhaustive_matches = Some(coverage)
        let result: ValkyrieCheckedType = match result_type {
            case Some(ty): ty
            case None: self.no_block_value()
        }
        self.set_checked_type(expr_id, result)
        return result.syntax
    }

    # The token class is retained through decoding. Quoted digits and empty
    # text are data, never integer spellings or a missing pattern.
    micro bind_literal_pattern(mut self, concrete: TypeId, pattern: ValkyriePattern) -> Option<HirPatternValue> {
        let text: utf8 = pattern.text
        match pattern.token_kind {
            case Text | Character:
                if type_table_is_utf8(self._hir_types, concrete) || type_table_is_utf16(self._hir_types, concrete) {
                    return Some(PatternText { value: text })
                }
                if type_table_is_char(self._hir_types, concrete) && text.length() == 1 {
                    return Some(PatternChar { value: text.character_at_byte(0) })
                }
            case Identifier:
                if type_table_is_bool(self._hir_types, concrete) && (text == "true" || text == "false") {
                    return Some(PatternBool { value: text == "true" })
                }
            case Integer:
                if valkyrie_has_integer_suffix(text) {
                    let explicit: utf8 = valkyrie_integer_literal_type(text)
                    if self.hir_type_id(explicit).value != concrete.value { return None }
                }
                match self.literal_integer_domain(concrete) {
                    case None: return None
                    case Some(domain):
                        match valkyrie_integer_magnitude(text) {
                            case None: return None
                            case Some(value):
                                if !integer_magnitude_fits(value, domain) { return None }
                                return Some(PatternInteger { value: nonnegative_integer(value) })
                        }
                }
            case Float:
                let suffix: utf8 = valkyrie_float_suffix(text)
                if suffix.length() > 0 && self.hir_type_id(suffix).value != concrete.value { return None }
                let format: FloatingDomain = match self.literal_float_domain(concrete) {
                    case Some(domain): domain
                    case None: return None
                }
                let decimal: DecimalInput = match valkyrie_float_input(text) {
                    case Some(input): input
                    case None: return None
                }
                match round_decimal(decimal, format) {
                    case Some(rounded): return Some(PatternFloat { value: rounded })
                    case None: return None
                }
            else: ()
        }
        return None
    }

    micro check_match_pattern(mut self, pattern_id: i32, pattern: ValkyriePattern, operand: ValkyrieCheckedType, span: ValkyrieSpan, alternative: bool, scope_start: usize) -> unit {
        let scrutinee_type: utf8 = operand.syntax
        match pattern.kind {
            case Literal:
                let concrete: TypeId = self.checked_id(operand)
                let literal: Option<HirPatternValue> = self.bind_literal_pattern(concrete, pattern)
                if literal.is_none() {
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
                self._pattern_literals⁅pattern_id as usize⁆ = literal
                return
            case Wildcard: return
            case VariantName | VariantPositional | VariantRecord: ()
        }
        let subject: TypeId = self.checked_id(operand)
        let mut selected: Option<TypeVariantId> = None
        if type_table_is_closed(self._hir_types, subject) && type_table_kind_is_nominal(self._hir_types, subject) {
            selected = self.declared_variant(self._hir_types.records⁅subject.value as usize⁆.declaration, pattern.text)
        }
        if selected.is_none() {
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
        let variant: TypeVariantId = selected.unwrap()
        let owner: ValkyrieTypeIndexEntry = self._type_entries⁅variant.declaration.value as usize⁆
        let mut fields: [ValkyrieField] = []
        let mut parameters: [utf8] = []
        if type_declaration_is_enum(owner.kind) {
            if !valkyrie_pattern_is_variant_name(pattern) {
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
        } else {
            let item: ValkyrieUnite = self._modules⁅owner.module_index⁆.unites⁅owner.decl_index⁆
            parameters = item.type_parameters
            fields = item.variants⁅variant.index as usize⁆.fields
        }
        let named: bool = match pattern.kind { case VariantRecord: true else: false }
        let children: [u32] = self._hir_types.records⁅subject.value as usize⁆.child_ids
        if children.length() != parameters.length() || (!named && fields.length() != pattern.bindings.length()) {
            self.fail_at_with_arguments(Typecheck, "valkyrie.typecheck.pattern", "",
                [DiagnosticArgument { name: "detail", value: pattern.text }], self._current_module, span)
            return
        }
        let mut arguments: ArrayList<TypeId> = ArrayList::new(children.length())
        while arguments.length() < children.length() {
            arguments.push(TypeId { value: children⁅arguments.length()⁆ })
        }
        let env: ValkyrieInstanceBindings = ValkyrieInstanceBindings {
            parameters: parameters, arguments: arguments.to_array(), projection_owner: None, receiver: Some(subject)
        }
        let condition: ValkyrieCheckedType = self.foundation_type(self._hir_types.truth)
        if condition.identity.is_none() {
            self.fail_at_with_arguments(Typecheck, "valkyrie.typecheck.match_condition_not_bound", "", [], self._current_module, span)
            return
        }
        let mut bindings: ArrayList<HirPatternBinding> = ArrayList::new(pattern.bindings.length())
        let mut binding_index: usize = 0
        while binding_index < pattern.bindings.length() {
            let name: utf8 = pattern.bindings⁅binding_index⁆
            let mut field: VariantFieldId = VariantFieldId { declaration: variant.declaration, variant: variant.index, field: binding_index as u32 }
            if named {
                let label: utf8 = if binding_index < pattern.binding_fields.length() && pattern.binding_fields⁅binding_index⁆.length() > 0 {
                    pattern.binding_fields⁅binding_index⁆
                } else { name }
                match self.variant_field_id(variant, label) {
                    case Fine(id): field = id
                    case Fail(reason):
                        self.fail_at_with_arguments(Typecheck, "valkyrie.typecheck.pattern", "",
                            [DiagnosticArgument { name: "detail", value: reason }], self._current_module, span)
                        return
                }
                let mut previous: usize = 0
                while previous < bindings.length() {
                    if bindings⁅previous⁆.field.field == field.field {
                        self.fail_at_with_arguments(Typecheck, "valkyrie.typecheck.duplicate_pattern_binding", "", [], self._current_module, span)
                        return
                    }
                    previous = previous + 1
                }
            }
            let ty: TypeId = self.bind_type_syntax(fields⁅field.field as usize⁆.ty, owner.module_index, Some(env))
            if !type_table_is_closed(self._hir_types, ty) {
                self.fail_at_with_arguments(Typecheck, "valkyrie.typecheck.pattern", "",
                    [DiagnosticArgument { name: "detail", value: name }], self._current_module, span)
                return
            }
            let checked: ValkyrieCheckedType = ValkyrieCheckedType { syntax: type_table_display(self._hir_types, ty), identity: Some(ty) }
            let visible: i32 = self.find_local(name)
            let in_arm: bool = visible >= 0 && visible as usize >= scope_start
            if alternative && in_arm {
                let existing: ValkyrieLocal = self._current_locals⁅visible as usize⁆
                if self.checked_id(existing.ty).value != ty.value {
                    self.fail_at_with_arguments(Typecheck, "valkyrie.typecheck.inconsistent_pattern_bindings", "", [], self._current_module, span)
                    return
                }
                let mut seen: usize = 0
                while seen < bindings.length() {
                    if bindings⁅seen⁆.local.index == existing.local.index {
                        self.fail_at_with_arguments(Typecheck, "valkyrie.typecheck.duplicate_pattern_binding", "", [], self._current_module, span)
                        return
                    }
                    seen = seen + 1
                }
                bindings.push(HirPatternBinding { local: existing.local, field: field, ty: ty })
            }
            else if !alternative && !in_arm {
                match self.declare_checked_local(name, checked, false, span) {
                    case Some(local): bindings.push(HirPatternBinding { local: local, field: field, ty: ty })
                    case None: return
                }
            }
            else {
                self.fail_at_with_arguments(Typecheck, "valkyrie.typecheck.inconsistent_pattern_bindings", "", [], self._current_module, span)
                return
            }
            binding_index = binding_index + 1
        }
        self._pattern_variants⁅pattern_id as usize⁆ = Some(BoundVariantPattern {
            variant: variant, condition_type: condition.identity.unwrap(), bindings: bindings.to_array()
        })
    }
}
