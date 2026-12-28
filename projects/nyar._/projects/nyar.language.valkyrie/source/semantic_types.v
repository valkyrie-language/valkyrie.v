namespace nyar.language.valkyrie;

using nyar.language.valkyrie;

using std.collection::{ArrayList};
using std.types.{Result, Fine, Fail, Option, Some, None};
using std.data.text.valkyrie;
using nyar.language.valkyrie.hir;
using nyar.language.valkyrie.type_table;

# Valkyrie 语义分析：跨包符号绑定、泛型实例化、类型检查与 HIR 构造。
# 每个失败仅记录首个诊断；调用方按 stage 判断失败归因。

imply ValkyrieAnalyzer {
    micro enum_type_exists(self, type_name: utf8) -> bool {
        let slot: i64 = self.value_declaration_slot(type_name)
        return slot >= 0 && type_declaration_is_enum(self._type_entries⁅slot as usize⁆.kind)
    }

    # 所有者类型中真正仍处于未解析状态的类型形参名（排除具体类型实参）。
    micro owner_type_active_parameters(self, owner_type: utf8, module_index: usize) -> [utf8] {
        let owner_args: [utf8] = valkyrie_owner_type_parameters(owner_type)
        if owner_args.length() == 0 {
            return []
        }
        let slot: i64 = self.declaration_slot(owner_type, module_index)
        if slot < 0 { return [] }
        let entry: ValkyrieTypeIndexEntry = self._type_entries⁅slot as usize⁆
        let module: ValkyrieModule = self._modules⁅entry.module_index⁆
        let mut declared: [utf8] = []
        if type_declaration_is_structure(entry.kind) { declared = module.structures⁅entry.decl_index⁆.type_parameters }
        else if type_declaration_is_unite(entry.kind) { declared = module.unites⁅entry.decl_index⁆.type_parameters }
        else if type_declaration_is_trait(entry.kind) { declared = module.traits⁅entry.decl_index⁆.type_parameters }
        let mut active: ArrayList<utf8> = ArrayList::new(declared.length())
        let mut declared_index: usize = 0
        while declared_index < declared.length() {
            let param_name: utf8 = declared⁅declared_index⁆
            let mut referenced: bool = false
            let mut arg_index: usize = 0
            while arg_index < owner_args.length() {
                if valkyrie_type_references_name(owner_args⁅arg_index⁆, param_name) {
                    referenced = true
                }
                arg_index = arg_index + 1
            }
            if referenced {
                active.push(param_name)
            }
            declared_index = declared_index + 1
        }
        return active.to_array()
    }

    # 所有者类型实参仍是未解析的类型形参时，该函数是泛型模板，不直接发射。
    micro owner_has_unresolved_type_params(mut self, owner_type: utf8) -> bool {
        let owner_args: [utf8] = valkyrie_owner_type_parameters(owner_type)
        if owner_args.length() == 0 {
            return false
        }
        let saved_params: [utf8] = self._current_type_parameters
        self._current_type_parameters = []
        let mut unresolved: bool = false
        let mut index: usize = 0
        while index < owner_args.length() {
            if !self.type_is_known(owner_args⁅index⁆) {
                unresolved = true
            }
            index = index + 1
        }
        self._current_type_parameters = saved_params
        return unresolved
    }

    micro type_is_known(mut self, raw_type: utf8) -> bool {
        self._prof_known_count = self._prof_known_count + 1
        return self.type_is_known_impl(raw_type)
    }

    micro type_is_known_impl(mut self, raw_type: utf8) -> bool {
        let ty: utf8 = valkyrie_trim_type_text(raw_type)
        if ty.length() == 0 {
            return true
        }
        if self.body_type_argument(ty).is_some() { return true }
        if valkyrie_type_is_self(ty) {
            return self._current_owner_type.length() > 0
        }
        # Resolve the syntax shape once. Each branch reads children from that same record.
        let identity: i32 = self.type_id_of(ty)
        let constructor: TypeConstructor = valkyrie_type_store_constructor(self._type_store, identity)
        if valkyrie_constructor_is_function(constructor) {
            let count: usize = valkyrie_type_store_child_count(self._type_store, identity)
            if count == 0 {
                return self.type_is_known("")
            }
            let mut parameter_index: usize = 0
            while parameter_index < count - 1 {
                let parameter: utf8 = valkyrie_type_store_child_text(self._type_store, identity, parameter_index)
                if !self.type_is_known(valkyrie_strip_mut_prefix(parameter)) {
                    return false
                }
                parameter_index = parameter_index + 1
            }
            return self.type_is_known(valkyrie_type_store_child_text(self._type_store, identity, count - 1))
        }
        if valkyrie_constructor_is_optional(constructor) || valkyrie_constructor_is_array(constructor)
            || valkyrie_constructor_is_reference(constructor) || valkyrie_constructor_is_pointer(constructor) {
            return self.type_is_known(valkyrie_type_store_child_text(self._type_store, identity, 0))
        }
        if valkyrie_constructor_is_tuple(constructor) {
            let count: usize = valkyrie_type_store_child_count(self._type_store, identity)
            let mut part_index: usize = 0
            while part_index < count {
                let part: utf8 = valkyrie_type_store_child_text(self._type_store, identity, part_index)
                if !self.type_is_known(part.trim()) {
                    return false
                }
                part_index = part_index + 1
            }
            return true
        }
        if valkan_string_list_contains(self._current_type_parameters, ty) {
            return true
        }
        let base: utf8 = valkyrie_type_base(ty)
        let generic_args: [utf8] = valkyrie_type_arguments(ty)
        let mut generic_index: usize = 0
        while generic_index < generic_args.length() {
            if !self.type_is_known(generic_args⁅generic_index⁆) {
                return false
            }
            generic_index = generic_index + 1
        }
        let resolved_alias: utf8 = self.resolve_transparent_alias(ty)
        if resolved_alias != ty {
            return self.type_is_known(resolved_alias)
        }
        return self.user_type_exists(base)
    }

    micro structure_like_type_exists(self, name: utf8) -> bool {
        let base: utf8 = valkyrie_type_last_segment(valkyrie_type_base(name))
        let mut cursor: i64 = self._type_index.lookup(base)
        while cursor >= 0 {
            let entry: ValkyrieTypeIndexEntry = self._type_entries⁅cursor as usize⁆
            if type_declaration_is_structure(entry.kind) || type_declaration_is_unite(entry.kind) || type_declaration_is_flag(entry.kind) {
                if self.type_declaration_matches_key(name, entry.module_index, entry.name) {
                    return true
                }
            }
            cursor = self._type_next⁅cursor as usize⁆
        }
        return false
    }

    micro user_type_exists(self, name: utf8) -> bool {
        let base: utf8 = valkyrie_type_last_segment(valkyrie_type_base(name))
        let mut cursor: i64 = self._type_index.lookup(base)
        while cursor >= 0 {
            let entry: ValkyrieTypeIndexEntry = self._type_entries⁅cursor as usize⁆
            if self.type_declaration_matches_key(name, entry.module_index, entry.name) {
                return true
            }
            cursor = self._type_next⁅cursor as usize⁆
        }
        return false
    }

    micro same_signature_type(mut self, expected: utf8, actual: utf8, required: ValkyrieFunctionSymbol, offered: ValkyrieFunctionSymbol) -> bool {
        return self.same_bound_type(expected, actual, required.module_index, offered.module_index,
            required.type_parameters, offered.type_parameters, required.owner_type, offered.owner_type)
    }

    # Open signatures compare binders by position. Value uses compare closed TypeIds.
    micro same_bound_type(mut self, expected: utf8, actual: utf8, left_scope: usize, right_scope: usize,
        left_params: [utf8], right_params: [utf8], left_owner: utf8, right_owner: utf8) -> bool {
        let left_inner: utf8 = valkyrie_strip_mut_prefix(expected)
        let right_inner: utf8 = valkyrie_strip_mut_prefix(actual)
        if (left_inner != valkyrie_trim_type_text(expected)) != (right_inner != valkyrie_trim_type_text(actual)) { return false }
        let e: utf8 = if valkyrie_type_is_self(left_inner) { left_owner } else { left_inner }
        let p: utf8 = if valkyrie_type_is_self(right_inner) { right_owner } else { right_inner }
        let left_slot: i32 = valkan_string_list_index(left_params, e)
        let right_slot: i32 = valkan_string_list_index(right_params, p)
        if left_slot >= 0 || right_slot >= 0 { return left_slot == right_slot }
        let left: utf8 = self.array_sugar_in(self.canonical_bound_type(e, left_scope), left_scope)
        let right: utf8 = self.array_sugar_in(self.canonical_bound_type(p, right_scope), right_scope)
        let a: ValkyrieTypeRecord = self._type_store.records⁅self.type_id_of(left) as usize⁆
        let b: ValkyrieTypeRecord = self._type_store.records⁅self.type_id_of(right) as usize⁆
        if a.children.length() != b.children.length() || !self.same_type_head(a, b, left_scope, right_scope) { return false }
        let mut i: usize = 0
        while i < a.children.length() {
            let l: utf8 = valkyrie_type_store_display(self._type_store, a.children⁅i⁆)
            let r: utf8 = valkyrie_type_store_display(self._type_store, b.children⁅i⁆)
            if !self.same_bound_type(l, r, left_scope, right_scope, left_params, right_params, left_owner, right_owner) { return false }
            i = i + 1
        }
        return true
    }

    micro same_type_head(self, a: ValkyrieTypeRecord, b: ValkyrieTypeRecord, left_scope: usize, right_scope: usize) -> bool {
        if !valkyrie_type_utf8_list_equal(a.labels, b.labels) { return false }
        if valkyrie_constructor_is_nominal(a.constructor) && valkyrie_constructor_is_nominal(b.constructor) {
            let origin: i64 = self.declaration_slot(a.display, left_scope)
            return origin >= 0 && origin == self.declaration_slot(b.display, right_scope)
        }
        return valkyrie_type_constructor_equal(a.constructor, b.constructor)
    }

    # Compare declaration signatures before substituting a provider. Parameter
    # names need not match; generic slots correspond by declaration position.
    micro provider_signature_matches(mut self, contract: ValkyrieFunctionSymbol, provider: ValkyrieFunctionSymbol) -> bool {
        return self.signature_matches_in(contract, provider, contract.module_index)
    }

    micro signature_matches_in(mut self, contract: ValkyrieFunctionSymbol, provider: ValkyrieFunctionSymbol, scope: usize) -> bool {
        if contract.param_types.length() != provider.param_types.length()
            || contract.type_parameters.length() != provider.type_parameters.length() { return false }
        let required: ValkyrieFunction = self._modules⁅contract.module_index⁆.functions⁅contract.function_index⁆
        let offered: ValkyrieFunction = self._modules⁅provider.module_index⁆.functions⁅provider.function_index⁆
        let mut i: usize = 0
        while i < contract.param_types.length() {
            if required.parameters⁅i⁆.is_mutable != offered.parameters⁅i⁆.is_mutable { return false }
            if !self.same_bound_type(contract.param_types⁅i⁆, provider.param_types⁅i⁆, scope, provider.module_index,
                contract.type_parameters, provider.type_parameters, contract.owner_type, provider.owner_type) { return false }
            i = i + 1
        }
        return self.same_bound_type(contract.return_type, provider.return_type, scope, provider.module_index,
            contract.type_parameters, provider.type_parameters, contract.owner_type, provider.owner_type)
    }

    # Trait members carry an implicit Self binder even when no explicit type parameter is declared.
    micro trait_member_template(self, module_index: usize, function_index: usize) -> bool {
        let module: ValkyrieModule = self._modules⁅module_index⁆
        if module.traits.length() == 0 || module.functions⁅function_index⁆.owner_type.length() == 0 { return false }
        let mut index: usize = 0
        while index < module.traits.length() {
            let members: [ValkyrieFunctionSyntaxId] = module.traits⁅index⁆.members
            let mut member: usize = 0
            while member < members.length() {
                if members⁅member⁆.index == function_index { return true }
                member = member + 1
            }
            index = index + 1
        }
        return false
    }

    micro check_function(mut self, module_index: usize, function_index: usize) -> unit {
        let function_decl: ValkyrieFunction = self._body.functions⁅function_index⁆
        if function_decl.is_lambda {
            return
        }
        self._current_module = module_index
        # 泛型模板不进入发射，其函数体由具体特化实例单独检查。
        if self._substitution.is_none() && (function_decl.type_parameters.length() > 0 || self.trait_member_template(module_index, function_index)
            || self.owner_has_unresolved_type_params(function_decl.owner_type)) {
            return
        }
        self._current_function = function_index
        self._current_owner_type = function_decl.owner_type
        let mut declared_return: utf8 = valkyrie_trim_type_text(function_decl.return_type)
        if function_decl.owner_type.length() > 0 && valkyrie_type_is_self(declared_return) { declared_return = function_decl.owner_type }
        let mut type_params: ArrayList<utf8> = ArrayList::new(function_decl.type_parameters.length() + 2)
        let mut tp_index: usize = 0
        while tp_index < function_decl.type_parameters.length() {
            type_params.push(function_decl.type_parameters⁅tp_index⁆)
            tp_index = tp_index + 1
        }
        let owner_params: [utf8] = if self._substitution.is_some() { [] }
            else { self.owner_type_active_parameters(function_decl.owner_type, module_index) }
        let mut owner_param_index: usize = 0
        while owner_param_index < owner_params.length() {
            if valkan_text_list_index(type_params, owner_params⁅owner_param_index⁆) < 0 {
                type_params.push(owner_params⁅owner_param_index⁆)
            }
            owner_param_index = owner_param_index + 1
        }
        # Generic and trait templates are checked only after substitution.
        # A closed body cannot acquire binders from unrelated implementations.
        self._current_type_parameters = type_params.to_array()
        self._current_locals.clear()
        self._local_frames.clear()
        if function_decl.has_body && !self.enter_local_frame(function_index) { return }
        self._loop_has_break = None

        let mut parameters: ArrayList<TypeId> = ArrayList::new(function_decl.parameters.length())
        let mut param_index: usize = 0
        while param_index < function_decl.parameters.length() {
            let param: ValkyrieParameter = function_decl.parameters⁅param_index⁆
            let mut p_ty: utf8 = valkyrie_trim_type_text(param.ty)
            if param.is_self && p_ty.length() == 0 {
                p_ty = function_decl.owner_type
            }
            if valkyrie_type_is_self(p_ty) && function_decl.owner_type.length() > 0 {
                p_ty = function_decl.owner_type
            }
            if p_ty.length() == 0 {
                self.fail_at_with_arguments(
                    Typecheck,
                    "valkyrie.typecheck.missing_param_type",
                    "",
                    [DiagnosticArgument { name: "param", value: param.name.name }],
                    module_index,
                    param.span
                )
                return
            }
            let parameter: ValkyrieCheckedType = self.body_annotation(p_ty, param.span)
            if !type_table_is_closed(self._hir_types, parameter.identity.unwrap()) {
                self.fail_at_with_arguments(
                    Typecheck,
                    "valkyrie.typecheck.unknown_param_type",
                    "",
                    [DiagnosticArgument { name: "type", value: p_ty }],
                    module_index,
                    param.span
                )
                return
            }
            parameters.push(parameter.identity.unwrap())
            if function_decl.has_body { self.declare_checked_local(param.name.name, parameter, param.is_mutable, param.span) }
            param_index = param_index + 1
        }
        let result: ValkyrieCheckedType = self.body_annotation(declared_return, function_decl.span)
        if !type_table_is_closed(self._hir_types, result.identity.unwrap()) {
            self.fail_at_with_arguments(
                Typecheck,
                "valkyrie.typecheck.unknown_return_type",
                "",
                [DiagnosticArgument { name: "type", value: declared_return }],
                module_index,
                function_decl.span
            )
            return
        }
        # Imports and contracts have a bound signature but no local frame.
        self._bound_signatures⁅function_index⁆ = Some(OpenSignature {parameters: parameters.to_array(), result: result.identity.unwrap()})
        if !function_decl.has_body { return }
        self._current_return_type = Some(result)
        let body_type: ValkyrieCheckedType = self.check_bound_block(function_decl.body_block, result)
        self._local_frames.clear()
        if self._failed {
            return
        }
        if self.block_exits(self._body, function_decl.body_block) { return }
        if self._body.blocks⁅function_decl.body_block as usize⁆.has_tail {
            self.constrain_return(body_type, function_decl.span)
            return
        }
        if !self.checked_unit(self.return_constraint()) {
            self.fail_at_with_arguments(
                Typecheck,
                "valkyrie.typecheck.missing_return",
                "",
                [DiagnosticArgument { name: "function", value: function_decl.name.name }],
                module_index,
                function_decl.span
            )
        }
    }

    micro check_lambda_body(mut self, function_index: i32, expected: Option<TypeId>) -> unit {
        let module: ValkyrieBodySyntax = self._body
        if function_index < 0 || function_index as usize >= module.functions.length() {
            return
        }
        let fn_decl: ValkyrieFunction = module.functions⁅function_index as usize⁆
        let saved_depth: usize = self._local_frames.length()
        if !self.enter_local_frame(function_index as usize) { return }
        self._demand.request(self._local_frames⁅saved_depth⁆.owner)
        let saved_function: usize = self._current_function
        self._current_function = function_index as usize
        let saved_locals: usize = self._current_locals.length()
        let saved_return_type: Option<ValkyrieCheckedType> = self._current_return_type
        let saved_loop: Option<bool> = self._loop_has_break
        let declared: utf8 = valkyrie_trim_type_text(fn_decl.return_type)
        self._current_return_type = None
        if declared.length() > 0 { self._current_return_type = Some(self.body_annotation(declared, fn_decl.span)) }
        else if expected.is_some() {
            let signature: TypeRecord = self._hir_types.records⁅expected.unwrap().value as usize⁆
            let result: TypeId = TypeId { value: signature.child_ids⁅signature.child_ids.length() - 1⁆ }
            self._current_return_type = Some(ValkyrieCheckedType { syntax: type_table_display(self._hir_types, result), identity: Some(result) })
        }
        self._loop_has_break = None
        let mut parameters: ArrayList<TypeId> = ArrayList::new(fn_decl.parameters.length())
        let mut param_index: usize = 0
        while param_index < fn_decl.parameters.length() {
            let param: ValkyrieParameter = fn_decl.parameters⁅param_index⁆
            let p_ty: utf8 = valkyrie_trim_type_text(param.ty)
            if p_ty.length() == 0 {
                self.fail_at_with_arguments(Typecheck, "valkyrie.typecheck.missing_param_type", "",
                    [DiagnosticArgument { name: "param", value: param.name.name }], self._current_module, param.span)
                break
            }
            let parameter: ValkyrieCheckedType = self.body_annotation(p_ty, param.span)
            if !type_table_is_closed(self._hir_types, parameter.identity.unwrap()) {
                self.fail_at_with_arguments(Typecheck, "valkyrie.typecheck.unknown_param_type", "",
                    [DiagnosticArgument { name: "type", value: p_ty }], self._current_module, param.span)
                break
            }
            parameters.push(parameter.identity.unwrap())
            self.declare_checked_local(param.name.name, parameter, param.is_mutable, param.span)
            param_index = param_index + 1
        }
        let body_type: ValkyrieCheckedType = self.check_bound_block(fn_decl.body_block, self.return_constraint())
        if !self._failed && !self.block_exits(module, fn_decl.body_block) {
            if module.blocks⁅fn_decl.body_block as usize⁆.has_tail { self.constrain_return(body_type, fn_decl.span) }
            else { self.constrain_empty_return(fn_decl.span) }
        }
        if !self._failed {
            match self._current_return_type {
                case Some(result):
                    let identity: TypeId = self.checked_id(result)
                    self._bound_signatures⁅function_index as usize⁆ = Some(OpenSignature {parameters: parameters.to_array(), result: identity})
                case None: self.fail_at_with_arguments(Typecheck, "valkyrie.typecheck.unknown_return_type", "",
                    [DiagnosticArgument { name: "type", value: declared }], self._current_module, fn_decl.span)
            }
        }
        self._local_frames.truncate(saved_depth)
        self._current_function = saved_function
        self._current_locals.truncate(saved_locals)
        self._current_return_type = saved_return_type
        self._loop_has_break = saved_loop
    }

    # ── 类型驻留身份 API ─────────────────────────────────────────
    # 类型文本只在语法边界驻留一次为 TypeId；形状与子类型判定读记录的
    # TypeConstructor 与子 TypeId，不再用显示文本做 starts_with / slice 反解析。

    micro type_id_of(mut self, ty: utf8) -> i32 {
        return valkyrie_type_store_intern(self._type_store, ty)
    }

    micro type_constructor_of(mut self, ty: utf8) -> TypeConstructor {
        let type_id: i32 = self.type_id_of(ty)
        return valkyrie_type_store_constructor(self._type_store, type_id)
    }

    micro type_shape_is_nominal(mut self, ty: utf8) -> bool {
        return valkyrie_constructor_is_nominal(self.type_constructor_of(ty))
    }

    micro type_shape_is_array(mut self, ty: utf8) -> bool {
        return valkyrie_constructor_is_array(self.type_constructor_of(ty))
    }

    micro type_shape_is_reference(mut self, ty: utf8) -> bool {
        return valkyrie_constructor_is_reference(self.type_constructor_of(ty))
    }

    micro type_shape_is_pointer(mut self, ty: utf8) -> bool {
        return valkyrie_constructor_is_pointer(self.type_constructor_of(ty))
    }

    micro type_shape_is_function(mut self, ty: utf8) -> bool {
        return valkyrie_constructor_is_function(self.type_constructor_of(ty))
    }

    micro type_shape_is_tuple(mut self, ty: utf8) -> bool {
        return valkyrie_constructor_is_tuple(self.type_constructor_of(ty))
    }

    micro type_shape_is_optional(mut self, ty: utf8) -> bool {
        return valkyrie_constructor_is_optional(self.type_constructor_of(ty))
    }

    # 单子类型构造（数组/引用/指针/可选）的目标显示文本。
    micro type_inner_text(mut self, ty: utf8) -> utf8 {
        let type_id: i32 = self.type_id_of(ty)
        return valkyrie_type_store_child_text(self._type_store, type_id, 0)
    }

    # 参数/元素个数：函数不含返回值，元组为各元素；其他形状为 0 或子类型数。
    micro type_parameter_count(mut self, ty: utf8) -> usize {
        let type_id: i32 = self.type_id_of(ty)
        let count: usize = valkyrie_type_store_child_count(self._type_store, type_id)
        let constructor: TypeConstructor = valkyrie_type_store_constructor(self._type_store, type_id)
        if valkyrie_constructor_is_function(constructor) && count > 0 {
            return count - 1
        }
        return count
    }

    micro type_parameter_text(mut self, ty: utf8, index: usize) -> utf8 {
        let type_id: i32 = self.type_id_of(ty)
        return valkyrie_type_store_child_text(self._type_store, type_id, index)
    }

    micro type_return_text(mut self, ty: utf8) -> utf8 {
        let type_id: i32 = self.type_id_of(ty)
        let count: usize = valkyrie_type_store_child_count(self._type_store, type_id)
        if count == 0 {
            return ""
        }
        return valkyrie_type_store_child_text(self._type_store, type_id, count - 1)
    }

    micro type_mutable_of(mut self, ty: utf8) -> bool {
        let type_id: i32 = self.type_id_of(ty)
        return valkyrie_type_store_mutable(self._type_store, type_id)
    }
}
