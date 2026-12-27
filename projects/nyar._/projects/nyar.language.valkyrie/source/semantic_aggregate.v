namespace nyar.language.valkyrie;

using nyar.language.valkyrie;

using std.collection::{ArrayList, HashMap};
using std.io;
using std.types.{Option, Some, None};
using std.data.text.valkyrie;
using nyar.language.valkyrie.hir;
using nyar.language.valkyrie.type_table;

imply ValkyrieAnalyzer {
    micro check_struct_literal(mut self, expr_id: i32, type_name: utf8, field_names: [utf8], field_values: [i32], span: ValkyrieSpan, projected: Option<TypeId>) -> utf8 {
        self._prof_struct_count = self._prof_struct_count + 1
        return self.check_struct_literal_impl(expr_id, type_name, field_names, field_values, span, projected)
    }

    micro check_struct_literal_impl(mut self, expr_id: i32, type_name: utf8, field_names: [utf8], field_values: [i32], span: ValkyrieSpan, projected: Option<TypeId>) -> utf8 {
        if type_name.length() == 0 {
            self.fail_at_with_arguments(Typecheck, "valkyrie.typecheck.unknown_structure_type", "",
                [DiagnosticArgument { name: "type", value: type_name }], self._current_module, span)
            return ""
        }
        let mut resolved_type: utf8 = type_name
        if valkyrie_type_is_self(resolved_type) && self._current_owner_type.length() > 0 {
            resolved_type = self._current_owner_type
        }
        if !self.structure_like_type_exists(resolved_type) {
            let variant_type: utf8 = self.try_construct_variant(expr_id, resolved_type, "", NamedVariant, field_names, field_values, projected)
            if self._failed {
                return ""
            }
            if variant_type.length() > 0 {
                return variant_type
            }
            self.fail_at_with_arguments(
                Typecheck,
                "valkyrie.typecheck.unknown_structure_type",
                "",
                [DiagnosticArgument { name: "type", value: resolved_type }],
                self._current_module,
                span
            )
            return ""
        }
        let mut owner_id: TypeId = self.hir_type_id(resolved_type)
        if valkyrie_type_arguments(resolved_type).length() == 0 && type_table_kind_is_nominal(self._hir_types, owner_id) {
            let context: Option<TypeId> = self.expected_nominal(projected)
            if context.is_some() && self._hir_types.records⁅context.unwrap().value as usize⁆.declaration.value == self._hir_types.records⁅owner_id.value as usize⁆.declaration.value {
                owner_id = context.unwrap()
                resolved_type = type_table_display(self._hir_types, owner_id)
            }
        }
        if !type_table_kind_is_nominal(self._hir_types, owner_id) || !type_table_is_closed(self._hir_types, owner_id) {
            self.fail_at_with_arguments(Typecheck, "valkyrie.typecheck.unknown_structure_type", "",
                [DiagnosticArgument { name: "type", value: resolved_type }], self._current_module, span)
            return ""
        }
        let declaration: TypeDeclId = self._hir_types.records⁅owner_id.value as usize⁆.declaration
        let slot: usize = declaration.value as usize
        if slot >= self._type_entries.length() || !type_declaration_is_structure(self._type_entries⁅slot⁆.kind) {
            self.fail_at_with_arguments(Typecheck, "valkyrie.typecheck.unknown_structure_type", "",
                [DiagnosticArgument { name: "type", value: resolved_type }], self._current_module, span)
            return ""
        }
        let entry: ValkyrieTypeIndexEntry = self._type_entries⁅slot⁆
        let target: ValkyrieStructure = self._modules⁅entry.module_index⁆.structures⁅entry.decl_index⁆
        let mut attr_index: usize = 0
        while attr_index < target.attributes.length() {
            let attr: ValkyrieAttribute = target.attributes⁅attr_index⁆
            if attr.name == "opaque" || (attr.name == "primitive" && target.fields.length() == 0) {
                self.fail_at_with_arguments(Typecheck, "valkyrie.typecheck.hidden_representation", "", [], self._current_module, span)
                return ""
            }
            attr_index = attr_index + 1
        }
        if field_names.length() != field_values.length() || field_names.length() != target.fields.length() {
            self.fail_at_with_arguments(Typecheck, "valkyrie.typecheck.struct_field_count", "",
                [DiagnosticArgument { name: "type", value: resolved_type }], self._current_module, span)
            return ""
        }
        let mut seen: ArrayList<bool> = ArrayList::new(target.fields.length())
        while seen.length() < target.fields.length() { seen.push(false) }
        let owner: ValkyrieCheckedType = ValkyrieCheckedType { syntax: resolved_type, identity: Some(owner_id) }
        let mut fields: ArrayList<TypeFieldId> = ArrayList::new(field_names.length())
        let mut index: usize = 0
        while index < field_values.length() {
            let bound: Option<ValkyrieBoundField> = self.bind_struct_field(owner, field_names⁅index⁆)
            if bound.is_none() {
                self.fail_at_with_arguments(
                    Typecheck,
                    "valkyrie.typecheck.field_missing",
                    "",
                    [
                        DiagnosticArgument { name: "type", value: resolved_type },
                        DiagnosticArgument { name: "field", value: field_names⁅index⁆ }
                    ],
                    self._current_module,
                    span
                )
                return ""
            }
            let identity: TypeFieldId = bound.unwrap().identity
            if seen⁅identity.index as usize⁆ {
                self.fail_at_with_arguments(Typecheck, "valkyrie.typecheck.duplicate_struct_field", "",
                    [DiagnosticArgument { name: "field", value: field_names⁅index⁆ }], self._current_module, span)
                return ""
            }
            seen⁅identity.index as usize⁆ = true
            fields.push(identity)
            let declared: ValkyrieCheckedType = bound.unwrap().field_type
            let value_type: utf8 = self.check_bound_argument(field_values⁅index⁆, declared.syntax, declared.identity)
            if self._failed {
                return ""
            }
            if !self.compatible_checked(declared, self.checked_result(field_values⁅index⁆, value_type)) {
                self.fail_at_with_arguments(
                    Typecheck,
                    "valkyrie.typecheck.struct_field_type",
                    "",
                    [
                        DiagnosticArgument { name: "field", value: field_names⁅index⁆ },
                        DiagnosticArgument { name: "expected", value: declared.syntax },
                        DiagnosticArgument { name: "actual", value: value_type }
                    ],
                    self._current_module,
                    span
                )
                return ""
            }
            index = index + 1
        }
        self.record_construction(expr_id, Record { declaration: declaration, fields: fields.to_array(), values: field_values }, owner)
        return resolved_type
    }

    micro record_field_projection(mut self, expression: i32, field: ValkyrieBoundField) -> unit {
        self.record_projection(expression, NominalField { field: field.identity }, field.field_type)
    }

    micro record_projection(mut self, expression: i32, projection: ValkyrieProjection, ty: ValkyrieCheckedType) -> unit {
        let mut fields: HashMap<i32, ValkyrieProjection> = match self._field_projections {
            case Some(existing): existing
            case None: HashMap::new(0)
        }
        let previous: Option<ValkyrieProjection> = fields.insert(expression, projection)
        self._field_projections = Some(fields)
        self.set_checked_type(expression, ty)
    }

    micro bind_struct_field(mut self, raw_type: ValkyrieCheckedType, field: utf8) -> Option<ValkyrieBoundField> {
        self._prof_field_count = self._prof_field_count + 1
        if !self._body_costs.active { return self.struct_field_type_impl(raw_type, field) }
        let started: i64 = self._body_costs.start()
        let value: Option<ValkyrieBoundField> = self.struct_field_type_impl(raw_type, field)
        let elapsed: i64 = self._body_costs.finish(started)
        self._body_costs.fields = self._body_costs.fields + elapsed
        return value
    }

    micro struct_field_type_impl(mut self, raw_type: ValkyrieCheckedType, field: utf8) -> Option<ValkyrieBoundField> {
        let owner: TypeId = self.checked_id(raw_type)
        if !type_table_is_closed(self._hir_types, owner) || !type_table_kind_is_nominal(self._hir_types, owner) { return None }
        let slot: i64 = self._hir_types.records⁅owner.value as usize⁆.declaration.value as i64
        if slot < 0 || (slot as usize) >= self._type_entries.length() {
            return None
        }
        let entry: ValkyrieTypeIndexEntry = self._type_entries⁅slot as usize⁆
        if !type_declaration_is_structure(entry.kind) {
            return None
        }
        let module: ValkyrieModule = self._modules⁅entry.module_index⁆
        let declaration: ValkyrieStructure = module.structures⁅entry.decl_index⁆
        let mut field_index: usize = 0
        while field_index < declaration.fields.length() {
            let candidate: ValkyrieField = declaration.fields⁅field_index⁆
            if candidate.name == field {
                let parameters: [utf8] = declaration.type_parameters
                let children: [u32] = self._hir_types.records⁅owner.value as usize⁆.child_ids
                if children.length() != parameters.length() { return None }
                let mut ids: ArrayList<TypeId> = ArrayList::new(children.length())
                let mut i: usize = 0
                while i < children.length() {
                    ids.push(TypeId { value: children⁅i⁆ })
                    i = i + 1
                }
                let substitution: ValkyrieInstanceBindings = ValkyrieInstanceBindings {
                    parameters: parameters, arguments: ids.to_array(), projection_owner: None, receiver: Some(owner)
                }
                let ty: TypeId = self.bind_type_syntax(candidate.ty, entry.module_index, Some(substitution))
                if !type_table_is_closed(self._hir_types, ty) { return None }
                let result: ValkyrieCheckedType = ValkyrieCheckedType { syntax: candidate.ty, identity: Some(ty) }
                return Some(ValkyrieBoundField {
                    identity: TypeFieldId { declaration: TypeDeclId { value: slot as u32 }, index: field_index as u32 },
                    field_type: result
                })
            }
            field_index = field_index + 1
        }
        return None
    }

    micro zero_arg_property_type(mut self, expr_id: i32, object_id: i32, raw_type: utf8, property: utf8) -> utf8 {
        match self.bind_member(self.checked_result(object_id, raw_type), property, Ordinary, [], [], self.span_of_expr(expr_id)) {
            case Some(binding):
                self.bind_call_declaration(expr_id as usize, binding.declaration.index as i32)
                self._method_receivers⁅expr_id as usize⁆ = object_id
                self.set_checked_type(expr_id, binding.result_type)
                return binding.result_type.syntax
            case None:
                return ""
        }
    }

    # ── 调用解析与泛型实例化 ─────────────────────────────────

    micro symbol_target_matches(self, symbol: ValkyrieFunctionSymbol, target_path: utf8) -> bool {
        if valkyrie_namespace_path_equal(symbol.package_name, target_path) {
            return true
        }
        if valkyrie_namespace_path_equal(symbol.namespace_name, target_path) {
            return true
        }
        if valkyrie_namespace_is_prefix(target_path, symbol.namespace_name) {
            return true
        }
        return false
    }

    micro symbol_visible_from(self, symbol: ValkyrieFunctionSymbol, module_index: usize) -> bool {
        if !self.package_target_allowed(module_index, symbol.module_index) { return false }
        return !symbol.is_private || self.same_package(module_index, symbol.module_index)
    }

    # 文件身份：普通文件按源码路径区分；特化实例复用原始文件路径，归入同一文件作用域。
    micro same_file_scope(self, left_module: usize, right_module: usize) -> bool {
        if left_module == right_module {
            return true
        }
        if left_module >= self._units.length() || right_module >= self._units.length() {
            return false
        }
        if left_module >= self._unit_package_ids.length() || right_module >= self._unit_package_ids.length()
            || self._unit_package_ids⁅left_module⁆ != self._unit_package_ids⁅right_module⁆
            || self._units⁅left_module⁆.package_name != self._units⁅right_module⁆.package_name {
            return false
        }
        let left_path: utf8 = self._units⁅left_module⁆.path
        return left_path.length() > 0 && left_path == self._units⁅right_module⁆.path
    }

    # 导入项是否把该名称引入当前文件：glob 或整命名空间导入引入全部名称，绑定导入只引入列名。
    micro import_entry_allows_name(self, entry: ValkyrieImportIndexEntry, name: utf8) -> bool {
        if entry.glob || entry.bindings.length() == 0 {
            return true
        }
        return valkan_string_list_contains(entry.bindings, name)
    }

    # 按有效导入索引查询：该模块是否存在指向 target_path 且允许 name 的导入项。
    micro import_path_allows_name(self, module_index: usize, target_path: utf8, name: utf8, owner: usize) -> bool {
        if target_path.length() == 0 {
            return false
        }
        if module_index >= self._import_path_tables.length() {
            return false
        }
        let normalized: utf8 = valkyrie_normalize_separators(target_path)
        let mut cursor: i64 = self._import_path_tables⁅module_index⁆.lookup(normalized)
        while cursor >= 0 {
            let entry: ValkyrieImportIndexEntry = self._import_entries⁅cursor as usize⁆
            if self.import_selects(module_index, entry.target, owner) && self.import_entry_allows_name(entry, name) {
                return true
            }
            cursor = self._import_path_next⁅cursor as usize⁆
        }
        return false
    }

    # 候选符号可命中的导入目标：包名、命名空间及命名空间的各级段前缀。
    micro import_path_allows_symbol(self, module_index: usize, symbol: ValkyrieFunctionSymbol) -> bool {
        if self.import_path_allows_name(module_index, symbol.package_name, symbol.name, symbol.module_index) {
            return true
        }
        let mut path: utf8 = symbol.namespace_name
        while path.length() > 0 {
            if self.import_path_allows_name(module_index, path, symbol.name, symbol.module_index) {
                return true
            }
            path = valkyrie_namespace_parent(path)
        }
        return false
    }

    # 类型名可见性：同文件声明、显式限定路径，或本文件与主空间文件的普通 `using` 导入；绑定导入需引入该类型名。
    micro type_scope_allowed_in(self, item_ns: utf8, type_name: utf8, module_index: usize, current_module: usize) -> bool {
        if !self.package_target_allowed(current_module, module_index) { return false }
        let normalized_type: utf8 = valkyrie_normalize_separators(type_name)
        let normalized_base: utf8 = valkyrie_normalize_separators(valkyrie_type_base(normalized_type))
        let base: utf8 = valkyrie_type_last_segment(normalized_base)
        if normalized_base.length() > base.length() {
            let target: ImportTarget = self.import_target(current_module, normalized_base)
            return self.import_selects(current_module, target, module_index)
                && valkyrie_namespace_path_equal(target.path, valkyrie_normalize_separators(item_ns) ++ "." ++ base)
        }
        if self.same_file_scope(module_index, current_module) { return true }
        if item_ns.length() == 0 { return false }
        let shared: i64 = self.primary_shared_module(current_module)
        if shared >= 0 && self.import_path_allows_name(shared as usize, item_ns, base, module_index) {
            return true
        }
        return self.import_path_allows_name(current_module, item_ns, base, module_index)
    }

    micro symbol_allowed_for_unqualified(self, symbol: ValkyrieFunctionSymbol, module_index: usize) -> bool {
        # 同一文件直接声明可见；同 namespace 跨文件不再隐式可见，必须显式导入。
        if self.same_file_scope(symbol.module_index, module_index) {
            return true
        }
        if !self.symbol_visible_from(symbol, module_index) {
            return false
        }
        let shared: i64 = self.primary_shared_module(module_index)
        if shared >= 0 && self.import_path_allows_symbol(shared as usize, symbol) {
            return true
        }
        return self.import_path_allows_symbol(module_index, symbol)
    }

    micro symbol_allowed_for_qualified(self, symbol: ValkyrieFunctionSymbol, module_index: usize, prefix: utf8) -> bool {
        if !self.symbol_visible_from(symbol, module_index) { return false }
        let target: ImportTarget = self.import_target(module_index, prefix)
        if target.package_id.length() > 0 || target.ambiguous {
            return self.import_selects(module_index, target, symbol.module_index) && self.symbol_target_matches(symbol, target.path)
        }
        if self.symbol_target_matches(symbol, prefix) { return true }
        if module_index >= self._import_path_tables.length() {
            return false
        }
        # 别名或路径末段命中的导入项。
        let mut cursor: i64 = self._import_prefix_tables⁅module_index⁆.lookup(prefix)
        while cursor >= 0 {
            let entry: ValkyrieImportIndexEntry = self._import_entries⁅cursor as usize⁆
            if self.import_selects(module_index, entry.target, symbol.module_index) && self.symbol_target_matches(symbol, entry.path)
                && self.import_entry_allows_name(entry, symbol.name) {
                return true
            }
            cursor = self._import_prefix_next⁅cursor as usize⁆
        }
        # 显式完整导入路径命中的导入项。
        cursor = self._import_path_tables⁅module_index⁆.lookup(prefix)
        while cursor >= 0 {
            let entry: ValkyrieImportIndexEntry = self._import_entries⁅cursor as usize⁆
            if self.import_selects(module_index, entry.target, symbol.module_index) && self.symbol_target_matches(symbol, entry.path)
                && self.import_entry_allows_name(entry, symbol.name) {
                return true
            }
            cursor = self._import_path_next⁅cursor as usize⁆
        }
        return false
    }

    micro expr_is_value_receiver(self, module: ValkyrieBodySyntax, expr_id: i32) -> bool {
        if expr_id < 0 || expr_id >= module.expressions.length() as i32 {
            return false
        }
        let expr: ValkyrieExpression = module.expressions⁅expr_id as usize⁆
        match expr.kind {
            case Name { path, applied_types }:
                return self.find_local(path) >= 0
            case Field { object, field }:
                return self.expr_is_value_receiver(module, object)
            else:
                return true
        }
    }


}
