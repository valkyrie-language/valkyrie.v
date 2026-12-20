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

micro valkyrie_generic_inner(ty: utf8) -> utf8 {
    let trimmed: utf8 = valkyrie_trim_type_text(ty)
    let mut open_index: i32 = -1
    let mut index: usize = 0
    while index < trimmed.length() {
        let ch: utf8 = trimmed.slice(index, 1)
        if ch == "<" || ch == "⟨" {
            open_index = index as i32
            break
        }
        index = index + 1
    }
    if open_index < 0 {
        return ""
    }
    let mut depth: i32 = 0
    let mut cursor: usize = open_index as usize
    while cursor < trimmed.length() {
        let ch: utf8 = trimmed.slice(cursor, 1)
        if ch == "<" || ch == "⟨" {
            depth = depth + 1
        }
        else if ch == ">" || ch == "⟩" {
            depth = depth - 1
            if depth == 0 {
                return trimmed.slice(open_index as usize + 1, cursor - open_index as usize - 1)
            }
        }
        cursor = cursor + 1
    }
    return ""
}

micro valkyrie_split_type_list(inner: utf8) -> [utf8] {
    let mut result: [utf8] = []
    if inner.length() == 0 {
        return result
    }
    let mut depth: i32 = 0
    let mut start: usize = 0
    let mut index: usize = 0
    while index <= inner.length() {
        let at_end: bool = index == inner.length()
        let ch: utf8 = if at_end { "" } else { inner.slice(index, 1) }
        if !at_end && (ch == "<" || ch == "⟨" || ch == "(" || ch == "[") {
            depth = depth + 1
        }
        else if !at_end && (ch == ">" || ch == "⟩" || ch == ")" || ch == "]") {
            if depth > 0 {
                depth = depth - 1
            }
        }
        if at_end || (ch == "," && depth == 0) {
            let part: utf8 = inner.slice(start, index - start).trim()
            if part.length() > 0 {
                result = valkan_push(result, part)
            }
            start = index + 1
        }
        index = index + 1
    }
    return result
}

micro valkyrie_owner_type_parameters(owner_type: utf8) -> [utf8] {
    return valkyrie_split_type_list(valkyrie_generic_inner(owner_type))
}

micro valkyrie_type_arguments(type_name: utf8) -> [utf8] {
    return valkyrie_split_type_list(valkyrie_generic_inner(type_name))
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
        let generic_args: [utf8] = valkyrie_type_arguments(ty)
        let mut generic_index: usize = 0
        while generic_index < generic_args.length() {
            if !self.type_is_known(generic_args⁅generic_index⁆) {
                return false
            }
            generic_index = generic_index + 1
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
}
