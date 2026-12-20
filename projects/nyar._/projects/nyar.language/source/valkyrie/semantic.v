namespace nyar.language.valkyrie;

using std.data.text.valkyrie;
using nyar.language.valkyrie.hir;

# Valkyrie 语义分析：跨包符号绑定、泛型实例化、类型检查与 HIR 构造。
# 每个失败仅记录首个诊断；调用方按 stage 判断失败归因。

structure ValkyrieFunctionSymbol {
    symbol: utf8
    package_name: utf8
    namespace_name: utf8
    owner_type: utf8
    name: utf8
    module_index: usize
    function_index: usize
    param_names: [utf8]
    param_types: [utf8]
    return_type: utf8
    type_parameters: [utf8]
    is_private: bool
    is_exported: bool
    has_self: bool
}

structure ValkyrieLocal {
    name: utf8
    ty: utf8
    is_mutable: bool
}

structure ValkyrieModuleAnnotation {
    expr_types: [utf8]
    call_symbols: [utf8]
    variant_types: [utf8]
    variant_names: [utf8]
    pattern_types: [utf8]
    method_receivers: [i32]
}

structure ValkyriePatternLayout {
    ok: bool
    message: utf8
    field_names: [utf8]
    binding_types: [utf8]
}

structure ValkyrieCandidateMatch {
    ok: bool
    return_type: utf8
    expected_types: [utf8]
}

micro valkan_push<T>(items: [T], value: T) -> [T] {
    let mut list: ArrayList<T> = ArrayList::new(items.length() + 1)
    let mut index: usize = 0
    while index < items.length() {
        list.push(items⁅index⁆)
        index = index + 1
    }
    list.push(value)
    return list.to_array()
}

micro valkan_string_list_contains(items: [utf8], value: utf8) -> bool {
    let mut index: usize = 0
    while index < items.length() {
        if items⁅index⁆ == value {
            return true
        }
        index = index + 1
    }
    return false
}

micro valkan_string_list_index(items: [utf8], value: utf8) -> i32 {
    let mut index: usize = 0
    while index < items.length() {
        if items⁅index⁆ == value {
            return index as i32
        }
        index = index + 1
    }
    return -1
}

micro valkan_empty_strings(count: usize) -> [utf8] {
    let mut result: ArrayList<utf8> = ArrayList::new(count)
    let mut index: usize = 0
    while index < count {
        result.push("")
        index = index + 1
    }
    return result.to_array()
}

micro valkan_filled_i32(count: usize, value: i32) -> [i32] {
    let mut result: ArrayList<i32> = ArrayList::new(count)
    let mut index: usize = 0
    while index < count {
        result.push(value)
        index = index + 1
    }
    return result.to_array()
}

micro valkyrie_type_base(ty: utf8) -> utf8 {
    let text: utf8 = valkyrie_trim_type_text(ty)
    let mut index: usize = 0
    while index < text.length() {
        let ch: utf8 = text.slice(index, 1)
        if ch == "<" || ch == "⟨" {
            return text.slice(0, index)
        }
        index = index + 1
    }
    return text
}

micro valkyrie_type_generic_first_arg(ty: utf8) -> utf8 {
    let text: utf8 = valkyrie_trim_type_text(ty)
    let mut start: i32 = -1
    let mut index: usize = 0
    while index < text.length() {
        let ch: utf8 = text.slice(index, 1)
        if ch == "<" || ch == "⟨" {
            start = index as i32 + 1
            break
        }
        index = index + 1
    }
    if start < 0 {
        return ""
    }
    let mut depth: i32 = 0
    let mut cursor: usize = start as usize - 1
    let mut stop: i32 = -1
    while cursor < text.length() {
        let ch: utf8 = text.slice(cursor, 1)
        if ch == "<" || ch == "⟨" || ch == "[" || ch == "(" {
            depth = depth + 1
        }
        else if ch == ">" || ch == "⟩" || ch == "]" || ch == ")" {
            if depth == 1 {
                stop = cursor as i32
                break
            }
            depth = depth - 1
        }
        else if ch == "," && depth == 1 {
            stop = cursor as i32
            break
        }
        cursor = cursor + 1
    }
    if stop <= start {
        return ""
    }
    return text.slice(start as usize, (stop as usize) - (start as usize)).trim()
}

micro valkyrie_type_last_segment(name: utf8) -> utf8 {
    let normalized: utf8 = name.replace("::", ".")
    let parts: [utf8] = normalized.split(".")
    let mut index: usize = 0
    let mut last: utf8 = normalized
    while index < parts.length() {
        if parts⁅index⁆.length() > 0 {
            last = parts⁅index⁆
        }
        index = index + 1
    }
    return last
}

micro valkyrie_last_separator_index(text: utf8) -> i32 {
    let mut last: i32 = -1
    let mut index: usize = 0
    while index < text.length() {
        let ch: utf8 = text.slice(index, 1)
        if ch == "." {
            last = index as i32
        }
        index = index + 1
    }
    return last
}

micro valkyrie_owner_type_parameters(owner_type: utf8) -> [utf8] {
    let trimmed: utf8 = valkyrie_trim_type_text(owner_type)
    let mut start: i32 = -1
    let mut index: usize = 0
    while index < trimmed.length() {
        let ch: utf8 = trimmed.slice(index, 1)
        if ch == "<" || ch == "⟨" {
            start = index as i32 + 1
            break
        }
        index = index + 1
    }
    if start < 0 {
        return []
    }
    let mut stop: usize = trimmed.length()
    let mut cursor: usize = trimmed.length()
    while cursor > start as usize {
        cursor = cursor - 1
        let ch: utf8 = trimmed.slice(cursor, 1)
        if ch == ">" || ch == "⟩" {
            stop = cursor
            break
        }
    }
    if stop <= start as usize {
        return []
    }
    let inner: utf8 = trimmed.slice(start as usize, stop - start as usize)
    let parts: [utf8] = inner.split(",")
    let mut result: [utf8] = []
    let mut part_index: usize = 0
    while part_index < parts.length() {
        let part: utf8 = parts⁅part_index⁆.trim()
        if part.length() > 0 {
            result = valkan_push(result, part)
        }
        part_index = part_index + 1
    }
    return result
}

micro valkyrie_type_arguments(type_name: utf8) -> [utf8] {
    let arg: utf8 = valkyrie_type_generic_first_arg(type_name)
    let mut result: [utf8] = []
    if arg.length() > 0 {
        result = valkan_push(result, arg)
    }
    return result
}

micro valkyrie_substitute_type(ty: utf8, params: [utf8], args: [utf8]) -> utf8 {
    let trimmed: utf8 = valkyrie_trim_type_text(ty)
    if trimmed.length() == 0 {
        return trimmed
    }
    let slot: i32 = valkan_string_list_index(params, trimmed)
    if slot >= 0 && slot < args.length() as i32 {
        return args⁅slot as usize⁆
    }
    if trimmed.starts_with("[") && trimmed.ends_with("]") && trimmed.length() >= 3 {
        let inner: utf8 = valkyrie_substitute_type(trimmed.slice(1, trimmed.length() - 2), params, args)
        return "[" ++ inner ++ "]"
    }
    let base: utf8 = valkyrie_type_base(trimmed)
    let generic_arg: utf8 = valkyrie_type_generic_first_arg(trimmed)
    if generic_arg.length() > 0 {
        let arg_slot: i32 = valkan_string_list_index(params, generic_arg)
        if arg_slot >= 0 && arg_slot < args.length() as i32 {
            return base ++ "<" ++ args⁅arg_slot as usize⁆ ++ ">"
        }
    }
    return trimmed
}

micro valkyrie_has_integer_suffix(text: utf8) -> bool {
    let mut index: usize = 0
    while index < text.length() {
        let ch: utf8 = text.slice(index, 1)
        if ch == "i" || ch == "u" || ch == "f" || ch == "x" || ch == "X" || ch == "b" || ch == "B" || ch == "o" || ch == "O" {
            return true
        }
        index = index + 1
    }
    return false
}

micro valkyrie_integer_literal_type(text: utf8) -> utf8 {
    let text_trimmed: utf8 = text.trim()
    if text_trimmed == "" {
        return "i64"
    }
    let last: utf8 = text_trimmed.slice(text_trimmed.length() - 1, 1)
    if last == "l" {
        return "i64"
    }
    let mut suffixes: [utf8] = ["i8", "i16", "i32", "i64", "u8", "u16", "u32", "u64", "isize", "usize"]
    let mut index: usize = 0
    while index < suffixes.length() {
        let suffix: utf8 = suffixes⁅index⁆
        if text_trimmed.length() > suffix.length() && text_trimmed.ends_with(suffix) {
            return suffix
        }
        index = index + 1
    }
    return "i64"
}

class ValkyrieAnalyzer {
    _units: [ValkyrieSourceUnit]
    _modules: [ValkyrieModule]
    _symbols: [ValkyrieFunctionSymbol]
    _annotations: [ValkyrieModuleAnnotation]
    _failed: bool
    _error: ValkyrieCompileError
    _current_module: usize
    _current_function: usize
    _current_return_type: utf8
    _current_type_parameters: [utf8]
    _current_locals: [ValkyrieLocal]
    _current_loop_depth: i32
    _current_has_return: bool
    _expr_types: [utf8]
    _call_symbols: [utf8]
    _variant_types: [utf8]
    _variant_names: [utf8]
    _pattern_types: [utf8]
    _method_receivers: [i32]
}

imply ValkyrieAnalyzer {
    micro new(units: [ValkyrieSourceUnit], modules: [ValkyrieModule]) -> Self {
        return ValkyrieAnalyzer {
            _units: units,
            _modules: modules,
            _symbols: [],
            _annotations: [],
            _failed: false,
            _error: empty_compile_error(),
            _current_module: 0,
            _current_function: 0,
            _current_return_type: "unit",
            _current_type_parameters: [],
            _current_locals: [],
            _current_loop_depth: 0,
            _current_has_return: false,
            _expr_types: [],
            _call_symbols: [],
            _variant_types: [],
            _variant_names: [],
            _pattern_types: [],
            _method_receivers: []
        }
    }

    micro failed(self) -> bool {
        return self._failed
    }

    micro error(self) -> ValkyrieCompileError {
        return self._error
    }

    micro modules(self) -> [ValkyrieModule] {
        return self._modules
    }

    micro symbols(self) -> [ValkyrieFunctionSymbol] {
        return self._symbols
    }

    micro annotations(self) -> [ValkyrieModuleAnnotation] {
        return self._annotations
    }

    micro fail_at(mut self, stage: utf8, code: utf8, message: utf8, module_index: usize, span: ValkyrieSpan) -> unit {
        if self._failed {
            return
        }
        if module_index >= self._units.length() {
            self._error = compile_error(stage, code, message, "", span, 1, 1)
            self._failed = true
            return
        }
        let unit: ValkyrieSourceUnit = self._units⁅module_index⁆
        self._error = compile_error_at_source(unit.source, stage, code, message, unit.path, span)
        self._failed = true
    }

    micro analyze(mut self) -> bool {
        self.collect_symbols()
        if self._failed {
            return false
        }
        self.typecheck_all()
        if self._failed {
            return false
        }
        return true
    }

    # ── 绑定阶段 ──────────────────────────────────────────────

    micro module_namespace(self, module_index: usize) -> utf8 {
        let module: ValkyrieModule = self._modules⁅module_index⁆
        if module.namespace_path.length() > 0 {
            return module.namespace_path
        }
        return self._units⁅module_index⁆.package_name
    }

    micro function_namespace(self, module_index: usize, function_index: usize) -> utf8 {
        let function_decl: ValkyrieFunction = self._modules⁅module_index⁆.functions⁅function_index⁆
        if function_decl.namespace_path.length() > 0 {
            return function_decl.namespace_path
        }
        return self.module_namespace(module_index)
    }

    micro collect_symbols(mut self) -> unit {
        let mut module_index: usize = 0
        while module_index < self._modules.length() && !self._failed {
            let module: ValkyrieModule = self._modules⁅module_index⁆
            self.validate_imports(module_index)
            if self._failed {
                return
            }
            let mut function_index: usize = 0
            while function_index < module.functions.length() && !self._failed {
                let function_decl: ValkyrieFunction = module.functions⁅function_index⁆
                let ns: utf8 = self.function_namespace(module_index, function_index)
                let mut symbol_name: utf8 = if ns.length() > 0 { ns ++ "." ++ function_decl.name.name } else { function_decl.name.name }
                if function_decl.owner_type.length() > 0 {
                    let owner_base: utf8 = valkyrie_type_base(function_decl.owner_type)
                    symbol_name = if ns.length() > 0 {
                        ns ++ "." ++ owner_base ++ "." ++ function_decl.name.name
                    }
                    else {
                        owner_base ++ "." ++ function_decl.name.name
                    }
                }
                let mut param_names: [utf8] = []
                let mut param_types: [utf8] = []
                let mut has_self: bool = false
                let mut param_index: usize = 0
                while param_index < function_decl.parameters.length() {
                    let param: ValkyrieParameter = function_decl.parameters⁅param_index⁆
                    param_names = valkan_push(param_names, param.name.name)
                    let mut p_ty: utf8 = valkyrie_trim_type_text(param.ty)
                    if param.is_self {
                        has_self = true
                        if p_ty.length() == 0 {
                            p_ty = function_decl.owner_type
                        }
                    }
                    param_types = valkan_push(param_types, p_ty)
                    param_index = param_index + 1
                }
                let is_exported: bool = hir_function_is_exported(function_decl.attributes)
                let existing: i32 = self.find_symbol_exact(symbol_name, param_types.length())
                if existing >= 0 {
                    self.fail_at("bind", "VAL_BIND_DUPLICATE_FUNCTION",
                        "重复的函数声明：" ++ symbol_name, module_index, function_decl.span)
                    return
                }
                let mut type_params: [utf8] = []
                let mut tp_index: usize = 0
                while tp_index < function_decl.type_parameters.length() {
                    type_params = valkan_push(type_params, function_decl.type_parameters⁅tp_index⁆)
                    tp_index = tp_index + 1
                }
                let owner_params: [utf8] = valkyrie_owner_type_parameters(function_decl.owner_type)
                let mut owner_param_index: usize = 0
                while owner_param_index < owner_params.length() {
                    if valkan_string_list_index(type_params, owner_params⁅owner_param_index⁆) < 0 {
                        type_params = valkan_push(type_params, owner_params⁅owner_param_index⁆)
                    }
                    owner_param_index = owner_param_index + 1
                }
                self._symbols = valkan_push(self._symbols, ValkyrieFunctionSymbol {
                    symbol: symbol_name,
                    package_name: self._units⁅module_index⁆.package_name,
                    namespace_name: ns,
                    owner_type: function_decl.owner_type,
                    name: function_decl.name.name,
                    module_index: module_index,
                    function_index: function_index,
                    param_names: param_names,
                    param_types: param_types,
                    return_type: valkyrie_trim_type_text(function_decl.return_type),
                    type_parameters: type_params,
                    is_private: function_decl.is_private,
                    is_exported: is_exported,
                    has_self: has_self
                })
                function_index = function_index + 1
            }
            module_index = module_index + 1
        }
    }

    micro find_symbol_exact(self, symbol: utf8, arity: usize) -> i32 {
        let mut index: usize = 0
        while index < self._symbols.length() {
            let candidate: ValkyrieFunctionSymbol = self._symbols⁅index⁆
            if candidate.symbol == symbol && candidate.param_types.length() == arity {
                return index as i32
            }
            index = index + 1
        }
        return -1
    }

    micro import_target_exists(self, path: utf8) -> bool {
        let mut module_index: usize = 0
        while module_index < self._modules.length() {
            let module: ValkyrieModule = self._modules⁅module_index⁆
            let unit: ValkyrieSourceUnit = self._units⁅module_index⁆
            if unit.package_name == path || module.namespace_path == path {
                return true
            }
            if module.namespace_path.starts_with(path ++ ".") {
                return true
            }
            module_index = module_index + 1
        }
        return false
    }

    micro validate_imports(mut self, module_index: usize) -> unit {
        let module: ValkyrieModule = self._modules⁅module_index⁆
        let mut import_index: usize = 0
        while import_index < module.imports.length() {
            let item: ValkyrieImport = module.imports⁅import_index⁆
            let normalized: utf8 = item.path.replace("::", ".")
            if !self.import_target_exists(normalized) {
                self.fail_at("bind", "VAL_BIND_MISSING_DEPENDENCY",
                    "未找到依赖包或命名空间：" ++ item.path, module_index, item.span)
                return
            }
            import_index = import_index + 1
        }
    }

    # ── 类型检查阶段 ──────────────────────────────────────────

    micro typecheck_all(mut self) -> unit {
        let mut module_index: usize = 0
        while module_index < self._modules.length() && !self._failed {
            let module: ValkyrieModule = self._modules⁅module_index⁆
            self._current_module = module_index
            self._expr_types = valkan_empty_strings(module.expressions.length())
            self._call_symbols = valkan_empty_strings(module.expressions.length())
            self._variant_types = valkan_empty_strings(module.expressions.length())
            self._variant_names = valkan_empty_strings(module.expressions.length())
            self._pattern_types = valkan_empty_strings(module.patterns.length())
            self._method_receivers = valkan_filled_i32(module.expressions.length(), -1)
            self.check_type_declarations(module_index)
            if self._failed {
                return
            }
            let mut function_index: usize = 0
            while function_index < module.functions.length() && !self._failed {
                self.check_function(module_index, function_index)
                function_index = function_index + 1
            }
            self._annotations = valkan_push(self._annotations, ValkyrieModuleAnnotation {
                expr_types: self._expr_types,
                call_symbols: self._call_symbols,
                variant_types: self._variant_types,
                variant_names: self._variant_names,
                pattern_types: self._pattern_types,
                method_receivers: self._method_receivers
            })
            module_index = module_index + 1
        }
    }

    micro check_type_declarations(self, module_index: usize) -> unit {
        let module: ValkyrieModule = self._modules⁅module_index⁆
        let mut index: usize = 0
        while index < module.structures.length() {
            let item: ValkyrieStructure = module.structures⁅index⁆
            self._current_type_parameters = item.type_parameters
            let mut field_index: usize = 0
            while field_index < item.fields.length() {
                let field: ValkyrieField = item.fields⁅field_index⁆
                if field.ty.length() > 0 && !self.type_is_known(field.ty) {
                    self.fail_at("typecheck", "VAL_TYPECHECK_UNKNOWN_TYPE",
                        "未知字段类型：" ++ field.ty, module_index, field.span)
                    return
                }
                field_index = field_index + 1
            }
            index = index + 1
        }
        let mut enum_index: usize = 0
        while enum_index < module.enum_declarations.length() {
            let item: ValkyrieEnum = module.enum_declarations⁅enum_index⁆
            let mut variant_index: usize = 0
            while variant_index < item.variants.length() {
                let mut previous: usize = 0
                while previous < variant_index {
                    if item.variants⁅previous⁆ == item.variants⁅variant_index⁆ {
                        self.fail_at("typecheck", "VAL_TYPECHECK_ENUM_DUPLICATE",
                            "枚举 " ++ item.name.name ++ " 存在重复变体：" ++ item.variants⁅variant_index⁆,
                            module_index, item.span)
                        return
                    }
                    previous = previous + 1
                }
                variant_index = variant_index + 1
            }
            enum_index = enum_index + 1
        }
    }

    micro enum_declaration_variants(self, type_name: utf8) -> [utf8] {
        let base: utf8 = valkyrie_type_last_segment(valkyrie_type_base(type_name))
        let mut module_index: usize = 0
        while module_index < self._modules.length() {
            let module: ValkyrieModule = self._modules⁅module_index⁆
            let mut index: usize = 0
            while index < module.enum_declarations.length() {
                let item: ValkyrieEnum = module.enum_declarations⁅index⁆
                if item.name.name == base || item.name.name == type_name {
                    return item.variants
                }
                index = index + 1
            }
            module_index = module_index + 1
        }
        return []
    }

    micro enum_type_exists(self, type_name: utf8) -> bool {
        let base: utf8 = valkyrie_type_last_segment(valkyrie_type_base(type_name))
        let mut module_index: usize = 0
        while module_index < self._modules.length() {
            let module: ValkyrieModule = self._modules⁅module_index⁆
            let mut index: usize = 0
            while index < module.enum_declarations.length() {
                let item: ValkyrieEnum = module.enum_declarations⁅index⁆
                if item.name.name == base || item.name.name == type_name {
                    return true
                }
                index = index + 1
            }
            module_index = module_index + 1
        }
        return false
    }

    micro enum_has_variant(self, type_name: utf8, variant: utf8) -> bool {
        return valkan_string_list_contains(self.enum_declaration_variants(type_name), variant)
    }

    micro unite_declaration_variants(self, type_name: utf8) -> [ValkyrieVariant] {
        let base: utf8 = valkyrie_type_last_segment(valkyrie_type_base(type_name))
        let mut module_index: usize = 0
        while module_index < self._modules.length() {
            let module: ValkyrieModule = self._modules⁅module_index⁆
            let mut index: usize = 0
            while index < module.unites.length() {
                let item: ValkyrieUnite = module.unites⁅index⁆
                if item.name.name == base || item.name.name == type_name {
                    return item.variants
                }
                index = index + 1
            }
            module_index = module_index + 1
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
        let mut module_index: usize = 0
        while module_index < self._modules.length() {
            let module: ValkyrieModule = self._modules⁅module_index⁆
            let mut index: usize = 0
            while index < module.unites.length() {
                let item: ValkyrieUnite = module.unites⁅index⁆
                if item.name.name == base || item.name.name == type_name {
                    return item.type_parameters
                }
                index = index + 1
            }
            module_index = module_index + 1
        }
        return []
    }

    micro pattern_binding_layout(self, pattern: ValkyriePattern, type_name: utf8) -> ValkyriePatternLayout {
        let fields: [ValkyrieField] = self.unite_variant_fields(type_name, pattern.text)
        let params: [utf8] = self.unite_type_parameters(type_name)
        let args: [utf8] = valkyrie_type_arguments(type_name)
        if pattern.kind == "variant_name" {
            if fields.length() > 0 {
                return ValkyriePatternLayout {
                    ok: false,
                    message: "变体 " ++ pattern.text ++ " 需要绑定字段",
                    field_names: [],
                    binding_types: []
                }
            }
            return ValkyriePatternLayout { ok: true, message: "", field_names: [], binding_types: [] }
        }
        if pattern.kind == "variant_positional" {
            if pattern.bindings.length() != fields.length() {
                return ValkyriePatternLayout {
                    ok: false,
                    message: "变体 " ++ pattern.text ++ " 需要 " ++ "{fields.length()}" ++ " 个绑定，实际 " ++ "{pattern.bindings.length()}",
                    field_names: [],
                    binding_types: []
                }
            }
            let mut names: [utf8] = []
            let mut types: [utf8] = []
            let mut index: usize = 0
            while index < fields.length() {
                names = valkan_push(names, fields⁅index⁆.name)
                types = valkan_push(types, valkyrie_substitute_type(fields⁅index⁆.ty, params, args))
                index = index + 1
            }
            return ValkyriePatternLayout { ok: true, message: "", field_names: names, binding_types: types }
        }
        if pattern.kind == "variant_record" {
            let mut names: [utf8] = []
            let mut types: [utf8] = []
            let mut index: usize = 0
            while index < pattern.bindings.length() {
                let binding_name: utf8 = pattern.bindings⁅index⁆
                let mut found: i32 = -1
                let mut field_index: usize = 0
                while field_index < fields.length() {
                    if fields⁅field_index⁆.name == binding_name {
                        found = field_index as i32
                    }
                    field_index = field_index + 1
                }
                if found < 0 {
                    return ValkyriePatternLayout {
                        ok: false,
                        message: "变体 " ++ pattern.text ++ " 不存在字段 " ++ binding_name,
                        field_names: [],
                        binding_types: []
                    }
                }
                names = valkan_push(names, binding_name)
                types = valkan_push(types, valkyrie_substitute_type(fields⁅found as usize⁆.ty, params, args))
                index = index + 1
            }
            return ValkyriePatternLayout { ok: true, message: "", field_names: names, binding_types: types }
        }
        return ValkyriePatternLayout { ok: true, message: "", field_names: [], binding_types: [] }
    }

    micro type_is_known(self, raw_type: utf8) -> bool {
        let ty: utf8 = valkyrie_trim_type_text(raw_type)
        if ty.length() == 0 {
            return true
        }
        if valkyrie_is_builtin_type(ty) {
            return true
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
            let parts: [utf8] = inner.split(",")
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
        if ty.starts_with("&") {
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
        let generic_arg: utf8 = valkyrie_type_generic_first_arg(ty)
        if generic_arg.length() > 0 {
            if !self.type_is_known(generic_arg) {
                return false
            }
        }
        if valkyrie_is_builtin_type(base) {
            return true
        }
        return self.user_type_exists(base)
    }

    micro user_type_exists(self, name: utf8) -> bool {
        let base: utf8 = valkyrie_type_last_segment(name)
        let mut module_index: usize = 0
        while module_index < self._modules.length() {
            let module: ValkyrieModule = self._modules⁅module_index⁆
            let mut index: usize = 0
            while index < module.structures.length() {
                if module.structures⁅index⁆.name.name == base || module.structures⁅index⁆.name.name == name {
                    return true
                }
                index = index + 1
            }
            index = 0
            while index < module.unites.length() {
                if module.unites⁅index⁆.name.name == base || module.unites⁅index⁆.name.name == name {
                    return true
                }
                index = index + 1
            }
            index = 0
            while index < module.enum_declarations.length() {
                if module.enum_declarations⁅index⁆.name.name == base || module.enum_declarations⁅index⁆.name.name == name {
                    return true
                }
                index = index + 1
            }
            module_index = module_index + 1
        }
        return false
    }

    micro check_function(mut self, module_index: usize, function_index: usize) -> unit {
        let function_decl: ValkyrieFunction = self._modules⁅module_index⁆.functions⁅function_index⁆
        self._current_module = module_index
        self._current_function = function_index
        self._current_return_type = valkyrie_trim_type_text(function_decl.return_type)
        if self._current_return_type.length() == 0 {
            let unit_type: utf8 = "unit"
            self._current_return_type = unit_type
        }
        if function_decl.owner_type.length() > 0 && self._current_return_type == "Self" {
            self._current_return_type = function_decl.owner_type
        }
        let mut type_params: [utf8] = []
        let mut tp_index: usize = 0
        while tp_index < function_decl.type_parameters.length() {
            type_params = valkan_push(type_params, function_decl.type_parameters⁅tp_index⁆)
            tp_index = tp_index + 1
        }
        let owner_params: [utf8] = valkyrie_owner_type_parameters(function_decl.owner_type)
        let mut owner_param_index: usize = 0
        while owner_param_index < owner_params.length() {
            if valkan_string_list_index(type_params, owner_params⁅owner_param_index⁆) < 0 {
                type_params = valkan_push(type_params, owner_params⁅owner_param_index⁆)
            }
            owner_param_index = owner_param_index + 1
        }
        self._current_type_parameters = type_params
        let empty_locals: [ValkyrieLocal] = []
        self._current_locals = empty_locals
        self._current_loop_depth = 0
        self._current_has_return = false

        let mut param_index: usize = 0
        while param_index < function_decl.parameters.length() {
            let param: ValkyrieParameter = function_decl.parameters⁅param_index⁆
            let mut p_ty: utf8 = valkyrie_trim_type_text(param.ty)
            if param.is_self && p_ty.length() == 0 {
                p_ty = function_decl.owner_type
            }
            if p_ty == "Self" && function_decl.owner_type.length() > 0 {
                p_ty = function_decl.owner_type
            }
            if p_ty.length() == 0 {
                self.fail_at("typecheck", "VAL_TYPECHECK_MISSING_PARAM_TYPE",
                    "参数缺少类型标注：" ++ param.name.name, module_index, param.span)
                return
            }
            if !self.type_is_known(p_ty) {
                self.fail_at("typecheck", "VAL_TYPECHECK_UNKNOWN_TYPE",
                    "未知参数类型：" ++ p_ty, module_index, param.span)
                return
            }
            self._current_locals = valkan_push(self._current_locals, ValkyrieLocal {
                name: param.name.name,
                ty: p_ty,
                is_mutable: param.is_mutable
            })
            param_index = param_index + 1
        }
        if !self.type_is_known(self._current_return_type) {
            self.fail_at("typecheck", "VAL_TYPECHECK_UNKNOWN_TYPE",
                "未知返回类型：" ++ self._current_return_type, module_index, function_decl.span)
            return
        }

        self.check_block(function_decl.body_block)
        if self._failed {
            return
        }
        if self._current_return_type != "unit" && self._current_return_type != "void" && !self._current_has_return {
            self.fail_at("typecheck", "VAL_TYPECHECK_MISSING_RETURN",
                "非 unit 函数缺少 return：" ++ function_decl.name.name, module_index, function_decl.span)
        }
    }

    micro find_local(self, name: utf8) -> i32 {
        let mut index: i32 = self._current_locals.length() as i32 - 1
        while index >= 0 {
            if self._current_locals⁅index as usize⁆.name == name {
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
            else:
                return false
        }
    }

    micro normalize_common_type(self, left_id: i32, left_ty: utf8, right_id: i32, right_ty: utf8) -> utf8 {
        if left_ty == right_ty {
            return left_ty
        }
        if valkyrie_is_numeric_type(left_ty) && valkyrie_is_numeric_type(right_ty) {
            if left_ty == "i64" && self.ast_expr_is_unsuffixed_integer(left_id) {
                self.set_expr_type(left_id, right_ty)
                return right_ty
            }
            if right_ty == "i64" && self.ast_expr_is_unsuffixed_integer(right_id) {
                self.set_expr_type(right_id, left_ty)
                return left_ty
            }
        }
        if left_ty == "string" && right_ty == "utf8" || left_ty == "utf8" && right_ty == "string" {
            return "utf8"
        }
        return ""
    }

    micro check_block(mut self, block_id: i32) -> utf8 {
        if block_id < 0 || block_id as usize >= self._modules⁅self._current_module⁆.blocks.length() {
            self.fail_at("typecheck", "VAL_TYPECHECK_BLOCK", "未知代码块", self._current_module, ValkyrieSpan { start: 0, stop: 0 })
            return ""
        }
        let block: ValkyrieBlock = self._modules⁅self._current_module⁆.blocks⁅block_id as usize⁆
        let mut index: usize = 0
        while index < block.statements.length() && !self._failed {
            self.check_statement(block.statements⁅index⁆)
            index = index + 1
        }
        if self._failed {
            return ""
        }
        if block.has_tail && block.tail >= 0 {
            return self.check_expr(block.tail)
        }
        return "unit"
    }

    micro check_statement(mut self, stmt_id: i32) -> unit {
        let module: ValkyrieModule = self._modules⁅self._current_module⁆
        if stmt_id < 0 || stmt_id as usize >= module.statements.length() {
            self.fail_at("typecheck", "VAL_TYPECHECK_STATEMENT", "未知语句", self._current_module, ValkyrieSpan { start: 0, stop: 0 })
            return
        }
        let stmt: ValkyrieStatement = module.statements⁅stmt_id as usize⁆
        match stmt.kind {
            case Let { is_mutable, name, ty, has_type, has_init, init }:
                let mut declared: utf8 = valkyrie_trim_type_text(ty)
                if has_type {
                    if !self.type_is_known(declared) {
                        self.fail_at("typecheck", "VAL_TYPECHECK_UNKNOWN_TYPE",
                            "未知类型标注：" ++ declared, self._current_module, stmt.span)
                        return
                    }
                }
                let mut init_type: utf8 = "unit"
                if has_init && init >= 0 {
                    init_type = self.check_expr(init)
                    if self._failed {
                        return
                    }
                }
                if !has_type {
                    declared = init_type
                }
                else if has_init {
                    let compatible: bool = self.types_compatible(declared, init_type, init)
                    if !compatible {
                        self.fail_at("typecheck", "VAL_TYPECHECK_ASSIGN",
                            "初始化类型不匹配：期望 " ++ declared ++ "，实际 " ++ init_type,
                            self._current_module, stmt.span)
                        return
                    }
                    if valkyrie_is_numeric_type(declared) && init_type == "i64" && self.ast_expr_is_unsuffixed_integer(init) {
                        self.set_expr_type(init, declared)
                    }
                    if declared.starts_with("[") && init_type == "[]" {
                        self.set_expr_type(init, declared)
                    }
                }
                self._current_locals = valkan_push(self._current_locals, ValkyrieLocal {
                    name: name,
                    ty: declared,
                    is_mutable: is_mutable
                })
            case Assign { target, op, value }:
                let target_type: utf8 = self.check_lvalue_type(target)
                if self._failed {
                    return
                }
                let value_type: utf8 = self.check_expr(value)
                if self._failed {
                    return
                }
                if op == "=" {
                    if !self.types_compatible(target_type, value_type, value) {
                        self.fail_at("typecheck", "VAL_TYPECHECK_ASSIGN",
                            "赋值类型不匹配：期望 " ++ target_type ++ "，实际 " ++ value_type,
                            self._current_module, stmt.span)
                        return
                    }
                    if valkyrie_is_numeric_type(target_type) && value_type == "i64" && self.ast_expr_is_unsuffixed_integer(value) {
                        self.set_expr_type(value, target_type)
                    }
                    if target_type.starts_with("[") && value_type == "[]" {
                        self.set_expr_type(value, target_type)
                    }
                }
                else {
                    if !valkyrie_is_numeric_type(target_type) {
                        self.fail_at("typecheck", "VAL_TYPECHECK_ASSIGN",
                            "复合赋值需要数值左值：" ++ target_type, self._current_module, stmt.span)
                        return
                    }
                    if !self.types_compatible(target_type, value_type, value) {
                        self.fail_at("typecheck", "VAL_TYPECHECK_ASSIGN",
                            "复合赋值类型不匹配：" ++ target_type ++ " 与 " ++ value_type,
                            self._current_module, stmt.span)
                        return
                    }
                }
            case Expr { expr }:
                let ignored: utf8 = self.check_expr(expr)
            case Return { has_value, value }:
                if has_value {
                    let value_type: utf8 = self.check_expr(value)
                    if self._failed {
                        return
                    }
                    if self._current_return_type == "unit" || self._current_return_type == "void" {
                        self.fail_at("typecheck", "VAL_TYPECHECK_RETURN",
                            "unit 函数不能返回值：实际 " ++ value_type, self._current_module, stmt.span)
                        return
                    }
                    if !self.types_compatible(self._current_return_type, value_type, value) {
                        self.fail_at("typecheck", "VAL_TYPECHECK_RETURN",
                            "返回值类型不匹配：期望 " ++ self._current_return_type ++ "，实际 " ++ value_type,
                            self._current_module, stmt.span)
                        return
                    }
                    if valkyrie_is_numeric_type(self._current_return_type) && value_type == "i64" && self.ast_expr_is_unsuffixed_integer(value) {
                        self.set_expr_type(value, self._current_return_type)
                    }
                    if self._current_return_type.starts_with("[") && value_type == "[]" {
                        self.set_expr_type(value, self._current_return_type)
                    }
                    self._current_has_return = true
                }
                else {
                    if self._current_return_type != "unit" && self._current_return_type != "void" {
                        self.fail_at("typecheck", "VAL_TYPECHECK_RETURN",
                            "非 unit 函数必须返回值：期望 " ++ self._current_return_type,
                            self._current_module, stmt.span)
                        return
                    }
                    self._current_has_return = true
                }
            case If { condition, then_block, has_else, else_block }:
                let condition_type: utf8 = self.check_expr(condition)
                if self._failed {
                    return
                }
                if condition_type != "bool" {
                    self.fail_at("typecheck", "VAL_TYPECHECK_CONDITION",
                        "if 条件必须是 bool，实际 " ++ condition_type, self._current_module, stmt.span)
                    return
                }
                let ignored_then: utf8 = self.check_block(then_block)
                if self._failed {
                    return
                }
                if has_else && else_block >= 0 {
                    let ignored_else: utf8 = self.check_block(else_block)
                }
            case While { condition, body }:
                let condition_type: utf8 = self.check_expr(condition)
                if self._failed {
                    return
                }
                if condition_type != "bool" {
                    self.fail_at("typecheck", "VAL_TYPECHECK_CONDITION",
                        "while 条件必须是 bool，实际 " ++ condition_type, self._current_module, stmt.span)
                    return
                }
                self._current_loop_depth = self._current_loop_depth + 1
                let ignored_body: utf8 = self.check_block(body)
                self._current_loop_depth = self._current_loop_depth - 1
            case Break:
                if self._current_loop_depth <= 0 {
                    self.fail_at("typecheck", "VAL_TYPECHECK_BREAK", "break 位于循环之外", self._current_module, stmt.span)
                }
            case Continue:
                if self._current_loop_depth <= 0 {
                    self.fail_at("typecheck", "VAL_TYPECHECK_CONTINUE", "continue 位于循环之外", self._current_module, stmt.span)
                }
            case NestedFunction { function_index }:
                ()
        }
    }

    micro check_lvalue_type(mut self, target_id: i32) -> utf8 {
        let module: ValkyrieModule = self._modules⁅self._current_module⁆
        if target_id < 0 || target_id as usize >= module.expressions.length() {
            self.fail_at("typecheck", "VAL_TYPECHECK_ASSIGN", "赋值目标无效", self._current_module, ValkyrieSpan { start: 0, stop: 0 })
            return ""
        }
        let expr: ValkyrieExpression = module.expressions⁅target_id as usize⁆
        match expr.kind {
            case Name { path }:
                let local_index: i32 = self.find_local(path)
                if local_index < 0 {
                    self.fail_at("typecheck", "VAL_TYPECHECK_UNDEFINED",
                        "未定义的局部变量：" ++ path, self._current_module, expr.span)
                    return ""
                }
                let local: ValkyrieLocal = self._current_locals⁅local_index as usize⁆
                if !local.is_mutable {
                    self.fail_at("typecheck", "VAL_TYPECHECK_IMMUTABLE",
                        "不可变绑定不能赋值：" ++ path, self._current_module, expr.span)
                    return ""
                }
                self.set_expr_type(target_id, local.ty)
                return local.ty
            case Field { object, field }:
                return self.check_expr(target_id)
            else:
                self.fail_at("typecheck", "VAL_TYPECHECK_ASSIGN", "赋值目标必须是局部变量或字段", self._current_module, expr.span)
                return ""
        }
    }

    micro types_compatible(self, expected: utf8, actual: utf8, expr_id: i32) -> bool {
        let exp_norm: utf8 = valkyrie_trim_type_text(expected)
        let act_norm: utf8 = valkyrie_trim_type_text(actual)
        if exp_norm == act_norm {
            return true
        }
        if (exp_norm == "utf8" && act_norm == "string") || (exp_norm == "string" && act_norm == "utf8") {
            return true
        }
        if (exp_norm == "unit" && act_norm == "void") || (exp_norm == "void" && act_norm == "unit") {
            return true
        }
        if valkyrie_is_numeric_type(exp_norm) && act_norm == "i64" && self.ast_expr_is_unsuffixed_integer(expr_id) {
            return true
        }
        if exp_norm.starts_with("[") && exp_norm.ends_with("]") && act_norm == "[]" {
            return true
        }
        return false
    }

    micro tuple_field_type(self, raw_type: utf8, field: utf8) -> utf8 {
        let ty: utf8 = valkyrie_trim_type_text(raw_type)
        if !ty.starts_with("(") || !ty.ends_with(")") || ty.length() < 3 {
            return ""
        }
        if field.length() == 0 {
            return ""
        }
        let digits: [utf8] = ["0", "1", "2", "3", "4", "5", "6", "7", "8", "9"]
        let mut index: i32 = 0
        let mut cursor: usize = 0
        while cursor < field.length() {
            let ch: utf8 = field.slice(cursor, 1)
            let mut digit_value: i32 = -1
            let mut d_index: usize = 0
            while d_index < digits.length() {
                if digits⁅d_index⁆ == ch {
                    digit_value = d_index as i32
                }
                d_index = d_index + 1
            }
            if digit_value < 0 {
                return ""
            }
            index = index * 10 + digit_value
            cursor = cursor + 1
        }
        let inner: utf8 = ty.slice(1, ty.length() - 2)
        let parts: [utf8] = inner.split(",")
        if index as usize >= parts.length() {
            return ""
        }
        return parts⁅index as usize⁆.trim()
    }

    micro check_expr(mut self, expr_id: i32) -> utf8 {
        let module: ValkyrieModule = self._modules⁅self._current_module⁆
        if expr_id < 0 || expr_id as usize >= module.expressions.length() {
            self.fail_at("typecheck", "VAL_TYPECHECK_EXPR", "未知表达式", self._current_module, ValkyrieSpan { start: 0, stop: 0 })
            return ""
        }
        let expr: ValkyrieExpression = module.expressions⁅expr_id as usize⁆
        match expr.kind {
            case IntegerLiteral { value }:
                let ty: utf8 = valkyrie_integer_literal_type(value)
                self.set_expr_type(expr_id, ty)
                return ty
            case FloatLiteral { value }:
                let ty: utf8 = if value.ends_with("f32") { "f32" } else { "f64" }
                self.set_expr_type(expr_id, ty)
                return ty
            case StringLiteral { value }:
                let ty: utf8 = "utf8"
                self.set_expr_type(expr_id, ty)
                return ty
            case BoolLiteral { value }:
                let ty: utf8 = "bool"
                self.set_expr_type(expr_id, ty)
                return ty
            case UnitLiteral:
                let unit_ty: utf8 = "unit"
                self.set_expr_type(expr_id, unit_ty)
                return unit_ty
            case NullLiteral:
                self.set_expr_type(expr_id, "null")
                return "null"
            case Name { path }:
                let local_index: i32 = self.find_local(path)
                if local_index >= 0 {
                    let ty: utf8 = self._current_locals⁅local_index as usize⁆.ty
                    self.set_expr_type(expr_id, ty)
                    return ty
                }
                self.fail_at("typecheck", "VAL_TYPECHECK_UNDEFINED",
                    "未定义的标识符：" ++ path, self._current_module, expr.span)
                return ""
            case Unary { op, operand }:
                let operand_type: utf8 = self.check_expr(operand)
                if self._failed {
                    return ""
                }
                if op == "-" {
                    if !valkyrie_is_numeric_type(operand_type) {
                        self.fail_at("typecheck", "VAL_TYPECHECK_UNARY",
                            "负号需要数值操作数，实际 " ++ operand_type, self._current_module, expr.span)
                        return ""
                    }
                    self.set_expr_type(expr_id, operand_type)
                    return operand_type
                }
                if op == "!" {
                    if operand_type != "bool" {
                        self.fail_at("typecheck", "VAL_TYPECHECK_UNARY",
                            "逻辑非需要 bool，实际 " ++ operand_type, self._current_module, expr.span)
                        return ""
                    }
                    self.set_expr_type(expr_id, "bool")
                    return "bool"
                }
                self.fail_at("typecheck", "VAL_TYPECHECK_UNARY", "不支持的一元运算：" ++ op, self._current_module, expr.span)
                return ""
            case Binary { op, left, right }:
                let left_type: utf8 = self.check_expr(left)
                if self._failed {
                    return ""
                }
                let right_type: utf8 = self.check_expr(right)
                if self._failed {
                    return ""
                }
                let result_type: utf8 = self.check_binary_type(op, left, left_type, right, right_type)
                self.set_expr_type(expr_id, result_type)
                return result_type
            case Call { callee, arguments }:
                return self.check_call(expr_id, callee, arguments)
            case Field { object, field }:
                let object_id: i32 = object
                if object_id >= 0 && object_id < module.expressions.length() as i32 {
                    let object_expr: ValkyrieExpression = module.expressions⁅object_id as usize⁆
                    match object_expr.kind {
                        case Name { path }:
                            if self.find_local(path) < 0 && self.enum_type_exists(path) {
                                if !self.enum_has_variant(path, field) {
                                    self.fail_at("typecheck", "VAL_TYPECHECK_ENUM_VARIANT",
                                        "枚举 " ++ valkyrie_type_last_segment(valkyrie_type_base(path)) ++ " 不存在变体 " ++ field,
                                        self._current_module, expr.span)
                                    return ""
                                }
                                let enum_type: utf8 = valkyrie_type_last_segment(valkyrie_type_base(path))
                                self.set_expr_type(expr_id, enum_type)
                                if expr_id >= 0 && expr_id < self._variant_types.length() as i32 {
                                    self._variant_types⁅expr_id as usize⁆ = enum_type
                                    self._variant_names⁅expr_id as usize⁆ = field
                                }
                                return enum_type
                            }
                        else:
                            ()
                    }
                }
                let object_type: utf8 = self.check_expr(object_id)
                if self._failed {
                    return ""
                }
                let mut field_type: utf8 = self.struct_field_type(object_type, field)
                if field_type.length() == 0 {
                    field_type = self.tuple_field_type(object_type, field)
                }
                if field_type.length() == 0 {
                    self.fail_at("typecheck", "VAL_TYPECHECK_FIELD",
                        "类型 " ++ object_type ++ " 上不存在字段 " ++ field, self._current_module, expr.span)
                    return ""
                }
                self.set_expr_type(expr_id, field_type)
                return field_type
            case Index { object, index, cardinal }:
                let object_type: utf8 = self.check_expr(object)
                if self._failed {
                    return ""
                }
                let index_type: utf8 = self.check_expr(index)
                if self._failed {
                    return ""
                }
                if !valkyrie_is_integer_type(index_type) {
                    self.fail_at("typecheck", "VAL_TYPECHECK_INDEX",
                        "索引必须是整数，实际 " ++ index_type, self._current_module, expr.span)
                    return ""
                }
                let element_type: utf8 = self.index_result_type(object_type)
                if element_type.length() == 0 {
                    self.fail_at("typecheck", "VAL_TYPECHECK_INDEX",
                        "类型不可索引：" ++ object_type, self._current_module, expr.span)
                    return ""
                }
                self.set_expr_type(expr_id, element_type)
                return element_type
            case Cast { value, ty }:
                let value_type: utf8 = self.check_expr(value)
                if self._failed {
                    return ""
                }
                let target_type: utf8 = valkyrie_trim_type_text(ty)
                if !self.type_is_known(target_type) {
                    self.fail_at("typecheck", "VAL_TYPECHECK_UNKNOWN_TYPE",
                        "未知转换目标类型：" ++ target_type, self._current_module, expr.span)
                    return ""
                }
                if !valkyrie_is_numeric_type(value_type) && !valkyrie_is_numeric_type(target_type) {
                    self.fail_at("typecheck", "VAL_TYPECHECK_CAST",
                        "不支持的类型转换：" ++ value_type ++ " as " ++ target_type, self._current_module, expr.span)
                    return ""
                }
                self.set_expr_type(expr_id, target_type)
                return target_type
            case StructLiteral { type_name, field_names, field_values }:
                return self.check_struct_literal(expr_id, type_name, field_names, field_values, expr.span)
            case ArrayLiteral { elements }:
                return self.check_array_literal(expr_id, elements, expr.span)
            case BlockExpr { block }:
                let block_type: utf8 = self.check_block(block)
                if self._failed {
                    return ""
                }
                self.set_expr_type(expr_id, block_type)
                return block_type
            case IfExpr { condition, then_block, has_else, else_block }:
                let condition_type: utf8 = self.check_expr(condition)
                if self._failed {
                    return ""
                }
                if condition_type != "bool" {
                    self.fail_at("typecheck", "VAL_TYPECHECK_CONDITION",
                        "if 表达式条件必须是 bool，实际 " ++ condition_type, self._current_module, expr.span)
                    return ""
                }
                let then_type: utf8 = self.check_block(then_block)
                if self._failed {
                    return ""
                }
                if !has_else || else_block < 0 {
                    self.fail_at("typecheck", "VAL_TYPECHECK_IF_EXPR",
                        "if 表达式缺少 else 分支", self._current_module, expr.span)
                    return ""
                }
                let else_type: utf8 = self.check_block(else_block)
                if self._failed {
                    return ""
                }
                let unified: utf8 = self.normalize_common_type(-1, then_type, -1, else_type)
                if then_type != else_type && unified.length() == 0 {
                    self.fail_at("typecheck", "VAL_TYPECHECK_IF_EXPR",
                        "if 分支类型不一致：" ++ then_type ++ " 与 " ++ else_type, self._current_module, expr.span)
                    return ""
                }
                let result_type: utf8 = if unified.length() > 0 { unified } else { then_type }
                self.set_expr_type(expr_id, result_type)
                return result_type
            case MatchExpr { scrutinee, arms }:
                return self.check_match_expression(expr_id, scrutinee, arms, expr.span)
            case Missing:
                self.fail_at("typecheck", "VAL_TYPECHECK_MISSING", "缺少表达式", self._current_module, expr.span)
                return ""
        }
    }

    micro check_match_expression(mut self, expr_id: i32, scrutinee: i32, arms: [i32], span: ValkyrieSpan) -> utf8 {
        let module: ValkyrieModule = self._modules⁅self._current_module⁆
        let scrutinee_type: utf8 = self.check_expr(scrutinee)
        if self._failed {
            return ""
        }
        if arms.length() == 0 {
            self.fail_at("typecheck", "VAL_TYPECHECK_MATCH_EMPTY",
                "match 至少需要一个分支", self._current_module, span)
            return ""
        }
        let saved_locals: [ValkyrieLocal] = self._current_locals
        let mut covered: [utf8] = []
        let mut has_else: bool = false
        let mut result_type: utf8 = ""
        let mut index: usize = 0
        while index < arms.length() && !self._failed {
            let arm_id: i32 = arms⁅index⁆
            if arm_id < 0 || arm_id as usize >= module.match_arms.length() {
                self.fail_at("typecheck", "VAL_TYPECHECK_MATCH",
                    "未知 match 分支", self._current_module, span)
                return ""
            }
            let arm: ValkyrieMatchArm = module.match_arms⁅arm_id as usize⁆
            self._current_locals = saved_locals
            if arm.pattern < 0 {
                if index + 1 != arms.length() {
                    self.fail_at("typecheck", "VAL_TYPECHECK_MATCH",
                        "match 的 else 分支必须位于最后", self._current_module, arm.span)
                    return ""
                }
                has_else = true
            }
            else {
                if arm.pattern as usize >= module.patterns.length() {
                    self.fail_at("typecheck", "VAL_TYPECHECK_MATCH",
                        "未知 match 模式", self._current_module, arm.span)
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
                    if guard_type != "bool" {
                        self.fail_at("typecheck", "VAL_TYPECHECK_MATCH_GUARD",
                            "match 分支守卫必须是 bool，实际 " ++ guard_type, self._current_module, arm.span)
                        return ""
                    }
                }
                if pattern.kind != "literal" && arm.guard < 0 {
                    covered = valkan_push(covered, pattern.text)
                }
            }
            let body_type: utf8 = self.check_expr(arm.body)
            if self._failed {
                return ""
            }
            if index == 0 {
                result_type = body_type
            }
            else {
                let unified: utf8 = self.normalize_common_type(-1, result_type, -1, body_type)
                if result_type != body_type && unified.length() == 0 {
                    self.fail_at("typecheck", "VAL_TYPECHECK_MATCH_ARMS",
                        "match 分支类型不一致：" ++ result_type ++ " 与 " ++ body_type, self._current_module, arm.span)
                    return ""
                }
                if unified.length() > 0 {
                    result_type = unified
                }
            }
            index = index + 1
        }
        self._current_locals = saved_locals
        if self._failed {
            return ""
        }
        if !has_else {
            let enum_variants: [utf8] = self.enum_declaration_variants(scrutinee_type)
            let mut enum_variant_index: usize = 0
            while enum_variant_index < enum_variants.length() {
                if !valkan_string_list_contains(covered, enum_variants⁅enum_variant_index⁆) {
                    self.fail_at("typecheck", "VAL_TYPECHECK_MATCH_NON_EXHAUSTIVE",
                        "match 未覆盖枚举变体：" ++ enum_variants⁅enum_variant_index⁆, self._current_module, span)
                    return ""
                }
                enum_variant_index = enum_variant_index + 1
            }
            let unite_variants: [ValkyrieVariant] = self.unite_declaration_variants(scrutinee_type)
            let mut unite_variant_index: usize = 0
            while unite_variant_index < unite_variants.length() {
                if !valkan_string_list_contains(covered, unite_variants⁅unite_variant_index⁆.name) {
                    self.fail_at("typecheck", "VAL_TYPECHECK_MATCH_NON_EXHAUSTIVE",
                        "match 未覆盖变体：" ++ unite_variants⁅unite_variant_index⁆.name, self._current_module, span)
                    return ""
                }
                unite_variant_index = unite_variant_index + 1
            }
        }
        self.set_expr_type(expr_id, result_type)
        return result_type
    }

    micro literal_pattern_matches(self, scrutinee_type: utf8, text: utf8) -> bool {
        let ty: utf8 = valkyrie_trim_type_text(scrutinee_type)
        if text.length() == 0 {
            return false
        }
        let first: utf8 = text.slice(0, 1)
        if first == "\"" || first == "'" {
            return ty == "utf8" || ty == "string" || ty == "char"
        }
        if text == "true" || text == "false" {
            return ty == "bool"
        }
        let dot_index: i32 = valkyrie_last_separator_index(text)
        let float_like: bool = dot_index >= 0 || text.ends_with("f32") || text.ends_with("f64")
        if valkyrie_is_integer_type(ty) {
            if float_like {
                return false
            }
            if valkyrie_has_integer_suffix(text) {
                return valkyrie_integer_literal_type(text) == ty
            }
            return true
        }
        if valkyrie_is_float_type(ty) {
            return float_like || !valkyrie_has_integer_suffix(text)
        }
        return false
    }

    micro check_match_pattern(mut self, pattern_id: i32, pattern: ValkyriePattern, scrutinee_type: utf8, span: ValkyrieSpan) -> unit {
        if pattern.kind == "literal" {
            if !self.literal_pattern_matches(scrutinee_type, pattern.text) {
                self.fail_at("typecheck", "VAL_TYPECHECK_PATTERN",
                    "字面量模式类型不匹配：" ++ pattern.text ++ " 与 " ++ scrutinee_type,
                    self._current_module, span)
            }
            return
        }
        let base_type: utf8 = valkyrie_type_last_segment(valkyrie_type_base(scrutinee_type))
        if self.enum_type_exists(base_type) {
            if pattern.kind != "variant_name" {
                self.fail_at("typecheck", "VAL_TYPECHECK_PATTERN",
                    "枚举变体不接受绑定：" ++ pattern.text, self._current_module, span)
                return
            }
            if !self.enum_has_variant(base_type, pattern.text) {
                self.fail_at("typecheck", "VAL_TYPECHECK_PATTERN",
                    "枚举 " ++ base_type ++ " 不存在变体 " ++ pattern.text, self._current_module, span)
                return
            }
            if pattern_id >= 0 && pattern_id < self._pattern_types.length() as i32 {
                self._pattern_types⁅pattern_id as usize⁆ = base_type
            }
            return
        }
        if !self.unite_has_variant(base_type, pattern.text) {
            self.fail_at("typecheck", "VAL_TYPECHECK_PATTERN",
                "类型 " ++ scrutinee_type ++ " 不存在变体 " ++ pattern.text, self._current_module, span)
            return
        }
        let layout: ValkyriePatternLayout = self.pattern_binding_layout(pattern, base_type)
        if !layout.ok {
            self.fail_at("typecheck", "VAL_TYPECHECK_PATTERN", layout.message, self._current_module, span)
            return
        }
        if pattern_id >= 0 && pattern_id < self._pattern_types.length() as i32 {
            self._pattern_types⁅pattern_id as usize⁆ = base_type
        }
        let mut binding_index: usize = 0
        while binding_index < pattern.bindings.length() {
            self._current_locals = valkan_push(self._current_locals, ValkyrieLocal {
                name: pattern.bindings⁅binding_index⁆,
                ty: layout.binding_types⁅binding_index⁆,
                is_mutable: false
            })
            binding_index = binding_index + 1
        }
    }

    micro check_binary_type(mut self, op: utf8, left_id: i32, left_type: utf8, right_id: i32, right_type: utf8) -> utf8 {
        if op == "&&" || op == "||" {
            if left_type != "bool" || right_type != "bool" {
                self.fail_at("typecheck", "VAL_TYPECHECK_BINARY",
                    "逻辑运算需要 bool 操作数，实际 " ++ left_type ++ " 与 " ++ right_type,
                    self._current_module, self.span_of_expr(left_id))
                return ""
            }
            return "bool"
        }
        if op == "==" || op == "!=" || op == "<" || op == "<=" || op == ">" || op == ">=" {
            let common: utf8 = self.normalize_common_type(left_id, left_type, right_id, right_type)
            if common.length() == 0 {
                self.fail_at("typecheck", "VAL_TYPECHECK_BINARY",
                    "比较运算类型不匹配：" ++ left_type ++ " 与 " ++ right_type,
                    self._current_module, self.span_of_expr(left_id))
                return ""
            }
            return "bool"
        }
        if op == "++" {
            if (left_type == "utf8" || left_type == "string") && (right_type == "utf8" || right_type == "string") {
                return "utf8"
            }
            if left_type == right_type && left_type.starts_with("[") {
                return left_type
            }
            self.fail_at("typecheck", "VAL_TYPECHECK_BINARY",
                "拼接运算需要相同文本或数组类型，实际 " ++ left_type ++ " 与 " ++ right_type,
                self._current_module, self.span_of_expr(left_id))
            return ""
        }
        # 算术与位运算
        if valkyrie_is_numeric_type(left_type) && valkyrie_is_numeric_type(right_type) {
            let common: utf8 = self.normalize_common_type(left_id, left_type, right_id, right_type)
            if common.length() > 0 {
                return common
            }
        }
        if (op == "&" || op == "|") && valkyrie_is_integer_type(left_type) && valkyrie_is_integer_type(right_type) {
            let common: utf8 = self.normalize_common_type(left_id, left_type, right_id, right_type)
            if common.length() > 0 {
                return common
            }
        }
        self.fail_at("typecheck", "VAL_TYPECHECK_BINARY",
            "二元运算类型不匹配：" ++ left_type ++ " " ++ op ++ " " ++ right_type,
            self._current_module, self.span_of_expr(left_id))
        return ""
    }

    micro span_of_expr(self, expr_id: i32) -> ValkyrieSpan {
        if expr_id < 0 || expr_id as usize >= self._modules⁅self._current_module⁆.expressions.length() {
            return ValkyrieSpan { start: 0, stop: 0 }
        }
        return self._modules⁅self._current_module⁆.expressions⁅expr_id as usize⁆.span
    }

    micro check_array_literal(mut self, expr_id: i32, elements: [i32], span: ValkyrieSpan) -> utf8 {
        if elements.length() == 0 {
            self.set_expr_type(expr_id, "[]")
            return "[]"
        }
        let mut element_type: utf8 = self.check_expr(elements⁅0⁆)
        if self._failed {
            return ""
        }
        let mut index: usize = 1
        while index < elements.length() && !self._failed {
            let current: utf8 = self.check_expr(elements⁅index⁆)
            if self._failed {
                return ""
            }
            if !self.types_compatible(element_type, current, elements⁅index⁆) {
                let unified: utf8 = self.normalize_common_type(elements⁅0⁆, element_type, elements⁅index⁆, current)
                if unified.length() == 0 {
                    self.fail_at("typecheck", "VAL_TYPECHECK_ARRAY_LITERAL",
                        "数组元素类型不一致：" ++ element_type ++ " 与 " ++ current, self._current_module, span)
                    return ""
                }
                element_type = unified
            }
            index = index + 1
        }
        let array_type: utf8 = "[" ++ element_type ++ "]"
        self.set_expr_type(expr_id, array_type)
        return array_type
    }

    micro check_struct_literal(mut self, expr_id: i32, type_name: utf8, field_names: [utf8], field_values: [i32], span: ValkyrieSpan) -> utf8 {
        if !self.user_type_exists(type_name) {
            self.fail_at("typecheck", "VAL_TYPECHECK_UNKNOWN_TYPE",
                "未知结构类型：" ++ type_name, self._current_module, span)
            return ""
        }
        let mut index: usize = 0
        while index < field_values.length() {
            let value_type: utf8 = self.check_expr(field_values⁅index⁆)
            if self._failed {
                return ""
            }
            let declared: utf8 = self.struct_field_type(type_name, field_names⁅index⁆)
            if declared.length() == 0 {
                self.fail_at("typecheck", "VAL_TYPECHECK_FIELD",
                    "类型 " ++ type_name ++ " 上不存在字段 " ++ field_names⁅index⁆, self._current_module, span)
                return ""
            }
            if !self.types_compatible(declared, value_type, field_values⁅index⁆) {
                self.fail_at("typecheck", "VAL_TYPECHECK_STRUCT_LITERAL",
                    "结构字段类型不匹配：" ++ field_names⁅index⁆ ++ " 期望 " ++ declared ++ "，实际 " ++ value_type,
                    self._current_module, span)
                return ""
            }
            index = index + 1
        }
        self.set_expr_type(expr_id, type_name)
        return type_name
    }

    micro struct_field_type(self, raw_type: utf8, field: utf8) -> utf8 {
        let base: utf8 = valkyrie_type_last_segment(valkyrie_type_base(raw_type))
        let mut module_index: usize = 0
        while module_index < self._modules.length() {
            let module: ValkyrieModule = self._modules⁅module_index⁆
            let mut index: usize = 0
            while index < module.structures.length() {
                let item: ValkyrieStructure = module.structures⁅index⁆
                if item.name.name == base {
                    let mut field_index: usize = 0
                    while field_index < item.fields.length() {
                        if item.fields⁅field_index⁆.name == field {
                            return item.fields⁅field_index⁆.ty
                        }
                        field_index = field_index + 1
                    }
                }
                index = index + 1
            }
            module_index = module_index + 1
        }
        return ""
    }

    micro index_result_type(self, raw_type: utf8) -> utf8 {
        let ty: utf8 = valkyrie_trim_type_text(raw_type)
        if ty.starts_with("[") && ty.ends_with("]") && ty.length() >= 3 {
            return ty.slice(1, ty.length() - 2)
        }
        let base: utf8 = valkyrie_type_base(ty)
        if base == "ArrayList" || base == "List" || base == "Array" {
            return valkyrie_type_generic_first_arg(ty)
        }
        return ""
    }

    # ── 调用解析与泛型实例化 ─────────────────────────────────

    micro symbol_target_matches(self, symbol: ValkyrieFunctionSymbol, target_path: utf8) -> bool {
        let normalized: utf8 = target_path.replace("::", ".")
        if symbol.package_name == normalized {
            return true
        }
        if symbol.namespace_name == normalized {
            return true
        }
        if symbol.symbol.starts_with(normalized ++ ".") {
            return true
        }
        return false
    }

    micro symbol_visible_from(self, symbol: ValkyrieFunctionSymbol, module_index: usize) -> bool {
        let unit: ValkyrieSourceUnit = self._units⁅module_index⁆
        if symbol.package_name == unit.package_name {
            return true
        }
        return !symbol.is_private
    }

    micro symbol_allowed_for_unqualified(self, symbol: ValkyrieFunctionSymbol, module_index: usize) -> bool {
        let module: ValkyrieModule = self._modules⁅module_index⁆
        let unit: ValkyrieSourceUnit = self._units⁅module_index⁆
        let current_ns: utf8 = self.module_namespace(module_index)
        if symbol.package_name == unit.package_name {
            return true
        }
        if current_ns.length() > 0 && symbol.namespace_name == current_ns {
            return true
        }
        let mut index: usize = 0
        while index < module.imports.length() {
            let item: ValkyrieImport = module.imports⁅index⁆
            if self.symbol_target_matches(symbol, item.path) {
                if item.glob || item.bindings.length() == 0 {
                    if self.symbol_visible_from(symbol, module_index) {
                        return true
                    }
                }
                else if valkan_string_list_contains(item.bindings, symbol.name) && self.symbol_visible_from(symbol, module_index) {
                    return true
                }
            }
            index = index + 1
        }
        return false
    }

    micro symbol_allowed_for_qualified(self, symbol: ValkyrieFunctionSymbol, module_index: usize, prefix: utf8) -> bool {
        let module: ValkyrieModule = self._modules⁅module_index⁆
        let current_ns: utf8 = self.module_namespace(module_index)
        if prefix == current_ns && current_ns.length() > 0 {
            return true
        }
        let mut index: usize = 0
        while index < module.imports.length() {
            let item: ValkyrieImport = module.imports⁅index⁆
            let normalized_path: utf8 = item.path.replace("::", ".")
            let last_path: utf8 = valkyrie_last_segment_after_dot(normalized_path)
            let matches_alias: bool = (item.alias.length() > 0 && item.alias == prefix)
                || (item.alias.length() == 0 && last_path == prefix)
                || normalized_path == prefix
            if matches_alias && self.symbol_target_matches(symbol, normalized_path) {
                if self.symbol_visible_from(symbol, module_index) {
                    return true
                }
            }
            index = index + 1
        }
        return false
    }

    micro expr_is_value_receiver(self, module: ValkyrieModule, expr_id: i32) -> bool {
        if expr_id < 0 || expr_id >= module.expressions.length() as i32 {
            return false
        }
        let expr: ValkyrieExpression = module.expressions⁅expr_id as usize⁆
        match expr.kind {
            case Name { path }:
                return self.find_local(path) >= 0
            else:
                return true
        }
    }

    micro check_method_call(
        mut self,
        call_expr_id: i32,
        receiver_id: i32,
        method_name: utf8,
        argument_ids: [i32],
        span: ValkyrieSpan
    ) -> utf8 {
        let receiver_type: utf8 = self.check_expr(receiver_id)
        if self._failed {
            return ""
        }
        let mut argument_types: [utf8] = []
        let mut index: usize = 0
        while index < argument_ids.length() && !self._failed {
            let arg_type: utf8 = self.check_expr(argument_ids⁅index⁆)
            argument_types = valkan_push(argument_types, arg_type)
            index = index + 1
        }
        if self._failed {
            return ""
        }
        let receiver_base: utf8 = valkyrie_type_last_segment(valkyrie_type_base(receiver_type))
        let mut candidate_indices: [i32] = []
        let mut symbol_index: usize = 0
        while symbol_index < self._symbols.length() {
            let symbol: ValkyrieFunctionSymbol = self._symbols⁅symbol_index⁆
            if symbol.name == method_name && symbol.param_types.length() == argument_ids.length() + 1 {
                let owner_base: utf8 = valkyrie_type_last_segment(valkyrie_type_base(symbol.owner_type))
                if owner_base.length() > 0 && owner_base == receiver_base && self.symbol_visible_from(symbol, self._current_module) {
                    candidate_indices = valkan_push(candidate_indices, symbol_index as i32)
                }
            }
            symbol_index = symbol_index + 1
        }
        if candidate_indices.length() == 0 {
            self.fail_at("typecheck", "VAL_TYPECHECK_UNRESOLVED_CALL",
                "未解析的方法调用：" ++ receiver_type ++ "." ++ method_name, self._current_module, span)
            return ""
        }
        let mut full_ids: [i32] = []
        full_ids = valkan_push(full_ids, receiver_id)
        let mut full_types: [utf8] = []
        full_types = valkan_push(full_types, receiver_type)
        index = 0
        while index < argument_ids.length() {
            full_ids = valkan_push(full_ids, argument_ids⁅index⁆)
            full_types = valkan_push(full_types, argument_types⁅index⁆)
            index = index + 1
        }
        let mut selected: i32 = -1
        let mut selected_match: ValkyrieCandidateMatch = ValkyrieCandidateMatch { ok: false, return_type: "", expected_types: [] }
        let receiver_args: [utf8] = valkyrie_type_arguments(receiver_type)
        let mut candidate_pos: usize = 0
        while candidate_pos < candidate_indices.length() {
            let candidate: ValkyrieFunctionSymbol = self._symbols⁅candidate_indices⁅candidate_pos⁆ as usize⁆
            let owner_params: [utf8] = valkyrie_owner_type_parameters(candidate.owner_type)
            let mut adjusted_params: [utf8] = []
            let mut param_index: usize = 0
            while param_index < candidate.param_types.length() {
                if param_index == 0 {
                    adjusted_params = valkan_push(adjusted_params, receiver_type)
                }
                else {
                    adjusted_params = valkan_push(
                        adjusted_params,
                        valkyrie_substitute_type(candidate.param_types⁅param_index⁆, owner_params, receiver_args))
                }
                param_index = param_index + 1
            }
            let adjusted: ValkyrieFunctionSymbol = ValkyrieFunctionSymbol {
                symbol: candidate.symbol,
                package_name: candidate.package_name,
                namespace_name: candidate.namespace_name,
                owner_type: candidate.owner_type,
                name: candidate.name,
                module_index: candidate.module_index,
                function_index: candidate.function_index,
                param_names: candidate.param_names,
                param_types: adjusted_params,
                return_type: valkyrie_substitute_type(candidate.return_type, owner_params, receiver_args),
                type_parameters: candidate.type_parameters,
                is_private: candidate.is_private,
                is_exported: candidate.is_exported,
                has_self: candidate.has_self
            }
            let outcome: ValkyrieCandidateMatch = self.match_candidate(adjusted, full_ids, full_types)
            if outcome.ok {
                if selected >= 0 {
                    self.fail_at("typecheck", "VAL_TYPECHECK_AMBIGUOUS_CALL",
                        "方法调用存在歧义：" ++ receiver_type ++ "." ++ method_name, self._current_module, span)
                    return ""
                }
                selected = candidate_indices⁅candidate_pos⁆
                selected_match = outcome
            }
            candidate_pos = candidate_pos + 1
        }
        if selected < 0 {
            self.fail_at("typecheck", "VAL_TYPECHECK_CALL_ARGS",
                "方法调用参数不匹配：" ++ receiver_type ++ "." ++ method_name, self._current_module, span)
            return ""
        }
        let chosen: ValkyrieFunctionSymbol = self._symbols⁅selected as usize⁆
        self._call_symbols⁅call_expr_id as usize⁆ = chosen.symbol
        if call_expr_id >= 0 && call_expr_id < self._method_receivers.length() as i32 {
            self._method_receivers⁅call_expr_id as usize⁆ = receiver_id
        }
        index = 0
        while index < argument_ids.length() {
            let expected: utf8 = selected_match.expected_types⁅index + 1⁆
            if valkyrie_is_numeric_type(expected) && argument_types⁅index⁆ == "i64" && self.ast_expr_is_unsuffixed_integer(argument_ids⁅index⁆) {
                self.set_expr_type(argument_ids⁅index⁆, expected)
            }
            index = index + 1
        }
        self.set_expr_type(call_expr_id, selected_match.return_type)
        return selected_match.return_type
    }

    micro try_associated_call(
        mut self,
        call_expr_id: i32,
        call_name: utf8,
        call_prefix: utf8,
        argument_ids: [i32],
        argument_types: [utf8],
        span: ValkyrieSpan
    ) -> utf8 {
        if call_prefix.length() == 0 {
            return ""
        }
        let normalized: utf8 = call_prefix.replace("::", ".")
        let prefix_last: utf8 = valkyrie_last_segment_after_dot(normalized)
        let mut candidate_indices: [i32] = []
        let mut symbol_index: usize = 0
        while symbol_index < self._symbols.length() {
            let symbol: ValkyrieFunctionSymbol = self._symbols⁅symbol_index⁆
            if symbol.name == call_name && symbol.param_types.length() == argument_ids.length() {
                let owner_base: utf8 = valkyrie_type_last_segment(valkyrie_type_base(symbol.owner_type))
                if owner_base.length() > 0 && owner_base == prefix_last && self.symbol_visible_from(symbol, self._current_module) {
                    candidate_indices = valkan_push(candidate_indices, symbol_index as i32)
                }
            }
            symbol_index = symbol_index + 1
        }
        if candidate_indices.length() == 0 {
            return ""
        }
        let mut selected: i32 = -1
        let mut selected_match: ValkyrieCandidateMatch = ValkyrieCandidateMatch { ok: false, return_type: "", expected_types: [] }
        let mut candidate_pos: usize = 0
        while candidate_pos < candidate_indices.length() {
            let candidate: ValkyrieFunctionSymbol = self._symbols⁅candidate_indices⁅candidate_pos⁆ as usize⁆
            let outcome: ValkyrieCandidateMatch = self.match_candidate(candidate, argument_ids, argument_types)
            if outcome.ok {
                if selected >= 0 {
                    self.fail_at("typecheck", "VAL_TYPECHECK_AMBIGUOUS_CALL",
                        "关联调用存在歧义：" ++ call_prefix ++ "." ++ call_name, self._current_module, span)
                    return ""
                }
                selected = candidate_indices⁅candidate_pos⁆
                selected_match = outcome
            }
            candidate_pos = candidate_pos + 1
        }
        if selected < 0 {
            self.fail_at("typecheck", "VAL_TYPECHECK_CALL_ARGS",
                "关联调用参数不匹配：" ++ call_prefix ++ "." ++ call_name, self._current_module, span)
            return ""
        }
        let chosen: ValkyrieFunctionSymbol = self._symbols⁅selected as usize⁆
        self._call_symbols⁅call_expr_id as usize⁆ = chosen.symbol
        self.set_expr_type(call_expr_id, selected_match.return_type)
        return selected_match.return_type
    }

    micro check_call(mut self, call_expr_id: i32, callee_expr_id: i32, argument_ids: [i32]) -> utf8 {
        let module: ValkyrieModule = self._modules⁅self._current_module⁆
        if callee_expr_id >= 0 && callee_expr_id < module.expressions.length() as i32 {
            let callee_expr: ValkyrieExpression = module.expressions⁅callee_expr_id as usize⁆
            match callee_expr.kind {
                case Field { object, field }:
                    if self.expr_is_value_receiver(module, object) {
                        return self.check_method_call(call_expr_id, object, field, argument_ids, callee_expr.span)
                    }
                else:
                    ()
            }
        }
        let callee_text: utf8 = valkyrie_expr_path_text(module, callee_expr_id)
        if callee_text.length() == 0 {
            self.fail_at("typecheck", "VAL_TYPECHECK_CALL",
                "调用目标必须是函数名或限定路径", self._current_module, self.span_of_expr(call_expr_id))
            return ""
        }
        let normalized: utf8 = callee_text.replace("::", ".")
        let sep: i32 = valkyrie_last_separator_index(normalized)
        let call_name: utf8 = if sep >= 0 { normalized.slice(sep as usize + 1, normalized.length() - sep as usize - 1) } else { normalized }
        let call_prefix: utf8 = if sep > 0 { normalized.slice(0, sep as usize) } else { "" }

        # 类型构造/转换语法：`i64(x)` 形式在无同名函数且单参数时按显式转换处理
        if call_prefix.length() == 0 && valkyrie_is_numeric_type(call_name) {
            let direct: i32 = self.find_call_candidate(call_name, call_prefix, argument_ids.length())
            if direct < 0 && argument_ids.length() == 1 {
                let value_type: utf8 = self.check_expr(argument_ids⁅0⁆)
                if self._failed {
                    return ""
                }
                if valkyrie_is_numeric_type(value_type) {
                    self.set_expr_type(call_expr_id, call_name)
                    return call_name
                }
            }
        }

        let mut argument_types: [utf8] = []
        let mut index: usize = 0
        while index < argument_ids.length() && !self._failed {
            let arg_type: utf8 = self.check_expr(argument_ids⁅index⁆)
            argument_types = valkan_push(argument_types, arg_type)
            index = index + 1
        }
        if self._failed {
            return ""
        }

        let mut candidate_indices: [i32] = []
        let mut symbol_index: usize = 0
        while symbol_index < self._symbols.length() {
            let symbol: ValkyrieFunctionSymbol = self._symbols⁅symbol_index⁆
            if symbol.name == call_name && symbol.param_types.length() == argument_ids.length() {
                let allowed: bool = if call_prefix.length() > 0 {
                    self.symbol_allowed_for_qualified(symbol, self._current_module, call_prefix)
                }
                else {
                    self.symbol_allowed_for_unqualified(symbol, self._current_module)
                }
                if allowed {
                    candidate_indices = valkan_push(candidate_indices, symbol_index as i32)
                }
            }
            symbol_index = symbol_index + 1
        }
        if candidate_indices.length() == 0 {
            let associated_type: utf8 = self.try_associated_call(
                call_expr_id, call_name, call_prefix, argument_ids, argument_types, self.span_of_expr(call_expr_id))
            if self._failed {
                return ""
            }
            if associated_type.length() > 0 {
                return associated_type
            }
            let variant_type: utf8 = self.try_variant_construct(
                call_expr_id, call_name, call_prefix, argument_ids, argument_types, self.span_of_expr(call_expr_id))
            if self._failed {
                return ""
            }
            if variant_type.length() > 0 {
                return variant_type
            }
            self.fail_at("typecheck", "VAL_TYPECHECK_UNRESOLVED_CALL",
                "未解析的调用：" ++ callee_text, self._current_module, self.span_of_expr(call_expr_id))
            return ""
        }

        let mut selected: i32 = -1
        let mut selected_match: ValkyrieCandidateMatch = ValkyrieCandidateMatch { ok: false, return_type: "", expected_types: [] }
        let mut candidate_pos: usize = 0
        while candidate_pos < candidate_indices.length() {
            let candidate: ValkyrieFunctionSymbol = self._symbols⁅candidate_indices⁅candidate_pos⁆ as usize⁆
            let outcome: ValkyrieCandidateMatch = self.match_candidate(candidate, argument_ids, argument_types)
            if outcome.ok {
                if selected >= 0 {
                    self.fail_at("typecheck", "VAL_TYPECHECK_AMBIGUOUS_CALL",
                        "重载调用存在歧义：" ++ callee_text, self._current_module, self.span_of_expr(call_expr_id))
                    return ""
                }
                selected = candidate_indices⁅candidate_pos⁆
                selected_match = outcome
            }
            candidate_pos = candidate_pos + 1
        }
        if selected < 0 {
            let first_candidate: ValkyrieFunctionSymbol = self._symbols⁅candidate_indices⁅0⁆ as usize⁆
            let mut detail: utf8 = callee_text ++ "("
            let mut d_index: usize = 0
            while d_index < argument_types.length() {
                if d_index > 0 {
                    detail = detail ++ ", "
                }
                detail = detail ++ argument_types⁅d_index⁆
                d_index = d_index + 1
            }
            detail = detail ++ ")"
            self.fail_at("typecheck", "VAL_TYPECHECK_CALL_ARGS",
                "调用参数不匹配：" ++ detail, self._current_module, self.span_of_expr(call_expr_id))
            return ""
        }

        let chosen: ValkyrieFunctionSymbol = self._symbols⁅selected as usize⁆
        self._call_symbols⁅call_expr_id as usize⁆ = chosen.symbol
        # 整数未定后缀字面量在调用点按形参类型落定
        index = 0
        while index < argument_ids.length() {
            let expected: utf8 = selected_match.expected_types⁅index⁆
            if valkyrie_is_numeric_type(expected) && argument_types⁅index⁆ == "i64" && self.ast_expr_is_unsuffixed_integer(argument_ids⁅index⁆) {
                self.set_expr_type(argument_ids⁅index⁆, expected)
                argument_types⁅index⁆ = expected
            }
            index = index + 1
        }
        self.set_expr_type(call_expr_id, selected_match.return_type)
        return selected_match.return_type
    }

    micro find_call_candidate(self, name: utf8, prefix: utf8, arity: usize) -> i32 {
        let mut index: usize = 0
        while index < self._symbols.length() {
            let symbol: ValkyrieFunctionSymbol = self._symbols⁅index⁆
            if symbol.name == name && symbol.param_types.length() == arity {
                let allowed: bool = if prefix.length() > 0 {
                    self.symbol_allowed_for_qualified(symbol, self._current_module, prefix)
                }
                else {
                    self.symbol_allowed_for_unqualified(symbol, self._current_module)
                }
                if allowed {
                    return index as i32
                }
            }
            index = index + 1
        }
        return -1
    }

    micro variant_prefix_allows(self, prefix: utf8, item: ValkyrieUnite) -> bool {
        if prefix.length() == 0 {
            return true
        }
        let normalized: utf8 = prefix.replace("::", ".")
        let last: utf8 = valkyrie_last_segment_after_dot(normalized)
        if item.name.name == prefix || item.name.name == normalized || item.name.name == last {
            return true
        }
        if item.namespace_path.replace("::", ".") == normalized {
            return true
        }
        return false
    }

    micro try_variant_construct(
        mut self,
        call_expr_id: i32,
        call_name: utf8,
        call_prefix: utf8,
        argument_ids: [i32],
        argument_types: [utf8],
        span: ValkyrieSpan
    ) -> utf8 {
        let mut matches: i32 = 0
        let mut found_type: utf8 = ""
        let mut found_fields: [ValkyrieField] = []
        let mut found_params: [utf8] = []
        let mut module_index: usize = 0
        while module_index < self._modules.length() {
            let module: ValkyrieModule = self._modules⁅module_index⁆
            let mut unite_index: usize = 0
            while unite_index < module.unites.length() {
                let item: ValkyrieUnite = module.unites⁅unite_index⁆
                if self.variant_prefix_allows(call_prefix, item) {
                    let mut variant_index: usize = 0
                    while variant_index < item.variants.length() {
                        let variant: ValkyrieVariant = item.variants⁅variant_index⁆
                        if variant.name == call_name {
                            matches = matches + 1
                            found_type = item.name.name
                            found_fields = variant.fields
                            found_params = item.type_parameters
                        }
                        variant_index = variant_index + 1
                    }
                }
                unite_index = unite_index + 1
            }
            module_index = module_index + 1
        }
        if matches == 0 {
            return ""
        }
        if matches > 1 {
            self.fail_at("typecheck", "VAL_TYPECHECK_AMBIGUOUS_CALL",
                "变体构造存在歧义：" ++ call_name, self._current_module, span)
            return ""
        }
        if found_fields.length() != argument_ids.length() {
            self.fail_at("typecheck", "VAL_TYPECHECK_CALL_ARGS",
                "变体构造参数数量不匹配：" ++ found_type ++ "." ++ call_name, self._current_module, span)
            return ""
        }
        let mut bindings: [utf8] = valkan_empty_strings(found_params.length())
        let mut index: usize = 0
        while index < found_fields.length() {
            let declared: utf8 = found_fields⁅index⁆.ty
            let slot: i32 = valkan_string_list_index(found_params, declared)
            let mut expected: utf8 = declared
            if slot >= 0 {
                let bound: utf8 = bindings⁅slot as usize⁆
                if bound.length() == 0 {
                    bindings⁅slot as usize⁆ = argument_types⁅index⁆
                    expected = argument_types⁅index⁆
                }
                else {
                    expected = bound
                }
            }
            if !self.types_compatible(expected, argument_types⁅index⁆, argument_ids⁅index⁆) {
                self.fail_at("typecheck", "VAL_TYPECHECK_CALL_ARGS",
                    "变体构造参数类型不匹配：" ++ found_type ++ "." ++ call_name, self._current_module, span)
                return ""
            }
            if valkyrie_is_numeric_type(expected) && argument_types⁅index⁆ == "i64" && self.ast_expr_is_unsuffixed_integer(argument_ids⁅index⁆) {
                self.set_expr_type(argument_ids⁅index⁆, expected)
            }
            index = index + 1
        }
        let mut result_type: utf8 = found_type
        if found_params.length() > 0 && bindings.length() > 0 {
            let mut generic_args: utf8 = ""
            let mut binding_index: usize = 0
            while binding_index < bindings.length() {
                if binding_index > 0 {
                    generic_args = generic_args ++ ", "
                }
                generic_args = generic_args ++ bindings⁅binding_index⁆
                binding_index = binding_index + 1
            }
            result_type = found_type ++ "<" ++ generic_args ++ ">"
        }
        self.set_expr_type(call_expr_id, result_type)
        if call_expr_id >= 0 && call_expr_id < self._variant_types.length() as i32 {
            self._variant_types⁅call_expr_id as usize⁆ = found_type
            self._variant_names⁅call_expr_id as usize⁆ = call_name
        }
        return result_type
    }

    micro match_candidate(self, symbol: ValkyrieFunctionSymbol, argument_ids: [i32], argument_types: [utf8]) -> ValkyrieCandidateMatch {
        let mut bindings: [utf8] = valkan_empty_strings(symbol.type_parameters.length())
        let mut expected_types: [utf8] = []
        let mut index: usize = 0
        while index < symbol.param_types.length() {
            let declared: utf8 = symbol.param_types⁅index⁆
            let actual: utf8 = argument_types⁅index⁆
            let generic_slot: i32 = valkan_string_list_index(symbol.type_parameters, declared)
            if generic_slot >= 0 {
                let bound: utf8 = bindings⁅generic_slot as usize⁆
                if bound.length() == 0 {
                    bindings⁅generic_slot as usize⁆ = actual
                    expected_types = valkan_push(expected_types, actual)
                }
                else {
                    if !self.types_compatible(bound, actual, argument_ids⁅index⁆) {
                        return ValkyrieCandidateMatch { ok: false, return_type: "", expected_types: [] }
                    }
                    expected_types = valkan_push(expected_types, bound)
                }
            }
            else {
                if !self.types_compatible(declared, actual, argument_ids⁅index⁆) {
                    return ValkyrieCandidateMatch { ok: false, return_type: "", expected_types: [] }
                }
                expected_types = valkan_push(expected_types, declared)
            }
            index = index + 1
        }
        let mut return_type: utf8 = symbol.return_type
        let generic_return: i32 = valkan_string_list_index(symbol.type_parameters, return_type)
        if generic_return >= 0 {
            let bound_return: utf8 = bindings⁅generic_return as usize⁆
            if bound_return.length() == 0 {
                return ValkyrieCandidateMatch { ok: false, return_type: "", expected_types: [] }
            }
            return_type = bound_return
        }
        return ValkyrieCandidateMatch {
            ok: true,
            return_type: return_type,
            expected_types: expected_types
        }
    }

    # ── HIR 构造 ──────────────────────────────────────────────

    micro build_hir_modules(self) -> [HirModule] {
        let mut result: [HirModule] = []
        let mut module_index: usize = 0
        while module_index < self._modules.length() {
            result = valkan_push(result, self.build_hir_module(module_index))
            module_index = module_index + 1
        }
        return result
    }

    micro build_hir_module(self, module_index: usize) -> HirModule {
        let module: ValkyrieModule = self._modules⁅module_index⁆
        let annotation: ValkyrieModuleAnnotation = if module_index < self._annotations.length() {
            self._annotations⁅module_index⁆
        }
        else {
            ValkyrieModuleAnnotation {
                expr_types: [],
                call_symbols: [],
                variant_types: [],
                variant_names: [],
                pattern_types: [],
                method_receivers: []
            }
        }
        let mut lowered: HirModule = empty_hir_module(self._units⁅module_index⁆.package_name, module.path)
        lowered.namespace_name = self.module_namespace(module_index)

        let mut import_index: usize = 0
        while import_index < module.imports.length() {
            let item: ValkyrieImport = module.imports⁅import_index⁆
            lowered.imports = valkan_push(lowered.imports, HirImport {
                path: item.path,
                bindings: item.bindings,
                glob: item.glob,
                alias: item.alias
            })
            import_index = import_index + 1
        }

        let mut structure_index: usize = 0
        while structure_index < module.structures.length() {
            let item: ValkyrieStructure = module.structures⁅structure_index⁆
            let mut fields: [HirField] = []
            let mut field_index: usize = 0
            while field_index < item.fields.length() {
                let field: ValkyrieField = item.fields⁅field_index⁆
                fields = valkan_push(fields, HirField {
                    name: field.name,
                    ty: valkyrie_trim_type_text(field.ty),
                    is_mutable: field.is_mutable
                })
                field_index = field_index + 1
            }
            lowered.structures = valkan_push(lowered.structures, HirStruct {
                name: item.name.name,
                namespace_name: item.namespace_path,
                type_parameters: item.type_parameters,
                fields: fields,
                is_class: item.is_class
            })
            structure_index = structure_index + 1
        }

        let mut unite_index: usize = 0
        while unite_index < module.unites.length() {
            let item: ValkyrieUnite = module.unites⁅unite_index⁆
            let mut variants: [HirVariant] = []
            let mut variant_index: usize = 0
            while variant_index < item.variants.length() {
                let variant: ValkyrieVariant = item.variants⁅variant_index⁆
                let mut fields: [HirField] = []
                let mut field_index: usize = 0
                while field_index < variant.fields.length() {
                    let field: ValkyrieField = variant.fields⁅field_index⁆
                    fields = valkan_push(fields, HirField {
                        name: field.name,
                        ty: valkyrie_trim_type_text(field.ty),
                        is_mutable: field.is_mutable
                    })
                    field_index = field_index + 1
                }
                variants = valkan_push(variants, HirVariant { name: variant.name, fields: fields })
                variant_index = variant_index + 1
            }
            lowered.unites = valkan_push(lowered.unites, HirUnite {
                name: item.name.name,
                namespace_name: item.namespace_path,
                type_parameters: item.type_parameters,
                variants: variants
            })
            unite_index = unite_index + 1
        }

        let mut enum_index: usize = 0
        while enum_index < module.enum_declarations.length() {
            let item: ValkyrieEnum = module.enum_declarations⁅enum_index⁆
            lowered.enum_declarations = valkan_push(lowered.enum_declarations, HirEnum {
                name: item.name.name,
                namespace_name: item.namespace_path,
                variants: item.variants
            })
            enum_index = enum_index + 1
        }

        let mut pattern_index: usize = 0
        while pattern_index < module.patterns.length() {
            let pattern: ValkyriePattern = module.patterns⁅pattern_index⁆
            let mut pattern_type: utf8 = ""
            if pattern_index < annotation.pattern_types.length() {
                pattern_type = annotation.pattern_types⁅pattern_index⁆
            }
            let mut binding_types: [utf8] = []
            let mut binding_fields: [utf8] = []
            if pattern.kind == "variant_positional" || pattern.kind == "variant_record" {
                let layout: ValkyriePatternLayout = self.pattern_binding_layout(pattern, pattern_type)
                if layout.ok {
                    binding_types = layout.binding_types
                    binding_fields = layout.field_names
                }
            }
            lowered.match_patterns = valkan_push(lowered.match_patterns, HirMatchPattern {
                kind: pattern.kind,
                text: pattern.text,
                type_name: pattern_type,
                bindings: pattern.bindings,
                binding_types: binding_types,
                binding_fields: binding_fields
            })
            pattern_index = pattern_index + 1
        }

        let mut match_arm_index: usize = 0
        while match_arm_index < module.match_arms.length() {
            let arm: ValkyrieMatchArm = module.match_arms⁅match_arm_index⁆
            lowered.match_arms = valkan_push(lowered.match_arms, HirMatchArm {
                pattern: arm.pattern,
                guard: arm.guard,
                body: arm.body
            })
            match_arm_index = match_arm_index + 1
        }

        # 表达式按 AST 索引同序逐项转换，保持操作数索引一致。
        let mut expr_index: usize = 0
        while expr_index < module.expressions.length() {
            let expr: ValkyrieExpression = module.expressions⁅expr_index⁆
            let ty: utf8 = if expr_index < annotation.expr_types.length() && annotation.expr_types⁅expr_index⁆.length() > 0 {
                annotation.expr_types⁅expr_index⁆
            }
            else {
                "unit"
            }
            let kind: HirExprKind = self.lower_hir_expr_kind(module, expr_index as i32, expr, annotation)
            lowered.expressions = valkan_push(lowered.expressions, HirExpr {
                kind: kind,
                ty: ty,
                span: expr.span
            })
            expr_index = expr_index + 1
        }

        let mut stmt_index: usize = 0
        while stmt_index < module.statements.length() {
            let stmt: ValkyrieStatement = module.statements⁅stmt_index⁆
            let kind: HirStmtKind = self.lower_hir_stmt_kind(module, stmt, annotation)
            lowered.statements = valkan_push(lowered.statements, HirStatement { kind: kind, span: stmt.span })
            stmt_index = stmt_index + 1
        }

        let mut block_index: usize = 0
        while block_index < module.blocks.length() {
            let block: ValkyrieBlock = module.blocks⁅block_index⁆
            lowered.blocks = valkan_push(lowered.blocks, HirBlock {
                statements: block.statements,
                has_tail: block.has_tail,
                tail: block.tail,
                span: block.span
            })
            block_index = block_index + 1
        }

        let mut function_index: usize = 0
        while function_index < module.functions.length() {
            let function_decl: ValkyrieFunction = module.functions⁅function_index⁆
            let symbol_entry: i32 = self.find_symbol_by_origin(module_index, function_index)
            let mut symbol_name: utf8 = function_decl.name.name
            if symbol_entry >= 0 {
                symbol_name = self._symbols⁅symbol_entry as usize⁆.symbol
            }
            let mut params: [HirParam] = []
            let mut param_index: usize = 0
            while param_index < function_decl.parameters.length() {
                let param: ValkyrieParameter = function_decl.parameters⁅param_index⁆
                let mut p_ty: utf8 = valkyrie_trim_type_text(param.ty)
                if param.is_self && p_ty.length() == 0 {
                    p_ty = function_decl.owner_type
                }
                params = valkan_push(params, HirParam {
                    name: param.name.name,
                    ty: p_ty,
                    is_mutable: param.is_mutable,
                    is_self: param.is_self
                })
                param_index = param_index + 1
            }
            let return_type: utf8 = valkyrie_trim_type_text(function_decl.return_type)
            lowered.functions = valkan_push(lowered.functions, HirFunction {
                symbol: symbol_name,
                name: function_decl.name.name,
                package_name: self._units⁅module_index⁆.package_name,
                namespace_name: self.function_namespace(module_index, function_index),
                owner_type: function_decl.owner_type,
                type_parameters: function_decl.type_parameters,
                params: params,
                return_type: return_type,
                body_block: function_decl.body_block,
                attributes: function_decl.attributes,
                is_private: function_decl.is_private,
                is_exported: hir_function_is_exported(function_decl.attributes),
                span: function_decl.span
            })
            function_index = function_index + 1
        }
        return lowered
    }

    micro find_symbol_by_origin(self, module_index: usize, function_index: usize) -> i32 {
        let mut index: usize = 0
        while index < self._symbols.length() {
            let symbol: ValkyrieFunctionSymbol = self._symbols⁅index⁆
            if symbol.module_index == module_index && symbol.function_index == function_index {
                return index as i32
            }
            index = index + 1
        }
        return -1
    }

    micro lower_hir_expr_kind(self, module: ValkyrieModule, expr_id: i32, expr: ValkyrieExpression, annotation: ValkyrieModuleAnnotation) -> HirExprKind {
        match expr.kind {
            case IntegerLiteral { value }:
                return hir_expr_integer(value)
            case FloatLiteral { value }:
                return hir_expr_float(value)
            case StringLiteral { value }:
                return hir_expr_string(value)
            case BoolLiteral { value }:
                return hir_expr_bool(value)
            case UnitLiteral:
                return hir_expr_null()
            case NullLiteral:
                return hir_expr_null()
            case Name { path }:
                return hir_expr_name(path)
            case Unary { op, operand }:
                return hir_expr_unary(op, operand)
            case Binary { op, left, right }:
                return hir_expr_binary(op, left, right)
            case Call { callee, arguments }:
                let mut symbol_text: utf8 = ""
                if expr_id >= 0 && expr_id < annotation.call_symbols.length() as i32 {
                    symbol_text = annotation.call_symbols⁅expr_id as usize⁆
                }
                let callee_text: utf8 = valkyrie_expr_path_text(module, callee)
                if symbol_text.length() == 0 && expr_id >= 0 && expr_id < annotation.variant_types.length() as i32 {
                    let variant_type: utf8 = annotation.variant_types⁅expr_id as usize⁆
                    if variant_type.length() > 0 {
                        let variant_name: utf8 = annotation.variant_names⁅expr_id as usize⁆
                        let fields: [ValkyrieField] = self.unite_variant_fields(variant_type, variant_name)
                        let mut field_names: [utf8] = []
                        let mut field_index: usize = 0
                        while field_index < fields.length() {
                            field_names = valkan_push(field_names, fields⁅field_index⁆.name)
                            field_index = field_index + 1
                        }
                        return hir_expr_variant_construct(variant_type, variant_name, field_names, arguments)
                    }
                }
                let mut full_arguments: [i32] = arguments
                if expr_id >= 0 && expr_id < annotation.method_receivers.length() as i32 {
                    let receiver: i32 = annotation.method_receivers⁅expr_id as usize⁆
                    if receiver >= 0 {
                        let mut combined: [i32] = []
                        combined = valkan_push(combined, receiver)
                        let mut argument_index: usize = 0
                        while argument_index < arguments.length() {
                            combined = valkan_push(combined, arguments⁅argument_index⁆)
                            argument_index = argument_index + 1
                        }
                        full_arguments = combined
                    }
                }
                return hir_expr_call(symbol_text, callee_text, full_arguments)
            case Field { object, field }:
                if expr_id >= 0 && expr_id < annotation.variant_types.length() as i32 && annotation.variant_types⁅expr_id as usize⁆.length() > 0 {
                    return hir_expr_enum_variant(annotation.variant_types⁅expr_id as usize⁆, annotation.variant_names⁅expr_id as usize⁆)
                }
                return hir_expr_field(object, field)
            case Index { object, index, cardinal }:
                return hir_expr_index(object, index, cardinal)
            case Cast { value, ty }:
                return hir_expr_cast(value, ty)
            case StructLiteral { type_name, field_names, field_values }:
                return hir_expr_struct_literal(type_name, field_names, field_values)
            case ArrayLiteral { elements }:
                return hir_expr_array_literal(elements)
            case IfExpr { condition, then_block, has_else, else_block }:
                return hir_expr_if(condition, then_block, has_else, else_block)
            case BlockExpr { block }:
                return hir_expr_block(block)
            case MatchExpr { scrutinee, arms }:
                return hir_expr_match(scrutinee, arms)
            case Missing:
                return hir_expr_missing()
        }
    }

    micro lower_hir_stmt_kind(self, module: ValkyrieModule, stmt: ValkyrieStatement, annotation: ValkyrieModuleAnnotation) -> HirStmtKind {
        match stmt.kind {
            case Let { is_mutable, name, ty, has_type, has_init, init }:
                let mut resolved_ty: utf8 = valkyrie_trim_type_text(ty)
                if !has_type {
                    if has_init && init >= 0 && init < annotation.expr_types.length() as i32 {
                        resolved_ty = annotation.expr_types⁅init as usize⁆
                    }
                }
                return hir_stmt_let(is_mutable, name, resolved_ty, has_init, init)
            case Assign { target, op, value }:
                return hir_stmt_assign(target, op, value)
            case Expr { expr }:
                return hir_stmt_expr(expr)
            case Return { has_value, value }:
                return hir_stmt_return(has_value, value)
            case If { condition, then_block, has_else, else_block }:
                return hir_stmt_if(condition, then_block, has_else, else_block)
            case While { condition, body }:
                return hir_stmt_while(condition, body)
            case Break:
                return hir_stmt_break()
            case Continue:
                return hir_stmt_continue()
            case NestedFunction { function_index }:
                return hir_stmt_nop()
        }
    }
}

micro valkyrie_last_segment_after_dot(text: utf8) -> utf8 {
    let index: i32 = valkyrie_last_separator_index(text)
    if index < 0 {
        return text
    }
    return text.slice(index as usize + 1, text.length() - index as usize - 1)
}
