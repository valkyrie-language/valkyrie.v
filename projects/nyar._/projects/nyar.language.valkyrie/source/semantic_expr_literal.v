namespace nyar.language.valkyrie;
using nyar.language.valkyrie.type_table;

using nyar.language.valkyrie;

using std.collection::{ArrayList};
using std.types.{Option, Some, None};
using std.io;
using std.data.text.valkyrie;
using nyar.language.valkyrie.hir;

imply ValkyrieAnalyzer {
    micro span_of_expr(self, expr_id: i32) -> ValkyrieSpan {
        if expr_id < 0 || expr_id as usize >= self._body.expressions.length() {
            return ValkyrieSpan { start: 0, stop: 0 }
        }
        return self._body.expressions⁅expr_id as usize⁆.span
    }

    micro check_array_literal(mut self, expr_id: i32, elements: [i32], span: ValkyrieSpan, projected: Option<TypeId>) -> utf8 {
        match projected {
            case Some(array):
                let record: TypeRecord = self._hir_types.records⁅array.value as usize⁆
                let standard: i64 = self.standard_declaration_slot("std.collection.Array", self._current_module)
                let nominal: bool = type_table_kind_is_nominal(self._hir_types, array) && standard >= 0 && record.declaration.value == standard as u32
                if record.child_ids.length() == 1 && (nominal || type_table_kind_is_array_syntax(self._hir_types, array)) {
                    let child: TypeId = TypeId { value: record.child_ids⁅0⁆ }
                    let mut i: usize = 0
                    while i < elements.length() {
                        let id: i32 = elements⁅i⁆
                        let syntax: utf8 = self.check_bound_argument(id, "", Some(child))
                        if self._failed { return "" }
                        if self.checked_id(self.checked_result(id, syntax)).value != child.value {
                            self.fail_at_with_arguments(Typecheck, "valkyrie.typecheck.array_literal", "", [
                                DiagnosticArgument { name: "first", value: type_table_display(self._hir_types, child) },
                                DiagnosticArgument { name: "second", value: syntax }
                            ], self._current_module, self.span_of_expr(id))
                            return ""
                        }
                        i = i + 1
                    }
                    let syntax: utf8 = type_table_display(self._hir_types, array)
                    self.set_checked_type(expr_id, ValkyrieCheckedType { syntax: syntax, identity: projected })
                    return syntax
                }
            case None: ()
        }
        let hint: utf8 = self.resolve_transparent_alias(self._expected_type_hint)
        let mut element_type: utf8 = ""
        if self.type_shape_is_array(hint) { element_type = self.type_inner_text(hint) }
        else if self.type_is_array_sugar_identity(hint) { element_type = valkyrie_type_arguments(hint)⁅0⁆ }
        # Delay bare numbers until a concrete sibling or an outer annotation
        # supplies their type. The original expression order is unchanged.
        let mut anchor: usize = 0
        if element_type.length() == 0 {
            if elements.length() == 0 {
                self.fail_at_with_arguments(Typecheck, "valkyrie.typecheck.array_element_infer", "", [], self._current_module, span)
                return ""
            }
            while anchor < elements.length() && self.pending_number(elements⁅anchor⁆) { anchor = anchor + 1 }
            if anchor == elements.length() { anchor = 0 }
            element_type = self.check_with_hint(elements⁅anchor⁆, "")
            if self._failed { return "" }
        }
        else { anchor = elements.length() }
        let mut index: usize = 0
        while index < elements.length() {
            let id: i32 = elements⁅index⁆
            if index != anchor {
                let current: utf8 = self.check_with_hint(id, element_type)
                if self._failed { return "" }
                if !self.types_compatible(element_type, current) {
                    self.fail_at_with_arguments(Typecheck, "valkyrie.typecheck.array_literal", "", [
                        DiagnosticArgument { name: "first", value: element_type },
                        DiagnosticArgument { name: "second", value: current }
                    ], self._current_module, span)
                    return ""
                }
            }
            index = index + 1
        }
        let array_type: utf8 = "[" ++ element_type ++ "]"
        self.set_expr_type(expr_id, array_type)
        return array_type
    }

    micro check_tuple_literal(mut self, expr_id: i32, elements: [i32], projected: Option<TypeId>) -> utf8 {
        let mut context: Option<TypeId> = projected
        if context.is_none() && self._expected_type_hint.length() > 0 { context = Some(self.hir_type_id(self._expected_type_hint)) }
        let mut hints: [u32] = []
        if context.is_some() {
            let record: TypeRecord = self._hir_types.records⁅context.unwrap().value as usize⁆
            match record.kind {
                case Tuple: if record.child_ids.length() == elements.length() { hints = record.child_ids }
                else: ()
            }
        }
        let mut children: ArrayList<u32> = ArrayList::new(elements.length())
        let mut labels: ArrayList<u32> = ArrayList::new(elements.length())
        let mut display: utf8 = "("
        let mut index: usize = 0
        while index < elements.length() {
            let id: i32 = elements⁅index⁆
            let mut expected: Option<TypeId> = None
            if index < hints.length() {
                let child: TypeId = TypeId { value: hints⁅index⁆ }
                if type_table_is_closed(self._hir_types, child) { expected = Some(child) }
            }
            let syntax: utf8 = self.check_bound_argument(id, "", expected)
            if self._failed { return "" }
            let actual: TypeId = self.checked_id(self.checked_result(id, syntax))
            children.push(actual.value)
            labels.push(type_table_intern_tuple_label(self._hir_types, ""))
            if index > 0 { display = display ++ "," }
            display = display ++ type_table_display(self._hir_types, actual)
            index = index + 1
        }
        if elements.length() == 1 { display = display ++ "," }
        display = display ++ ")"
        let identity: TypeId = type_table_intern(self._hir_types, TypeRecord {
            kind: Tuple, child_ids: children.to_array(), tuple_labels: labels.to_array(), mutable: false,
            parameter_index: 0, binder_kind: self._hir_binder_kind, binder_id: self._hir_binder_id,
            unknown_token: 0, declaration: TypeDeclId { value: 0 }, display: display
        })
        self.set_checked_type(expr_id, ValkyrieCheckedType { syntax: display, identity: Some(identity) })
        return display
    }

    micro try_bare_variant(mut self, expr_id: i32, path: utf8, projected: Option<TypeId>) -> utf8 {
        self._prof_variant_count = self._prof_variant_count + 1
        if self._variant_index.lookup(path) < 0 { return "" }
        return self.try_construct_variant(expr_id, path, "", BareMember, [], [], projected)
    }

    micro variant_expected_type(self) -> utf8 {
        let hint: utf8 = self.resolve_transparent_alias(self._expected_type_hint)
        if self._current_owner_type.length() > 0 {
            let parameters: [utf8] = ["Self"]
            let arguments: [utf8] = [self._current_owner_type]
            return self.valkyrie_substitute_type(hint, parameters, arguments)
        }
        return hint
    }

    micro lambda_expression_type(mut self, function_index: i32) -> ValkyrieCheckedType {
        let decl: ValkyrieFunction = self._body.functions⁅function_index as usize⁆
        let mut parameters: ArrayList<TypeId> = ArrayList::new(decl.parameters.length())
        let mut index: usize = 0
        while index < decl.parameters.length() {
            parameters.push(self.hir_type_id(decl.parameters⁅index⁆.ty))
            index = index + 1
        }
        let result: TypeId = self.checked_id(self._closure_returns⁅function_index as usize⁆)
        return self.checked_signature(parameters.to_array(), result)
    }

    # 变体短名可见性：同文件（含特化实例）、主空间或显式导入的命名空间；绑定导入需引入类型名或变体名。
    micro variant_namespace_allowed(self, item_ns: utf8, type_name: utf8, variant_name: utf8, module_index: usize) -> bool {
        if self.same_file_scope(module_index, self._current_module) {
            return true
        }
        let shared: i64 = self.primary_shared_module(self._current_module)
        if shared >= 0 && (self.import_path_allows_name(shared as usize, item_ns, variant_name, module_index)
            || self.import_path_allows_name(shared as usize, item_ns, type_name, module_index)) {
            return true
        }
        if self.import_path_allows_name(self._current_module, item_ns, variant_name, module_index)
            || self.import_path_allows_name(self._current_module, item_ns, type_name, module_index) {
            return true
        }
        return false
    }

}
