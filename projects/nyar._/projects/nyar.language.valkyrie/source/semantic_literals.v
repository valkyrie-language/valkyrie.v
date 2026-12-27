namespace nyar.language.valkyrie;

using nyar.language.valkyrie;
using nyar.language.valkyrie.type_table;
using nyar.analysis.floating.{DecimalInput, BinaryConstant, FloatingDomain, round_decimal};
using nyar.analysis.integer.{IntegerDomain, integer_magnitude_fits};
using nyar.analysis.integer.{IntegerMagnitude};
using std.collection.{ArrayList, HashMap};
using std.data.text.valkyrie;
using std.types.{Option, Some, None};

# One cache per module/instance. A conversion result is local to a candidate
# type; only the checked expression's identity may release it to HIR.
structure RoundedLiteral {
    ty: TypeId
    value: Option<BinaryConstant>
}

class DecimalLiteral {
    input: Option<DecimalInput>
    results: ArrayList<RoundedLiteral>
}

imply DecimalLiteral {
    micro lookup(self, ty: TypeId) -> Option<RoundedLiteral> {
        let mut i: usize = 0
        while i < self.results.length() {
            if self.results⁅i⁆.ty.value == ty.value { return Some(self.results⁅i⁆) }
            i = i + 1
        }
        return None
    }

    micro convert(mut self, ty: TypeId, domain: FloatingDomain) -> Option<BinaryConstant> {
        match self.lookup(ty) {
            case Some(prior): return prior.value
            case None: ()
        }
        let input: DecimalInput = match self.input {
            case Some(decoded): decoded
            case None: return None
        }
        let result: Option<BinaryConstant> = round_decimal(input, domain)
        self.results.push(RoundedLiteral { ty: ty, value: result })
        return result
    }
}

class LiteralFacts {
    integers: HashMap<i32, Option<IntegerMagnitude>>
    decimals: HashMap<i32, DecimalLiteral>
}

imply LiteralFacts {
    micro new() -> Self {
        return LiteralFacts { integers: HashMap::new(0), decimals: HashMap::new(0) }
    }

    micro integer_value(mut self, id: i32, spelling: utf8) -> Option<IntegerMagnitude> {
        match self.integers.get(id) {
            case Some(cached): return cached
            case None:
                let decoded: Option<IntegerMagnitude> = valkyrie_integer_magnitude(spelling)
                self.integers.insert(id, decoded)
                return decoded
        }
    }

    micro decimal(mut self, id: i32, spelling: utf8) -> DecimalLiteral {
        match self.decimals.get(id) {
            case Some(cached): return cached
            case None:
                let fresh: DecimalLiteral = DecimalLiteral { input: valkyrie_float_input(spelling), results: ArrayList::new(1) }
                self.decimals.insert(id, fresh)
                return fresh
        }
    }

    micro checked_float(self, id: i32, ty: TypeId) -> Option<BinaryConstant> {
        match self.decimals.get(id) {
            case Some(literal):
                match literal.lookup(ty) {
                    case Some(found): return found.value
                    case None: ()
                }
            case None: ()
        }
        return None
    }
}

imply ValkyrieAnalyzer {
    micro literal_float_domain(self, id: TypeId) -> Option<FloatingDomain> {
        if id.value as usize >= self._hir_types.records.length() || self._hir_types.records⁅id.value as usize⁆.child_ids.length() != 0 { return None }
        return self._hir_types.floating.lookup(type_model(self._hir_types, id))
    }

    micro check_float_literal(mut self, id: i32, text: utf8, span: ValkyrieSpan, hint: utf8, projected: Option<TypeId>) -> utf8 {
        let previous: ValkyrieCheckedType = self.checked_expr(id)
        if previous.identity.is_some() { return previous.syntax }
        let mut literal: DecimalLiteral = self._literals.decimal(id, text)
        if literal.input.is_none() {
            self.fail_at_with_arguments(Typecheck, "valkyrie.typecheck.invalid_float_literal", "",
                [DiagnosticArgument { name: "literal", value: text }], self._current_module, span)
            return ""
        }
        let suffix: utf8 = valkyrie_float_suffix(text)
        let mut selected: ValkyrieCheckedType = valkyrie_type_syntax("")
        if suffix.length() > 0 { selected = valkyrie_type_syntax(suffix) }
        else if projected.is_some() || self.type_is_float_identity(hint) {
            selected = ValkyrieCheckedType { syntax: valkyrie_trim_type_text(hint), identity: projected }
        }
        else { selected = self.literal_declaration(self.default_float_declaration()) }
        let ty: utf8 = selected.syntax
        if ty.length() == 0 && selected.identity.is_none() {
            self.fail_at_with_arguments(Typecheck, "valkyrie.typecheck.float_domain", "",
                [DiagnosticArgument { name: "literal", value: text }], self._current_module, span)
            return ""
        }
        let concrete: TypeId = self.checked_id(selected)
        let domain: FloatingDomain = match self.literal_float_domain(concrete) {
            case Some(format): format
            case None:
                self.fail_at_with_arguments(Typecheck, "valkyrie.typecheck.float_domain", "",
                    [DiagnosticArgument { name: "literal", value: text }], self._current_module, span)
                return ""
        }
        if literal.convert(concrete, domain).is_none() {
            self.fail_at_with_arguments(Typecheck, "valkyrie.typecheck.float_literal_range", "",
                [DiagnosticArgument { name: "literal", value: text }, DiagnosticArgument { name: "type", value: ty }], self._current_module, span)
            return ""
        }
        self.set_checked_type(id, ValkyrieCheckedType { syntax: ty, identity: Some(concrete) })
        return ty
    }

    micro default_number_type(mut self, id: i32) -> Option<TypeId> {
        match self._body.expressions⁅id as usize⁆.kind {
            case IntegerLiteral { value }:
                match self._literals.integer_value(id, value) {
                    case Some(n): return self.literal_declaration(self.default_integer_declaration(n)).identity
                    case None: return None
                }
            case FloatLiteral { value }: return self.literal_declaration(self.default_float_declaration()).identity
            else: return None
        }
    }

    micro literal_fits(mut self, id: i32, ty: TypeId) -> bool {
        match self._body.expressions⁅id as usize⁆.kind {
            case IntegerLiteral { value }:
                let domain: Option<IntegerDomain> = self.literal_integer_domain(ty)
                let n: Option<IntegerMagnitude> = self._literals.integer_value(id, value)
                return domain.is_some() && n.is_some() && integer_magnitude_fits(n.unwrap(), domain.unwrap())
            case FloatLiteral { value }:
                let format: Option<FloatingDomain> = self.literal_float_domain(ty)
                let mut literal: DecimalLiteral = self._literals.decimal(id, value)
                return format.is_some() && literal.convert(ty, format.unwrap()).is_some()
            else: return false
        }
    }

    # A signature may constrain the receiver's type before the call exists.
    # Domain membership does not imply that the input value is representable.
    micro literal_has_domain(self, expression: i32, ty: TypeId) -> bool {
        match self._body.expressions⁅expression as usize⁆.kind {
            case IntegerLiteral { value }: return self.literal_integer_domain(ty).is_some()
            case FloatLiteral { value }: return self.literal_float_domain(ty).is_some()
            else: return false
        }
    }

    # A selected declaration is already resolved. Its diagnostic spelling
    # must never be looked up in a caller with a different import graph.
    micro literal_declaration(mut self, declaration: Option<TypeDeclId>) -> ValkyrieCheckedType {
        let id: TypeDeclId = match declaration {
            case Some(bound): bound
            case None: return valkyrie_type_syntax("")
        }
        return self.nominal_type(id, [])
    }

    micro finish_literal(mut self, id: i32, selected: ValkyrieCheckedType) -> utf8 {
        if selected.identity.is_none() {
            self.fail_at_with_arguments(Typecheck, "valkyrie.typecheck.literal_domain", "", [], self._current_module, self.span_of_expr(id))
            return ""
        }
        self.set_checked_type(id, selected)
        return selected.syntax
    }

    micro literal_integer_domain(self, id: TypeId) -> Option<IntegerDomain> {
        if id.value as usize >= self._hir_types.records.length() || self._hir_types.records⁅id.value as usize⁆.child_ids.length() != 0 { return None }
        return self._hir_types.integers.lookup(type_model(self._hir_types, id))
    }

    micro check_integer_literal(mut self, id: i32, text: utf8, span: ValkyrieSpan, hint: utf8, projected: Option<TypeId>) -> utf8 {
        let previous: ValkyrieCheckedType = self.checked_expr(id)
        if previous.identity.is_some() { return previous.syntax }
        let value: IntegerMagnitude = match self._literals.integer_value(id, text) {
            case Some(decoded): decoded
            case None:
                self.fail_at_with_arguments(Typecheck, "valkyrie.typecheck.invalid_integer_literal", "",
                    [DiagnosticArgument { name: "literal", value: text }], self._current_module, span)
                return ""
        }
        let suffix: utf8 = valkyrie_integer_literal_type(text)
        let mut selected: ValkyrieCheckedType = valkyrie_type_syntax("")
        if suffix.length() > 0 { selected = valkyrie_type_syntax(suffix) }
        else if projected.is_some() || self.type_is_integer_identity(hint) {
            selected = ValkyrieCheckedType { syntax: valkyrie_trim_type_text(hint), identity: projected }
        }
        else { selected = self.literal_declaration(self.default_integer_declaration(value)) }
        let ty: utf8 = selected.syntax
        if ty.length() == 0 && selected.identity.is_none() {
            self.fail_at_with_arguments(Typecheck, "valkyrie.typecheck.integer_domain", "",
                [DiagnosticArgument { name: "literal", value: text }], self._current_module, span)
            return ""
        }
        let concrete: TypeId = self.checked_id(selected)
        match self.literal_integer_domain(concrete) {
            case Some(domain):
                if integer_magnitude_fits(value, domain) {
                    self.set_checked_type(id, ValkyrieCheckedType { syntax: ty, identity: Some(concrete) })
                    return ty
                }
            case None:
                self.fail_at_with_arguments(Typecheck, "valkyrie.typecheck.integer_domain", "",
                    [DiagnosticArgument { name: "literal", value: text }], self._current_module, span)
                return ""
        }
        self.fail_at_with_arguments(Typecheck, "valkyrie.typecheck.integer_literal_range", "",
            [DiagnosticArgument { name: "literal", value: text }, DiagnosticArgument { name: "type", value: ty }], self._current_module, span)
        return ""
    }

}
