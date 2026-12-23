namespace nyar.language.valkyrie;

using nyar.language.valkyrie;

using std.collection::{ArrayList};
using std.io;
using std.data.text.valkyrie;
using nyar.language.valkyrie.hir;

# Valkyrie 语义分析：跨包符号绑定、泛型实例化、类型检查与 HIR 构造。
# 每个失败仅记录首个诊断；调用方按 stage 判断失败归因。

imply ValkyrieAnalyzer {
    micro flags_hir_members(self, module: ValkyrieModule, flags_decl: ValkyrieFlags) -> [HirFlagMember] {
        let mut members: ArrayList<HirFlagMember> = ArrayList::new(flags_decl.members.length())
        let mut index: usize = 0
        while index < flags_decl.members.length() {
            let member: ValkyrieFlagMember = flags_decl.members⁅index⁆
            let mut value: i64 = 0
            if member.value_expr >= 0 {
                let evaluated: i64 = valkyrie_flags_eval(module, flags_decl, member.value_expr, 0)
                if evaluated >= 0 {
                    value = evaluated
                }
            }
            members.push(HirFlagMember {
                name: member.name,
                value: "{value}"
            })
            index = index + 1
        }
        return members.to_array()
    }

    micro enum_declaration_variants(self, type_name: utf8) -> [utf8] {
        let base: utf8 = valkyrie_type_last_segment(valkyrie_type_base(type_name))
        let mut cursor: i64 = self._type_index.lookup(base)
        while cursor >= 0 {
            let entry: ValkyrieTypeIndexEntry = self._type_entries⁅cursor as usize⁆
            if entry.kind == 2 as i32 {
                let module: ValkyrieModule = self._modules⁅entry.module_index⁆
                let item: ValkyrieEnum = module.enum_declarations⁅entry.decl_index⁆
                if self.type_declaration_matches_key(type_name, entry.module_index, item.name.name) {
                    if item.name.name == base || item.name.name == type_name {
                        return item.variants
                    }
                }
            }
            cursor = self._type_next⁅cursor as usize⁆
        }
        return []
    }

    micro enum_type_exists(self, type_name: utf8) -> bool {
        let base: utf8 = valkyrie_type_last_segment(valkyrie_type_base(type_name))
        let mut cursor: i64 = self._type_index.lookup(base)
        while cursor >= 0 {
            let entry: ValkyrieTypeIndexEntry = self._type_entries⁅cursor as usize⁆
            if entry.kind == 2 as i32 {
                let module: ValkyrieModule = self._modules⁅entry.module_index⁆
                let item: ValkyrieEnum = module.enum_declarations⁅entry.decl_index⁆
                if self.type_declaration_matches_key(type_name, entry.module_index, item.name.name) {
                    if item.name.name == base || item.name.name == type_name {
                        return true
                    }
                }
            }
            cursor = self._type_next⁅cursor as usize⁆
        }
        return false
    }

    micro enum_has_variant(self, type_name: utf8, variant: utf8) -> bool {
        return valkan_string_list_contains(self.enum_declaration_variants(type_name), variant)
    }

    micro flags_type_exists(self, type_name: utf8) -> bool {
        let base: utf8 = valkyrie_type_last_segment(valkyrie_type_base(type_name))
        let mut cursor: i64 = self._type_index.lookup(base)
        while cursor >= 0 {
            let entry: ValkyrieTypeIndexEntry = self._type_entries⁅cursor as usize⁆
            if entry.kind == 3 as i32 {
                let module: ValkyrieModule = self._modules⁅entry.module_index⁆
                let item: ValkyrieFlags = module.flag_declarations⁅entry.decl_index⁆
                if self.type_declaration_matches_key(type_name, entry.module_index, item.name.name) {
                    if item.name.name == base || item.name.name == type_name {
                        return true
                    }
                }
            }
            cursor = self._type_next⁅cursor as usize⁆
        }
        return false
    }

    micro flags_valid_mask(self, type_name: utf8) -> i64 {
        let base: utf8 = valkyrie_type_last_segment(valkyrie_type_base(type_name))
        let mut cursor: i64 = self._type_index.lookup(base)
        while cursor >= 0 {
            let entry: ValkyrieTypeIndexEntry = self._type_entries⁅cursor as usize⁆
            if entry.kind == 3 as i32 {
                let module: ValkyrieModule = self._modules⁅entry.module_index⁆
                let item: ValkyrieFlags = module.flag_declarations⁅entry.decl_index⁆
                if self.type_declaration_matches_key(type_name, entry.module_index, item.name.name) {
                    if item.name.name == base || item.name.name == type_name {
                        let mut mask: i64 = 0
                        let mut member_index: usize = 0
                        while member_index < item.members.length() {
                            let member: ValkyrieFlagMember = item.members⁅member_index⁆
                            if member.value_expr >= 0 {
                                let value: i64 = valkyrie_flags_eval(module, item, member.value_expr, 0)
                                if value > 0 {
                                    mask = mask | value
                                }
                            }
                            member_index = member_index + 1
                        }
                        return mask
                    }
                }
            }
            cursor = self._type_next⁅cursor as usize⁆
        }
        return 0
    }

    micro flags_has_member(self, type_name: utf8, member: utf8) -> bool {
        let base: utf8 = valkyrie_type_last_segment(valkyrie_type_base(type_name))
        let mut cursor: i64 = self._type_index.lookup(base)
        while cursor >= 0 {
            let entry: ValkyrieTypeIndexEntry = self._type_entries⁅cursor as usize⁆
            if entry.kind == 3 as i32 {
                let module: ValkyrieModule = self._modules⁅entry.module_index⁆
                let item: ValkyrieFlags = module.flag_declarations⁅entry.decl_index⁆
                if self.type_declaration_matches_key(type_name, entry.module_index, item.name.name) {
                    if item.name.name == base || item.name.name == type_name {
                        let mut member_index: usize = 0
                        while member_index < item.members.length() {
                            if item.members⁅member_index⁆.name == member {
                                return true
                            }
                            member_index = member_index + 1
                        }
                    }
                }
            }
            cursor = self._type_next⁅cursor as usize⁆
        }
        return false
    }

    micro unite_declaration_variants(self, type_name: utf8) -> [ValkyrieVariant] {
        let base: utf8 = valkyrie_type_last_segment(valkyrie_type_base(type_name))
        let mut cursor: i64 = self._type_index.lookup(base)
        while cursor >= 0 {
            let entry: ValkyrieTypeIndexEntry = self._type_entries⁅cursor as usize⁆
            if entry.kind == 1 as i32 {
                let module: ValkyrieModule = self._modules⁅entry.module_index⁆
                let item: ValkyrieUnite = module.unites⁅entry.decl_index⁆
                if self.type_declaration_matches_key(type_name, entry.module_index, item.name.name) {
                    if item.name.name == base || item.name.name == type_name {
                        return item.variants
                    }
                }
            }
            cursor = self._type_next⁅cursor as usize⁆
        }
        return []
    }

    micro unite_has_variant(self, type_name: utf8, variant_name: utf8) -> bool {
        let variants: [ValkyrieVariant] = self.unite_declaration_variants(type_name)
        let mut index: usize = 0
        while index < variants.length() {
            if variants⁅index⁆.name == variant_name {
                return true
            }
            index = index + 1
        }
        return false
    }

    micro unite_variant_fields(self, type_name: utf8, variant_name: utf8) -> [ValkyrieField] {
        let variants: [ValkyrieVariant] = self.unite_declaration_variants(type_name)
        let mut index: usize = 0
        while index < variants.length() {
            if variants⁅index⁆.name == variant_name {
                return variants⁅index⁆.fields
            }
            index = index + 1
        }
        return []
    }

    micro unite_type_parameters(self, type_name: utf8) -> [utf8] {
        let base: utf8 = valkyrie_type_last_segment(valkyrie_type_base(type_name))
        let mut cursor: i64 = self._type_index.lookup(base)
        while cursor >= 0 {
            let entry: ValkyrieTypeIndexEntry = self._type_entries⁅cursor as usize⁆
            if entry.kind == 1 as i32 {
                let module: ValkyrieModule = self._modules⁅entry.module_index⁆
                let item: ValkyrieUnite = module.unites⁅entry.decl_index⁆
                if self.type_declaration_matches_key(type_name, entry.module_index, item.name.name) {
                    if item.name.name == base || item.name.name == type_name {
                        return item.type_parameters
                    }
                }
            }
            cursor = self._type_next⁅cursor as usize⁆
        }
        return []
    }

    # 所有者类型中真正仍处于未解析状态的类型形参名（排除具体类型实参）。
    micro owner_type_active_parameters(self, owner_type: utf8) -> [utf8] {
        let owner_args: [utf8] = valkyrie_owner_type_parameters(owner_type)
        if owner_args.length() == 0 {
            return []
        }
        let base: utf8 = valkyrie_type_last_segment(valkyrie_type_base(owner_type))
        let mut declared: [utf8] = []
        let mut found_declaration: bool = false
        let mut cursor: i64 = self._type_index.lookup(base)
        while cursor >= 0 {
            let entry: ValkyrieTypeIndexEntry = self._type_entries⁅cursor as usize⁆
            let module: ValkyrieModule = self._modules⁅entry.module_index⁆
            if entry.kind == 0 as i32 {
                let item: ValkyrieStructure = module.structures⁅entry.decl_index⁆
                if item.name.name == base {
                    declared = item.type_parameters
                    found_declaration = true
                    break
                }
            }
            else if entry.kind == 1 as i32 {
                let item: ValkyrieUnite = module.unites⁅entry.decl_index⁆
                if item.name.name == base {
                    declared = item.type_parameters
                    found_declaration = true
                    break
                }
            }
            else if entry.kind == 4 as i32 {
                let item: ValkyrieTrait = module.traits⁅entry.decl_index⁆
                if item.name.name == base {
                    declared = item.type_parameters
                    found_declaration = true
                    break
                }
            }
            cursor = self._type_next⁅cursor as usize⁆
        }
        # 元组等结构所有者没有具名声明，参数本身即未解析形参。
        if !found_declaration {
            return owner_args
        }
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

    micro pattern_binding_layout(self, pattern: ValkyriePattern, type_name: utf8) -> ValkyriePatternLayout {
        let fields: [ValkyrieField] = self.unite_variant_fields(type_name, pattern.text)
        let params: [utf8] = self.unite_type_parameters(type_name)
        let args: [utf8] = valkyrie_type_arguments(type_name)
        match pattern.kind {
            case VariantName:
                if fields.length() > 0 {
                    return ValkyriePatternLayout {
                        ok: false,
                        message: "变体 " ++ pattern.text ++ " 需要绑定字段",
                        field_names: [],
                        binding_types: []
                    }
                }
                return ValkyriePatternLayout { ok: true, message: "", field_names: [], binding_types: [] }
            case VariantPositional:
                if pattern.bindings.length() != fields.length() {
                    return ValkyriePatternLayout {
                        ok: false,
                        message: "变体 " ++ pattern.text ++ " 需要 " ++ "{fields.length()}" ++ " 个绑定，实际 " ++ "{pattern.bindings.length()}",
                        field_names: [],
                        binding_types: []
                    }
                }
                let mut names: ArrayList<utf8> = ArrayList::new(fields.length())
                let mut types: ArrayList<utf8> = ArrayList::new(fields.length())
                let mut index: usize = 0
                while index < fields.length() {
                    names.push(fields⁅index⁆.name)
                    types.push(self.valkyrie_substitute_type(fields⁅index⁆.ty, params, args))
                    index = index + 1
                }
                return ValkyriePatternLayout { ok: true, message: "", field_names: names.to_array(), binding_types: types.to_array() }
            case VariantRecord:
                let mut names: ArrayList<utf8> = ArrayList::new(pattern.bindings.length())
                let mut types: ArrayList<utf8> = ArrayList::new(pattern.bindings.length())
                let mut index: usize = 0
                while index < pattern.bindings.length() {
                    let binding_name: utf8 = pattern.bindings⁅index⁆
                    let field_name: utf8 = if index < pattern.binding_fields.length() && pattern.binding_fields⁅index⁆.length() > 0 {
                        pattern.binding_fields⁅index⁆
                    }
                    else {
                        binding_name
                    }
                    let mut found: i32 = -1
                    let mut field_index: usize = 0
                    while field_index < fields.length() {
                        if fields⁅field_index⁆.name == field_name {
                            found = field_index as i32
                        }
                        field_index = field_index + 1
                    }
                    if found < 0 {
                        return ValkyriePatternLayout {
                            ok: false,
                            message: "变体 " ++ pattern.text ++ " 不存在字段 " ++ field_name,
                            field_names: [],
                            binding_types: []
                        }
                    }
                    names.push(field_name)
                    types.push(self.valkyrie_substitute_type(fields⁅found as usize⁆.ty, params, args))
                    index = index + 1
                }
                return ValkyriePatternLayout { ok: true, message: "", field_names: names.to_array(), binding_types: types.to_array() }
            case Literal:
                return ValkyriePatternLayout { ok: true, message: "", field_names: [], binding_types: [] }
        }
    }

    # 在自举身份表中按规范身份查找类型文本；键是身份，不是短名集合。
    micro primitive_entry_for_type(self, type_name: utf8) -> i32 {
        let normalized: utf8 = valkyrie_normalize_separators(valkyrie_trim_type_text(type_name))
        let base_text: utf8 = valkyrie_normalize_separators(valkyrie_type_base(normalized))
        let base: utf8 = valkyrie_type_last_segment(base_text)
        if base.length() == 0 {
            return -1
        }
        if base_text.length() > base.length() {
            let direct: i64 = self._primitive_identity_index.lookup(base_text)
            if direct >= 0 {
                return direct as i32
            }
        }
        # 自举路径上 std 尚不可见时，按身份表自身的声明名条目定位。
        let mut found: i32 = -1
        let mut index: usize = 0
        while index < self._primitive_entries.length() {
            let entry: ValkyriePrimitiveEntry = self._primitive_entries⁅index⁆
            if entry.name == base || valkyrie_type_last_segment(entry.identity) == base {
                if found >= 0 && found != index as i32 {
                    return -1
                }
                found = index as i32
            }
            index = index + 1
        }
        return found
    }

    micro type_is_primitive_kind(self, type_name: utf8, kind: i32) -> bool {
        let slot: i32 = self.primitive_entry_for_type(type_name)
        if slot < 0 {
            return false
        }
        return self._primitive_entries⁅slot as usize⁆.kind == kind
    }

    # 自举类型判定：语言语法事实（bool/unit/void）与 `[primitive]` 身份表查询。
    micro type_is_language_builtin(self, type_name: utf8) -> bool {
        let normalized: utf8 = valkyrie_trim_type_text(type_name)
        if valkyrie_type_is_bool(normalized) || valkyrie_type_is_unit(normalized) {
            return true
        }
        return self.primitive_entry_for_type(normalized) >= 0
    }

    micro type_is_known(mut self, raw_type: utf8) -> bool {
        self._prof_known_count = self._prof_known_count + 1
        return self.type_is_known_impl(raw_type)
    }

    micro type_is_known_impl(self, raw_type: utf8) -> bool {
        let ty: utf8 = valkyrie_trim_type_text(raw_type)
        if ty.length() == 0 {
            return true
        }
        if valkyrie_type_is_self(ty) {
            return self._current_owner_type.length() > 0
        }
        if self.type_is_language_builtin(ty) {
            return true
        }
        if self.type_shape_is_optional(ty) {
            return self.type_is_known(self.type_inner_text(ty))
        }
        if self.type_shape_is_function(ty) {
            let param_count: usize = self.type_parameter_count(ty)
            let mut param_index: usize = 0
            while param_index < param_count {
                if !self.type_is_known(valkyrie_strip_mut_prefix(self.type_parameter_text(ty, param_index))) {
                    return false
                }
                param_index = param_index + 1
            }
            return self.type_is_known(self.type_return_text(ty))
        }
        if self.type_shape_is_array(ty) || self.type_shape_is_reference(ty) || self.type_shape_is_pointer(ty) {
            return self.type_is_known(self.type_inner_text(ty))
        }
        if self.type_shape_is_tuple(ty) {
            let part_count: usize = self.type_parameter_count(ty)
            let mut part_index: usize = 0
            while part_index < part_count {
                if !self.type_is_known(self.type_parameter_text(ty, part_index).trim()) {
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
        if self.type_is_language_builtin(base) {
            return true
        }
        return self.user_type_exists(base)
    }

    micro structure_like_type_exists(self, name: utf8) -> bool {
        let base: utf8 = valkyrie_type_last_segment(valkyrie_type_base(name))
        let mut cursor: i64 = self._type_index.lookup(base)
        while cursor >= 0 {
            let entry: ValkyrieTypeIndexEntry = self._type_entries⁅cursor as usize⁆
            if entry.kind == 0 as i32 || entry.kind == 1 as i32 || entry.kind == 3 as i32 {
                if self.type_declaration_matches_key(name, entry.module_index, entry.name) {
                    return true
                }
            }
            cursor = self._type_next⁅cursor as usize⁆
        }
        return false
    }

    micro trait_type_exists(self, name: utf8) -> bool {
        let base: utf8 = valkyrie_type_last_segment(valkyrie_type_base(name))
        let mut cursor: i64 = self._type_index.lookup(base)
        while cursor >= 0 {
            let entry: ValkyrieTypeIndexEntry = self._type_entries⁅cursor as usize⁆
            if entry.kind == 4 as i32 {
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

    # host_provider_declaration 已删除：旧接口以 -1 同时表示未绑定与冲突（把多种失败
    # 压缩成一个哨兵）。改由 provider_resolution 返回 unite ProviderResolution，消费者穷尽
    # match，Selected 经 provider_selected_implementation 取实现声明，Ambiguous/NoCandidate 各为独立分支。

    # 种子语义：host_contract 注解加空函数体等同无体外部声明。
    micro host_declaration_empty_body(self, module_index: usize, decl: ValkyrieFunction) -> bool {
        if !decl.has_body || decl.body_block < 0 {
            return false
        }
        let host_module: ValkyrieModule = self._modules⁅module_index⁆
        if (decl.body_block as usize) >= host_module.blocks.length() {
            return false
        }
        let block: ValkyrieBlock = host_module.blocks⁅decl.body_block as usize⁆
        return block.statements.length() == 0 && !block.has_tail
    }

    # 调用目标解析：x86_64 算子声明映射到后端内建符号，无函数体主机合同映射到提供者。
    # 目标算子声明只保留结构化属性判断；具体操作由 `ProviderOperation` 在绑定期结算，
    # 分析阶段不再生成 `__x64_op.*` 机器符号文本。
    micro valkyrie_x64_operator_attr_present(self, attr: ValkyrieAttribute) -> bool {
        if attr.name == "x86_64_operator" && attr.arguments.length() > 0 {
            return true
        }
        return false
    }

    # 符号是否解析到机器算子目标：按声明属性结构化判定，不检查目标文本前缀。
    micro symbol_resolves_x64_operator(self, symbol: ValkyrieFunctionSymbol) -> bool {
        if symbol.module_index >= self._modules.length() {
            return false
        }
        let module: ValkyrieModule = self._modules⁅symbol.module_index⁆
        if symbol.function_index >= module.functions.length() {
            return false
        }
        let decl: ValkyrieFunction = module.functions⁅symbol.function_index⁆
        let mut attr_index: usize = 0
        while attr_index < decl.attributes.length() {
            if self.valkyrie_x64_operator_attr_present(decl.attributes⁅attr_index⁆) {
                return true
            }
            attr_index = attr_index + 1
        }
        if !self.declaration_is_host_provider(symbol.module_index, decl) {
            return false
        }
        match self.provider_resolution(symbol.declaration_id) {
            case Selected { binding }:
                let provider_index: i32 = self.provider_selected_implementation(binding)
                if provider_index < 0 || (provider_index as usize) >= self._symbols.length() {
                    return false
                }
                let provider_symbol: ValkyrieFunctionSymbol = self._symbols⁅provider_index as usize⁆
                if provider_symbol.module_index >= self._modules.length() {
                    return false
                }
                let provider_module: ValkyrieModule = self._modules⁅provider_symbol.module_index⁆
                if provider_symbol.function_index >= provider_module.functions.length() {
                    return false
                }
                let provider_decl: ValkyrieFunction = provider_module.functions⁅provider_symbol.function_index⁆
                let mut provider_attr_index: usize = 0
                while provider_attr_index < provider_decl.attributes.length() {
                    if self.valkyrie_x64_operator_attr_present(provider_decl.attributes⁅provider_attr_index⁆) {
                        return true
                    }
                    provider_attr_index = provider_attr_index + 1
                }
                return false
            case Ambiguous { candidates }:
                # 多个不同实现同时适用：无唯一绑定可确认机器能力；歧义证据已落冲突集，
                # 呈现层依 candidates 报告，本谓词返回 false 但分支独立于 NoCandidate。
                return false
            case NoCandidate:
                return false
        }

    # 声明是否走 host_contract 提供者解析：无函数体或提供者体为空。
    micro declaration_is_host_provider(self, module_index: usize, decl: ValkyrieFunction) -> bool {
        let mut attr_index: usize = 0
        while attr_index < decl.attributes.length() {
            let attr: ValkyrieAttribute = decl.attributes⁅attr_index⁆
            if attr.name == "host_contract" && (!decl.has_body || self.host_declaration_empty_body(module_index, decl)) {
                return true
            }
            attr_index = attr_index + 1
        }
        return false
    }

    micro resolve_target_symbol(self, chosen: ValkyrieFunctionSymbol) -> utf8 {
        if chosen.module_index >= self._modules.length() {
            return chosen.symbol
        }
        let module: ValkyrieModule = self._modules⁅chosen.module_index⁆
        if chosen.function_index >= module.functions.length() {
            return chosen.symbol
        }
        let decl: ValkyrieFunction = module.functions⁅chosen.function_index⁆
        let mut attr_index: usize = 0
        while attr_index < decl.attributes.length() {
            let attr: ValkyrieAttribute = decl.attributes⁅attr_index⁆
            if self.valkyrie_x64_operator_attr_present(attr) {
                return chosen.symbol
            }
            if attr.name == "host_contract"
                && (!decl.has_body || self.host_declaration_empty_body(chosen.module_index, decl)) {
                match self.provider_resolution(chosen.declaration_id) {
                    case Selected { binding }:
                        let provider_index: i32 = self.provider_selected_implementation(binding)
                        if provider_index >= 0 && (provider_index as usize) < self._symbols.length() {
                            # 成功绑定的 provider 符号只作去重索引与诊断显示；机器操作经 ProviderOperation 传递。
                            let provider_symbol: ValkyrieFunctionSymbol = self._symbols⁅provider_index as usize⁆
                            return provider_symbol.symbol
                        }
                    case Ambiguous { candidates }:
                        # 歧义不选任一实现，交由呈现层依冲突集报告；本函数不返回任一 provider 符号。
                        ()
                    case NoCandidate:
                        ()
                }
            }
            attr_index = attr_index + 1
        }
        return chosen.symbol
    }

    micro check_function(mut self, module_index: usize, function_index: usize) -> unit {
        let function_decl: ValkyrieFunction = self._modules⁅module_index⁆.functions⁅function_index⁆
        if !function_decl.has_body {
            return
        }
        if function_decl.name.name.starts_with("$lambda_") {
            return
        }
        self._current_module = module_index
        # 泛型模板不进入发射，其函数体由具体特化实例单独检查。
        if function_decl.type_parameters.length() > 0
            || self.owner_has_unresolved_type_params(function_decl.owner_type) {
            return
        }
        self._current_function = function_index
        self._current_owner_type = function_decl.owner_type
        self._current_return_type = valkyrie_trim_type_text(function_decl.return_type)
        if self._current_return_type.length() == 0 {
            let unit_type: utf8 = "unit"
            self._current_return_type = unit_type
        }
        if function_decl.owner_type.length() > 0 && valkyrie_type_is_self(self._current_return_type) {
            self._current_return_type = function_decl.owner_type
        }
        let mut type_params: ArrayList<utf8> = ArrayList::new(function_decl.type_parameters.length() + 2)
        let mut tp_index: usize = 0
        while tp_index < function_decl.type_parameters.length() {
            type_params.push(function_decl.type_parameters⁅tp_index⁆)
            tp_index = tp_index + 1
        }
        let owner_params: [utf8] = self.owner_type_active_parameters(function_decl.owner_type)
        let mut owner_param_index: usize = 0
        while owner_param_index < owner_params.length() {
            if valkan_text_list_index(type_params, owner_params⁅owner_param_index⁆) < 0 {
                type_params.push(owner_params⁅owner_param_index⁆)
            }
            owner_param_index = owner_param_index + 1
        }
        let owner_base_name: utf8 = self.method_owner_key_resolved(self.qualify_type_identity(function_decl.owner_type, module_index, type_params.to_array()))
        let owner_short_name: utf8 = valkyrie_type_last_segment(valkyrie_type_base(owner_base_name))
        if owner_base_name.length() > 0 {
            let mut trait_cursor: i64 = self._type_index.lookup(owner_short_name)
            while trait_cursor >= 0 {
                let trait_entry: ValkyrieTypeIndexEntry = self._type_entries⁅trait_cursor as usize⁆
                if trait_entry.kind == 4 as i32 && trait_entry.name == owner_short_name {
                    let trait_module: ValkyrieModule = self._modules⁅trait_entry.module_index⁆
                    let trait_decl: ValkyrieTrait = trait_module.traits⁅trait_entry.decl_index⁆
                    let mut ai: usize = 0
                    while ai < trait_decl.assoc_names.length() {
                        if valkan_text_list_index(type_params, trait_decl.assoc_names⁅ai⁆) < 0 {
                            type_params.push(trait_decl.assoc_names⁅ai⁆)
                        }
                        ai = ai + 1
                    }
                }
                trait_cursor = self._type_next⁅trait_cursor as usize⁆
            }
            let mut impl_cursor: i64 = self._impl_owner_index.lookup(owner_base_name)
            while impl_cursor >= 0 {
                let impl_entry: ValkyrieTraitImplIndexEntry = self._impl_entries⁅impl_cursor as usize⁆
                let impl_module: ValkyrieModule = self._modules⁅impl_entry.module_index⁆
                let impl_item: ValkyrieTraitImpl = impl_module.trait_impls⁅impl_entry.impl_index⁆
                if self.method_owner_key_resolved(self.qualify_type_identity(impl_item.owner_type, impl_entry.module_index, valkan_empty_strings(0))) == owner_base_name {
                    let mut ai: usize = 0
                    while ai < impl_item.assoc_names.length() {
                        if valkan_text_list_index(type_params, impl_item.assoc_names⁅ai⁆) < 0 {
                            type_params.push(impl_item.assoc_names⁅ai⁆)
                        }
                        ai = ai + 1
                    }
                }
                impl_cursor = self._impl_next⁅impl_cursor as usize⁆
            }
        }
        self._current_type_parameters = type_params.to_array()
        self._current_locals = ArrayList::new(0)
        self._current_loop_depth = 0
        self._current_has_return = false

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
            if !self.type_is_known(p_ty) {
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
            self._current_locals.push(ValkyrieLocal {
                name: param.name.name,
                ty: p_ty,
                is_mutable: param.is_mutable
            })
            param_index = param_index + 1
        }
        if !self.type_is_known(self._current_return_type) {
            self.fail_at_with_arguments(
                Typecheck,
                "valkyrie.typecheck.unknown_return_type",
                "",
                [DiagnosticArgument { name: "type", value: self._current_return_type }],
                module_index,
                function_decl.span
            )
            return
        }

        let body_started: i64 = std.io.monotonic()
        let body_type: utf8 = self.check_block(function_decl.body_block, self._current_return_type)
        let body_ms: i64 = std.io.monotonic() - body_started
        if body_ms >= 20 {
            if self._stage_log {
                std.io.print_line("valkyrie.stage fnbody {module_index}/{function_index} {body_ms}ms {function_decl.name.name} exprs={self._modules⁅module_index⁆.expressions.length()} stmts={self._modules⁅module_index⁆.statements.length()}")
            }
        }
        if self._failed {
            return
        }
        let returns_unit: bool = self.type_is_unit_identity(self._current_return_type)
        if !returns_unit && !self.type_is_unit_identity(body_type) && body_type.length() > 0 {
            if !self.types_compatible(self._current_return_type, body_type, -1) {
                self.fail_at_with_arguments(
                    Typecheck,
                    "valkyrie.typecheck.return_mismatch",
                    "",
                    [
                        DiagnosticArgument { name: "expected", value: self._current_return_type },
                        DiagnosticArgument { name: "actual", value: body_type }
                    ],
                    module_index,
                    function_decl.span
                )
                return
            }
            self._current_has_return = true
        }
        if !self.type_is_unit_identity(self._current_return_type) && !self._current_has_return {
            # 种子语义：host_contract 注解加空体等同外部声明，由 provider 在链接期绑定，豁免 return 检查。
            let is_host_declaration: bool = val_has_attribute(function_decl.attributes, "host_contract")
                && self.host_declaration_empty_body(module_index, function_decl)
            if !is_host_declaration {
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
    }

    micro check_lambda_body(mut self, function_index: i32) -> unit {
        let module: ValkyrieModule = self._modules⁅self._current_module⁆
        if function_index < 0 || function_index as usize >= module.functions.length() {
            return
        }
        let fn_decl: ValkyrieFunction = module.functions⁅function_index as usize⁆
        let saved_locals: [ValkyrieLocal] = self._current_locals.to_array()
        let saved_return_type: utf8 = self._current_return_type
        let saved_loop_depth: i32 = self._current_loop_depth
        let saved_has_return: bool = self._current_has_return
        let lambda_return: utf8 = valkyrie_trim_type_text(fn_decl.return_type)
        let unit_text: utf8 = "unit"
        let mut resolved_return: utf8 = lambda_return
        if resolved_return.length() == 0 {
            resolved_return = unit_text
        }
        self._current_return_type = resolved_return
        self._current_loop_depth = 0
        self._current_has_return = false
        let mut param_index: usize = 0
        while param_index < fn_decl.parameters.length() {
            let param: ValkyrieParameter = fn_decl.parameters⁅param_index⁆
            let p_ty: utf8 = valkyrie_trim_type_text(param.ty)
            if p_ty.length() > 0 {
                self._current_locals.push(ValkyrieLocal {
                    name: param.name.name,
                    ty: p_ty,
                    is_mutable: param.is_mutable
                })
            }
            param_index = param_index + 1
        }
        let body_type: utf8 = self.check_block(fn_decl.body_block, self._current_return_type)
        let returns_unit: bool = self.type_is_unit_identity(self._current_return_type)
        if !self._failed && !returns_unit && !self.type_is_unit_identity(body_type) && body_type.length() > 0 {
            if !self.types_compatible(self._current_return_type, body_type, -1) {
                self.fail_at_with_arguments(
                    Typecheck,
                    "valkyrie.typecheck.return_mismatch",
                    "",
                    [
                        DiagnosticArgument { name: "expected", value: self._current_return_type },
                        DiagnosticArgument { name: "actual", value: body_type }
                    ],
                    self._current_module,
                    fn_decl.span
                )
            }
        }
        self.restore_locals(saved_locals)
        self._current_return_type = saved_return_type
        self._current_loop_depth = saved_loop_depth
        self._current_has_return = saved_has_return
    }

    # ── 类型驻留身份 API ─────────────────────────────────────────
    # 类型文本只在语法边界驻留一次为 TypeId；形状与子类型判定读记录的
    # TypeConstructor 与子 TypeId，不再用显示文本做 starts_with / slice 反解析。

    micro type_id_of(self, ty: utf8) -> i32 {
        return valkyrie_type_store_intern(self._type_store, ty)
    }

    micro type_constructor_of(self, ty: utf8) -> TypeConstructor {
        let type_id: i32 = self.type_id_of(ty)
        return valkyrie_type_store_constructor(self._type_store, type_id)
    }

    micro type_shape_is_nominal(self, ty: utf8) -> bool {
        return valkyrie_constructor_is_nominal(self.type_constructor_of(ty))
    }

    micro type_shape_is_array(self, ty: utf8) -> bool {
        return valkyrie_constructor_is_array(self.type_constructor_of(ty))
    }

    micro type_shape_is_reference(self, ty: utf8) -> bool {
        return valkyrie_constructor_is_reference(self.type_constructor_of(ty))
    }

    micro type_shape_is_pointer(self, ty: utf8) -> bool {
        return valkyrie_constructor_is_pointer(self.type_constructor_of(ty))
    }

    micro type_shape_is_function(self, ty: utf8) -> bool {
        return valkyrie_constructor_is_function(self.type_constructor_of(ty))
    }

    micro type_shape_is_tuple(self, ty: utf8) -> bool {
        return valkyrie_constructor_is_tuple(self.type_constructor_of(ty))
    }

    micro type_shape_is_optional(self, ty: utf8) -> bool {
        return valkyrie_constructor_is_optional(self.type_constructor_of(ty))
    }

    # 单子类型构造（数组/引用/指针/可选）的目标显示文本。
    micro type_inner_text(self, ty: utf8) -> utf8 {
        let type_id: i32 = self.type_id_of(ty)
        return valkyrie_type_store_child_text(self._type_store, type_id, 0)
    }

    # 参数/元素个数：函数不含返回值，元组为各元素；其他形状为 0 或子类型数。
    micro type_parameter_count(self, ty: utf8) -> usize {
        let type_id: i32 = self.type_id_of(ty)
        let count: usize = valkyrie_type_store_child_count(self._type_store, type_id)
        let constructor: TypeConstructor = valkyrie_type_store_constructor(self._type_store, type_id)
        if valkyrie_constructor_is_function(constructor) && count > 0 {
            return count - 1
        }
        return count
    }

    micro type_parameter_text(self, ty: utf8, index: usize) -> utf8 {
        let type_id: i32 = self.type_id_of(ty)
        return valkyrie_type_store_child_text(self._type_store, type_id, index)
    }

    micro type_return_text(self, ty: utf8) -> utf8 {
        let type_id: i32 = self.type_id_of(ty)
        let count: usize = valkyrie_type_store_child_count(self._type_store, type_id)
        if count == 0 {
            return ""
        }
        return valkyrie_type_store_child_text(self._type_store, type_id, count - 1)
    }

    micro type_mutable_of(self, ty: utf8) -> bool {
        let type_id: i32 = self.type_id_of(ty)
        return valkyrie_type_store_mutable(self._type_store, type_id)
    }
}
