namespace nyar.language.valkyrie;

using nyar.language.valkyrie;
using nyar.language.valkyrie.type_table;
using nyar.analysis.model;
using nyar.analysis.integer;
using nyar.analysis.integer.{IntegerMagnitude};
using std.collection.{ArrayList};
using std.data.text.valkyrie;
using std.types.{Option, Some, None};

imply ValkyrieAnalyzer {
    micro bind_analysis_models(mut self) -> unit {
        if !self._analysis.installed {
            self.fail_at_with_arguments(Bind, "valkyrie.bind.invalid_model", "", [], self._units.length(), ValkyrieSpan { start: 0, stop: 0 })
            return
        }
        let mut source_index: usize = 0
        while source_index < self._modules.length() {
            let source: ValkyrieModule = self._modules⁅source_index⁆
            let mut index: usize = 0
            while index < source.attributes.length() {
                let attribute: ValkyrieAttribute = source.attributes⁅index⁆
                if (attribute.name == "primitive" || attribute.name == "opaque") && !model_has_owner(source, attribute) {
                    self.fail_at_with_arguments(Bind, "valkyrie.bind.invalid_model", "", [], source_index, attribute.span)
                    return
                }
                index = index + 1
            }
            source_index = source_index + 1
        }
        let mut modeled: ArrayList<TypeDeclId> = ArrayList::new(0)
        let mut slot: usize = 0
        while slot < self._type_entries.length() {
            let entry: ValkyrieTypeIndexEntry = self._type_entries⁅slot⁆
            let mut product: Option<ProductShape> = None
            let mut model: Option<AnalysisModelId> = None
            if type_declaration_is_structure(entry.kind) {
                let module: ValkyrieModule = self._modules⁅entry.module_index⁆
                let item: ValkyrieStructure = module.structures⁅entry.decl_index⁆
                let mut opaque: bool = false
                let mut i: usize = 0
                while i < item.attributes.length() {
                    let attr: ValkyrieAttribute = item.attributes⁅i⁆
                    if attr.name == "opaque" {
                        if opaque || attr.arguments.length() != 0 || item.fields.length() != 0 || item.is_alias {
                            self.fail_at_with_arguments(Bind, "valkyrie.bind.invalid_model", "", [], entry.module_index, attr.span)
                            return
                        }
                        opaque = true
                    }
                    if attr.name == "primitive" {
                        if model.is_some() || item.is_alias || item.type_parameters.length() != 0 {
                            self.fail_at_with_arguments(Bind, "valkyrie.bind.invalid_model", "", [], entry.module_index, attr.span)
                            return
                        }
                        model = self._analysis.evaluate_model(module, attr)
                        if model.is_none() {
                            self.fail_at_with_arguments(Bind, "valkyrie.bind.invalid_model", "", [], entry.module_index, attr.span)
                            return
                        }
                    }
                    i = i + 1
                }
                if opaque && model.is_some() {
                    self.fail_at_with_arguments(Bind, "valkyrie.bind.invalid_model", "", [], entry.module_index, item.span)
                    return
                }
                if !item.is_alias {
                    product = Some(ProductShape { is_class: item.is_class, opaque: opaque, field_count: item.fields.length() })
                }
            }
            self._hir_types.products.push(product)
            self._hir_types.models.push(model)
            if model.is_some() { modeled.push(TypeDeclId { value: slot as u32 }) }
            slot = slot + 1
        }
        self.index_literal_candidates(modeled.to_array())
    }

    # Visibility depends only on the source package instance and its direct edges.
    # Keep all declaration identities, including ties and equal analysis models.
    micro index_literal_candidates(mut self, modeled: [TypeDeclId]) -> unit {
        let mut scope: usize = 0
        while scope < self._units.length() {
            let mut first: usize = 0
            if self._package_scope.active {
                first = self._package_scope.first_unit.lookup(self._unit_package_ids⁅scope⁆) as usize
            }
            if first < scope {
                self._literal_candidates.push(self._literal_candidates⁅first⁆)
            } else {
                let mut visible: ArrayList<TypeDeclId> = ArrayList::new(modeled.length())
                let mut i: usize = 0
                while i < modeled.length() {
                    let id: TypeDeclId = modeled⁅i⁆
                    let entry: ValkyrieTypeIndexEntry = self._type_entries⁅id.value as usize⁆
                    if self.in_type_prelude(scope, entry.module_index) { visible.push(id) }
                    i = i + 1
                }
                self._literal_candidates.push(visible.to_array())
            }
            scope = scope + 1
        }
    }

    micro bound_model(mut self, ty: utf8) -> Option<AnalysisModelId> {
        match self.body_type_argument(ty) {
            case Some(id):
                if self._hir_types.records⁅id.value as usize⁆.child_ids.length() != 0 { return None }
                return type_model(self._hir_types, id)
            case None: ()
        }
        let resolved: utf8 = self.resolve_transparent_alias(ty)
        let node: ValkyrieTypeNode = valkyrie_type_node(resolved)
        if !valkyrie_node_is_nominal(node) || valkyrie_type_arguments(resolved).length() != 0 { return None }
        let slot: i64 = self.declaration_slot(resolved, self._current_module)
        if slot < 0 { return None }
        return declaration_model(self._hir_types, TypeDeclId { value: slot as u32 })
    }

    micro integer_domain(mut self, type_name: utf8) -> Option<IntegerDomain> {
        return self._hir_types.integers.lookup(self.bound_model(type_name))
    }

    # Only a unique declaration exported by the visible prelude can be a
    # default. Equivalent models outside the prelude confer no such role.
    micro foundation_member(self, facts: ModelSet) -> Option<TypeDeclId> {
        let mut selected: Option<TypeDeclId> = None
        let candidates: [TypeDeclId] = self._literal_candidates⁅self._current_module⁆
        let mut slot: usize = 0
        while slot < candidates.length() {
            let id: TypeDeclId = candidates⁅slot⁆
            if facts.contains(declaration_model(self._hir_types, id)) {
                if selected.is_some() { return None }
                selected = Some(id)
            }
            slot = slot + 1
        }
        return selected
    }

    micro default_float_declaration(self) -> Option<TypeDeclId> {
        return self.foundation_member(self._analysis.floating_defaults)
    }

    micro foundation_type(mut self, facts: ModelSet) -> ValkyrieCheckedType {
        return self.literal_declaration(self.foundation_member(facts))
    }

    # Rank declaration references, not reconstructed type spellings. A tie at
    # the best width cannot be resolved by scanning order or by a fallback.
    micro default_integer_declaration(self, value: IntegerMagnitude) -> Option<TypeDeclId> {
        let mut best: Option<TypeDeclId> = None
        let mut width: Option<usize> = None
        let mut fallback: Option<TypeDeclId> = None
        let mut multiple: bool = false
        let candidates: [TypeDeclId] = self._literal_candidates⁅self._current_module⁆
        let mut i: usize = 0
        while i < candidates.length() {
            let id: TypeDeclId = candidates⁅i⁆
            let model: Option<AnalysisModelId> = declaration_model(self._hir_types, id)
            match self._hir_types.integers.lookup(model) {
                case Some(domain):
                    if integer_magnitude_fits(value, domain) {
                        if domain.signed {
                            if width.is_none() || domain.width < width.unwrap() {
                                width = Some(domain.width)
                                best = Some(id)
                            }
                            else if domain.width == width.unwrap() { best = None }
                        }
                        else if self._analysis.literal_fallbacks.contains(model) {
                            if fallback.is_some() { multiple = true }
                            fallback = Some(id)
                        }
                    }
                case None: ()
            }
            i = i + 1
        }
        if width.is_some() { return best }
        if multiple { return None }
        return fallback
    }

    micro declared_null_identity(self, type_name: utf8, scope: usize) -> bool {
        let slot: i64 = self.declaration_slot(type_name, scope)
        if slot < 0 { return false }
        return self._hir_types.null_values.contains(declaration_model(self._hir_types, TypeDeclId { value: slot as u32 }))
    }

    micro type_is_unit_identity(mut self, type_name: utf8) -> bool {
        if type_name.length() == 0 { return true }
        let model: Option<AnalysisModelId> = self.bound_model(type_name)
        return self._hir_types.unit_values.contains(model) || self._hir_types.void_values.contains(model)
    }

    micro type_is_integer_identity(mut self, type_name: utf8) -> bool {
        return self.integer_domain(type_name).is_some()
    }

    micro type_is_float_identity(mut self, type_name: utf8) -> bool {
        return self._hir_types.floating.lookup(self.bound_model(type_name)).is_some()
    }

}

micro model_has_owner(module: ValkyrieModule, attr: ValkyrieAttribute) -> bool {
    let mut i: usize = 0
    while i < module.structures.length() {
        let attributes: [ValkyrieAttribute] = module.structures⁅i⁆.attributes
        let mut j: usize = 0
        while j < attributes.length() {
            if attributes⁅j⁆.span.start == attr.span.start { return true }
            j = j + 1
        }
        i = i + 1
    }
    return false
}
