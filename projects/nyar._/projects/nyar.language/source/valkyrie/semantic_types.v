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
                    types.push(valkyrie_substitute_type(fields⁅index⁆.ty, params, args))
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
                    types.push(valkyrie_substitute_type(fields⁅found as usize⁆.ty, params, args))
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
        let declared_key: utf8 = self.type_declaration_key(normalized)
        if declared_key.length() > 0 {
            let by_key: i64 = self._primitive_identity_index.lookup(
                valkyrie_normalize_separators(declared_key))
            if by_key >= 0 {
                return by_key as i32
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
        if ty.ends_with("?") && ty.length() >= 2 {
            return self.type_is_known(valkyrie_normalize_optional(ty))
        }
        if self.type_is_language_builtin(ty) {
            return true
        }
        let shape_kind: i32 = self.type_shape_kind(ty)
        if shape_kind == 3 {
            let arrow: i32 = valkyrie_type_arrow_index(ty)
            if arrow < 0 {
                return false
            }
            let prefix_len: usize = self.type_shape_prefix(ty)
            let left_text: utf8 = ty.slice(0, arrow as usize).trim()
            if left_text.length() < prefix_len + 1 {
                return false
            }
            let params_inner: utf8 = left_text.slice(prefix_len, left_text.length() - prefix_len - 1)
            let params_list: [utf8] = valkyrie_split_type_list(params_inner)
            let mut param_index: usize = 0
            while param_index < params_list.length() {
                if !self.type_is_known(valkyrie_strip_mut_prefix(params_list⁅param_index⁆)) {
                    return false
                }
                param_index = param_index + 1
            }
            let return_text: utf8 = ty.slice(arrow as usize + 2, ty.length() - arrow as usize - 2).trim()
            return self.type_is_known(return_text)
        }
        let first_char: utf8 = ty.slice(0, 1)
        if first_char == "[" && ty.ends_with("]") && ty.length() >= 3 {
            return self.type_is_known(ty.slice(1, ty.length() - 2))
        }
        if first_char == "(" && ty.ends_with(")") && ty.length() >= 2 {
            let inner: utf8 = ty.slice(1, ty.length() - 2)
            if inner.trim().length() == 0 {
                return true
            }
            let parts: [utf8] = valkyrie_split_type_list(inner)
            let mut part_index: usize = 0
            while part_index < parts.length() {
                if !self.type_is_known(parts⁅part_index⁆.trim()) {
                    return false
                }
                part_index = part_index + 1
            }
            return true
        }
        if (first_char == "◇" || first_char == "◆") && ty.length() >= 2 {
            return self.type_is_known(ty.slice(1, ty.length() - 1))
        }
        if shape_kind == 2 {
            let rest: utf8 = ty.slice(1, ty.length() - 1)
            if rest.starts_with("mut") && rest.length() > 3 {
                return self.type_is_known(rest.slice(3, rest.length() - 3).trim())
            }
            return self.type_is_known(rest.trim())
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

    # 目标适配器声明的主机合同提供者：按 `host_provider(<合同符号>)` 属性索引查找。
    micro find_host_provider_symbol(self, contract_symbol: utf8) -> utf8 {
        let slot: i64 = self._host_provider_index.lookup(contract_symbol)
        if slot >= 0 && (slot as usize) < self._symbols.length() {
            return self._symbols⁅slot as usize⁆.symbol
        }
        return ""
    }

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
    # 机器算子声明的目标名：唯一的 `__x64_op.` 文本物化点，供发射边界消费。
    micro valkyrie_x64_operator_attr_target(self, attr: ValkyrieAttribute) -> utf8 {
        if attr.name == "x86_64_operator" && attr.arguments.length() > 0 {
            return "__x64_op." ++ attr.arguments⁅0⁆
        }
        return ""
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
            if self.valkyrie_x64_operator_attr_target(decl.attributes⁅attr_index⁆).length() > 0 {
                return true
            }
            attr_index = attr_index + 1
        }
        if !self.declaration_is_host_provider(symbol.module_index, decl) {
            return false
        }
        let provider: utf8 = self.find_host_provider_symbol(symbol.symbol)
        if provider.length() == 0 {
            return false
        }
        let provider_slot: i32 = self.find_symbol_by_name(provider)
        if provider_slot < 0 {
            return false
        }
        let provider_symbol: ValkyrieFunctionSymbol = self._symbols⁅provider_slot as usize⁆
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
            if self.valkyrie_x64_operator_attr_target(provider_decl.attributes⁅provider_attr_index⁆).length() > 0 {
                return true
            }
            provider_attr_index = provider_attr_index + 1
        }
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
            let operator_target: utf8 = self.valkyrie_x64_operator_attr_target(attr)
            if operator_target.length() > 0 {
                return operator_target
            }
            if attr.name == "host_contract"
                && (!decl.has_body || self.host_declaration_empty_body(chosen.module_index, decl)) {
                let provider: utf8 = self.find_host_provider_symbol(chosen.symbol)
                if provider.length() > 0 {
                    # provider 自身若是 x86_64_operator 声明（无函数体），继续解析为机器算子符号。
                    let provider_slot: i32 = self.find_symbol_by_name(provider)
                    if provider_slot >= 0 {
                        let provider_symbol: ValkyrieFunctionSymbol = self._symbols⁅provider_slot as usize⁆
                        if provider_symbol.module_index < self._modules.length() {
                            let provider_module: ValkyrieModule = self._modules⁅provider_symbol.module_index⁆
                            if provider_symbol.function_index < provider_module.functions.length() {
                                let provider_decl: ValkyrieFunction = provider_module.functions⁅provider_symbol.function_index⁆
                                let mut provider_attr_index: usize = 0
                                while provider_attr_index < provider_decl.attributes.length() {
                                    let provider_target: utf8 = self.valkyrie_x64_operator_attr_target(
                                        provider_decl.attributes⁅provider_attr_index⁆)
                                    if provider_target.length() > 0 {
                                        return provider_target
                                    }
                                    provider_attr_index = provider_attr_index + 1
                                }
                            }
                        }
                    }
                    return provider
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
        if val_has_attribute(function_decl.attributes, "x86_64_operator") {
            return
        }
        self._current_module = module_index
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
        let owner_params: [utf8] = valkyrie_owner_type_parameters(function_decl.owner_type)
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
}
