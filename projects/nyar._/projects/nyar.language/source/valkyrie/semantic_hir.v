namespace nyar.language.valkyrie;

using nyar.language.valkyrie;

using std.data.text.valkyrie;
using std.collection::{ArrayList};
using nyar.language.valkyrie.hir;

imply ValkyrieAnalyzer {
    # ── HIR 构造 ──────────────────────────────────────────────

    micro build_hir_modules(mut self) -> [HirModule] {
        let mut result: ArrayList<HirModule> = ArrayList::new(self._modules.length())
        let mut module_index: usize = 0
        while module_index < self._modules.length() {
            result.push(self.build_hir_module(module_index))
            module_index = module_index + 1
        }
        return result.to_array()
    }

    micro build_hir_module(mut self, module_index: usize) -> HirModule {
        # 模式字段布局按当前模块作用域判定可见性，必须先切换到本模块。
        self._current_module = module_index
        let module: ValkyrieModule = self._modules⁅module_index⁆
        let annotation: ValkyrieModuleAnnotation = if module_index < self._annotations.length() {
            self._annotations⁅module_index⁆
        }
        else {
            ValkyrieModuleAnnotation {
                expr_types: [],
                call_symbols: [],
                call_declarations: [],
                variant_types: [],
                variant_names: [],
                pattern_types: [],
                method_receivers: []
            }
        }
        let mut lowered: HirModule = empty_hir_module(self._units⁅module_index⁆.package_name, module.path)
        lowered.namespace_name = self.module_namespace(module_index)

        let mut imports: ArrayList<HirImport> = ArrayList::new(module.imports.length())
        let mut import_index: usize = 0
        while import_index < module.imports.length() {
            let item: ValkyrieImport = module.imports⁅import_index⁆
            imports.push(HirImport {
                path: item.path,
                bindings: item.bindings,
                glob: item.glob,
                alias: item.alias
            })
            import_index = import_index + 1
        }
        lowered.imports = imports.to_array()

        let mut structures: ArrayList<HirStruct> = ArrayList::new(module.structures.length())
        let mut structure_index: usize = 0
        while structure_index < module.structures.length() {
            let item: ValkyrieStructure = module.structures⁅structure_index⁆
            let mut fields: ArrayList<HirField> = ArrayList::new(item.fields.length())
            let mut field_index: usize = 0
            while field_index < item.fields.length() {
                let field: ValkyrieField = item.fields⁅field_index⁆
                let mut field_ty: utf8 = valkyrie_trim_type_text(field.ty)
                let mut alias_guard: i32 = 0
                while alias_guard < 8 {
                    let alias: utf8 = self.valkyrie_alias_target(field_ty)
                    if alias.length() > 0 {
                        field_ty = alias
                        alias_guard = alias_guard + 1
                    }
                    else {
                        break
                    }
                }
                fields.push(HirField {
                    name: field.name,
                    ty: field_ty,
                    is_mutable: field.is_mutable
                })
                field_index = field_index + 1
            }
            structures.push(HirStruct {
                name: item.name.name,
                namespace_name: item.namespace_path,
                type_parameters: item.type_parameters,
                fields: fields.to_array(),
                is_class: item.is_class
            })
            structure_index = structure_index + 1
        }
        lowered.structures = structures.to_array()

        let mut unites: ArrayList<HirUnite> = ArrayList::new(module.unites.length())
        let mut unite_index: usize = 0
        while unite_index < module.unites.length() {
            let item: ValkyrieUnite = module.unites⁅unite_index⁆
            let mut variants: ArrayList<HirVariant> = ArrayList::new(item.variants.length())
            let mut variant_index: usize = 0
            while variant_index < item.variants.length() {
                let variant: ValkyrieVariant = item.variants⁅variant_index⁆
                let mut fields: ArrayList<HirField> = ArrayList::new(variant.fields.length())
                let mut field_index: usize = 0
                while field_index < variant.fields.length() {
                    let field: ValkyrieField = variant.fields⁅field_index⁆
                    let mut field_ty: utf8 = valkyrie_trim_type_text(field.ty)
                    let mut alias_guard: i32 = 0
                    while alias_guard < 8 {
                        let alias: utf8 = self.valkyrie_alias_target(field_ty)
                        if alias.length() > 0 {
                            field_ty = alias
                            alias_guard = alias_guard + 1
                        }
                        else {
                            break
                        }
                    }
                    fields.push(HirField {
                        name: field.name,
                        ty: field_ty,
                        is_mutable: field.is_mutable
                    })
                    field_index = field_index + 1
                }
                variants.push(HirVariant { name: variant.name, fields: fields.to_array() })
                variant_index = variant_index + 1
            }
            unites.push(HirUnite {
                name: item.name.name,
                namespace_name: item.namespace_path,
                type_parameters: item.type_parameters,
                variants: variants.to_array()
            })
            unite_index = unite_index + 1
        }
        lowered.unites = unites.to_array()

        let mut hir_enums: ArrayList<HirEnum> = ArrayList::new(module.enum_declarations.length())
        let mut enum_index: usize = 0
        while enum_index < module.enum_declarations.length() {
            let item: ValkyrieEnum = module.enum_declarations⁅enum_index⁆
            hir_enums.push(HirEnum {
                name: item.name.name,
                namespace_name: item.namespace_path,
                variants: item.variants
            })
            enum_index = enum_index + 1
        }
        lowered.enum_declarations = hir_enums.to_array()

        let mut flags: ArrayList<HirFlags> = ArrayList::new(module.flag_declarations.length())
        let mut flag_index: usize = 0
        while flag_index < module.flag_declarations.length() {
            let item: ValkyrieFlags = module.flag_declarations⁅flag_index⁆
            flags.push(HirFlags {
                name: item.name.name,
                namespace_name: item.namespace_path,
                members: self.flags_hir_members(module, item)
            })
            flag_index = flag_index + 1
        }
        lowered.flags = flags.to_array()

        let mut match_patterns: ArrayList<HirMatchPattern> = ArrayList::new(module.patterns.length())
        let mut pattern_index: usize = 0
        while pattern_index < module.patterns.length() {
            let pattern: ValkyriePattern = module.patterns⁅pattern_index⁆
            let mut pattern_type: utf8 = ""
            if pattern_index < annotation.pattern_types.length() {
                pattern_type = annotation.pattern_types⁅pattern_index⁆
            }
            let mut binding_types: [utf8] = []
            let mut binding_fields: [utf8] = []
            match pattern.kind {
                case VariantPositional | VariantRecord:
                    let layout: ValkyriePatternLayout = self.pattern_binding_layout(pattern, pattern_type)
                    if layout.ok {
                        binding_types = layout.binding_types
                        binding_fields = layout.field_names
                    }
                case VariantName | Literal:
                    ()
            }
            let pattern_type_name: utf8 = if pattern_type.length() > 0 {
                let pattern_key: utf8 = self.type_declaration_key(pattern_type)
                if pattern_key.length() > 0 {
                    pattern_key
                }
                else {
                    valkyrie_type_last_segment(valkyrie_type_base(pattern_type))
                }
            }
            else {
                ""
            }
            match_patterns.push(HirMatchPattern {
                kind: pattern.kind,
                text: pattern.text,
                type_name: pattern_type_name,
                bindings: pattern.bindings,
                binding_types: binding_types,
                binding_fields: binding_fields
            })
            pattern_index = pattern_index + 1
        }
        lowered.match_patterns = match_patterns.to_array()

        let mut match_arms: ArrayList<HirMatchArm> = ArrayList::new(module.match_arms.length())
        let mut match_arm_index: usize = 0
        while match_arm_index < module.match_arms.length() {
            let arm: ValkyrieMatchArm = module.match_arms⁅match_arm_index⁆
            match_arms.push(HirMatchArm {
                pattern: arm.pattern,
                guard: arm.guard,
                body: arm.body
            })
            match_arm_index = match_arm_index + 1
        }
        lowered.match_arms = match_arms.to_array()

        # 表达式按 AST 索引同序逐项转换，保持操作数索引一致。
        # 使用 ArrayList 批量构造，避免逐项数组拼接复制整表导致 O(N²) 分配。
        let mut expressions: ArrayList<HirExpr> = ArrayList::new(module.expressions.length())
        let mut expr_index: usize = 0
        while expr_index < module.expressions.length() {
            let expr: ValkyrieExpression = module.expressions⁅expr_index⁆
            let ty: utf8 = if expr_index < annotation.expr_types.length() && annotation.expr_types⁅expr_index⁆.length() > 0 {
                annotation.expr_types⁅expr_index⁆
            }
            else {
                "unit"
            }
            let kind: HirExprKind = self.lower_hir_expr_kind(module_index, module, expr_index as i32, expr, annotation)
            expressions.push(HirExpr {
                kind: kind,
                ty: ty,
                span: expr.span
            })
            expr_index = expr_index + 1
        }
        lowered.expressions = expressions.to_array()

        let mut statements: ArrayList<HirStatement> = ArrayList::new(module.statements.length())
        let mut stmt_index: usize = 0
        while stmt_index < module.statements.length() {
            let stmt: ValkyrieStatement = module.statements⁅stmt_index⁆
            let kind: HirStmtKind = self.lower_hir_stmt_kind(module, stmt, annotation)
            statements.push(HirStatement { kind: kind, span: stmt.span })
            stmt_index = stmt_index + 1
        }
        lowered.statements = statements.to_array()

        let mut blocks: ArrayList<HirBlock> = ArrayList::new(module.blocks.length())
        let mut block_index: usize = 0
        while block_index < module.blocks.length() {
            let block: ValkyrieBlock = module.blocks⁅block_index⁆
            blocks.push(HirBlock {
                statements: block.statements,
                has_tail: block.has_tail,
                tail: block.tail,
                span: block.span
            })
            block_index = block_index + 1
        }
        lowered.blocks = blocks.to_array()

        let mut functions: ArrayList<HirFunction> = ArrayList::new(module.functions.length())
        let mut function_index: usize = 0
        while function_index < module.functions.length() {
            let function_decl: ValkyrieFunction = module.functions⁅function_index⁆
            let mut is_host_contract: bool = false
            let mut attr_index: usize = 0
            while attr_index < function_decl.attributes.length() {
                if function_decl.attributes⁅attr_index⁆.name == "host_contract" {
                    is_host_contract = true
                }
                attr_index = attr_index + 1
            }
            if (is_host_contract && !function_decl.has_body)
                || val_has_attribute(function_decl.attributes, "x86_64_operator") {
                function_index = function_index + 1
                continue
            }
            # 泛型模板只用于特化，不直接发射：未替换的类型形参上无法确定 trait 方法实现。
            if function_decl.type_parameters.length() > 0
                || self.owner_has_unresolved_type_params(function_decl.owner_type) {
                function_index = function_index + 1
                continue
            }
            let symbol_entry: i32 = self.find_symbol_by_origin(module_index, function_index)
            let mut symbol_name: utf8 = function_decl.name.name
            if symbol_entry >= 0 {
                symbol_name = self._symbols⁅symbol_entry as usize⁆.symbol
            }
            let mut params: ArrayList<HirParam> = ArrayList::new(function_decl.parameters.length())
            let mut param_index: usize = 0
            while param_index < function_decl.parameters.length() {
                let param: ValkyrieParameter = function_decl.parameters⁅param_index⁆
                let mut p_ty: utf8 = valkyrie_type_canonical(valkyrie_trim_type_text(param.ty))
                if param.is_self && p_ty.length() == 0 {
                    p_ty = valkyrie_type_canonical(function_decl.owner_type)
                }
                params.push(HirParam {
                    name: param.name.name,
                    ty: p_ty,
                    is_mutable: param.is_mutable,
                    is_self: param.is_self
                })
                param_index = param_index + 1
            }
            let return_type: utf8 = valkyrie_type_canonical(valkyrie_trim_type_text(function_decl.return_type))
            functions.push(HirFunction {
                declaration: symbol_entry,
                symbol: symbol_name,
                name: function_decl.name.name,
                package_name: self._units⁅module_index⁆.package_name,
                namespace_name: self.function_namespace(module_index, function_index),
                owner_type: function_decl.owner_type,
                type_parameters: function_decl.type_parameters,
                params: params.to_array(),
                return_type: return_type,
                body_block: function_decl.body_block,
                attributes: function_decl.attributes,
                is_private: function_decl.is_private,
                is_exported: hir_function_is_exported(function_decl.attributes),
                span: function_decl.span
            })
            function_index = function_index + 1
        }
        lowered.functions = functions.to_array()
        return lowered
    }

    micro find_symbol_by_origin(self, module_index: usize, function_index: usize) -> i32 {
        if module_index >= self._module_function_symbols.length() {
            return -1
        }
        let origin_slots: [i32] = self._module_function_symbols⁅module_index⁆
        if function_index >= origin_slots.length() {
            return -1
        }
        return origin_slots⁅function_index⁆
    }

    # 调用操作结算：有声明身份时只消费已验证的 provider 绑定；没有声明身份的
    # 合成字符串操作码仅在本处一次性结算为结构化操作，后端不再比较符号文本。
    micro call_operation(self, symbol: utf8, declaration: i32) -> ProviderOperation {
        if declaration >= 0 {
            return self.call_provider_operation(declaration)
        }
        if symbol == "__builtin.raise" {
            return BuiltinRaise
        }
        if symbol == "__builtin.length" {
            return ArrayLength
        }
        if symbol == "__builtin.is_empty" {
            return BuiltinIsEmpty
        }
        if symbol == "__builtin.array_push" {
            return BuiltinArrayPush
        }
        if symbol == "__flags.contains" {
            return FlagsContains
        }
        if symbol == "__flags.intersects" {
            return FlagsIntersects
        }
        if symbol == "__flags.insert" {
            return FlagsInsert
        }
        if symbol == "__flags.remove" {
            return FlagsRemove
        }
        if symbol == "__flags.is_empty" {
            return FlagsIsEmpty
        }
        if symbol == "__flags.bits" {
            return FlagsBits
        }
        if symbol == "__flags.from_bits" {
            return FlagsFromBits
        }
        if symbol == "__flags.member" {
            return FlagsMember
        }
        return NoProvider
    }

    # 调用声明绑定的目标操作：仅当该声明是已登记提供者的 host_contract 且提供者
    # 携带已验证的 x86_64_operator 目标时返回结构化操作；普通函数恒为 NoProvider。
    micro call_provider_operation(self, declaration: i32) -> ProviderOperation {
        if declaration < 0 {
            return NoProvider
        }
        match self.provider_resolution(declaration) {
            case Selected { binding }:
                let provider_index: i32 = self.provider_selected_implementation(binding)
                if provider_index < 0 || (provider_index as usize) >= self._symbols.length() {
                    return NoProvider
                }
                let provider_symbol: ValkyrieFunctionSymbol = self._symbols⁅provider_index as usize⁆
                if provider_symbol.module_index >= self._modules.length() {
                    return NoProvider
                }
                let provider_module: ValkyrieModule = self._modules⁅provider_symbol.module_index⁆
                if provider_symbol.function_index >= provider_module.functions.length() {
                    return NoProvider
                }
                let provider_decl: ValkyrieFunction = provider_module.functions⁅provider_symbol.function_index⁆
                let mut ai: usize = 0
                while ai < provider_decl.attributes.length() {
                    let attr: ValkyrieAttribute = provider_decl.attributes⁅ai⁆
                    if attr.name == "x86_64_operator" && attr.arguments.length() > 0 {
                        return x64_provider_operation(attr.arguments⁅0⁆)
                    }
                    ai = ai + 1
                }
                return NoProvider
            case Ambiguous { candidates }:
                # 两个以上不同实现同时适用：决议已落全部冲突来源，此处不选任一实现；
                # 歧义诊断由呈现层依 candidates 渲染，不并入 NoCandidate 静默路径。
                return NoProvider
            case NoCandidate:
                return NoProvider
        }
    }

    micro lower_hir_expr_kind(self, module_index: usize, module: ValkyrieModule, expr_id: i32, expr: ValkyrieExpression, annotation: ValkyrieModuleAnnotation) -> HirExprKind {
        match expr.kind {
            case IntegerLiteral { value }:
                return hir_expr_integer(value)
            case FloatLiteral { value }:
                return hir_expr_float(value)
            case StringLiteral { value, quote, quote_prefix, template }:
                let mut final_type: utf8 = ""
                let expression_count: i32 = annotation.expr_types.length() as i32
                if expr_id >= 0 && expr_id < expression_count {
                    final_type = valkyrie_trim_type_text(annotation.expr_types⁅expr_id as usize⁆)
                }
                if self.type_is_char_identity(final_type) {
                    return hir_expr_char(value)
                }
                return hir_expr_string(value)
            case BoolLiteral { value }:
                return hir_expr_bool(value)
            case UnitLiteral:
                return hir_expr_unit()
            case NullLiteral:
                return hir_expr_null()
            case Name { path }:
                if expr_id >= 0 && expr_id < annotation.variant_types.length() as i32 && annotation.variant_types⁅expr_id as usize⁆.length() > 0 {
                    return hir_expr_enum_variant(annotation.variant_types⁅expr_id as usize⁆, annotation.variant_names⁅expr_id as usize⁆)
                }
                if expr_id >= 0 && expr_id < annotation.call_symbols.length() as i32 && annotation.call_symbols⁅expr_id as usize⁆.length() > 0 {
                    let name_declaration: i32 = annotation.call_declarations⁅expr_id as usize⁆
                    let name_provider: ProviderOperation = self.call_operation(annotation.call_symbols⁅expr_id as usize⁆, name_declaration)
                    return hir_expr_call([], name_declaration, name_provider)
                }
                return hir_expr_name(path)
            case LocaleRef { key, arguments }:
                return hir_expr_call(arguments, -1, LocaleResolve)
            case Unary { op, operand }:
                return hir_expr_unary(op, operand)
            case Binary { op, left, right }:
                # 已选中运算符成员声明的中缀糖落成普通成员调用节点：与显式 `a.\`-\`(a)`
                # 共用同一声明身份与接收者先行的实参求值顺序（01 §4.17）。
                # 未选中声明的内建语义（数值、比较、拼接等）才保留语法二元节点。
                if expr_id >= 0 && expr_id < annotation.call_symbols.length() as i32 && annotation.call_symbols⁅expr_id as usize⁆.length() > 0 {
                    let operator_arguments: [i32] = [left, right]
                    let operator_declaration: i32 = annotation.call_declarations⁅expr_id as usize⁆
                    let operator_provider: ProviderOperation = self.call_operation(annotation.call_symbols⁅expr_id as usize⁆, operator_declaration)
                    return hir_expr_call(operator_arguments, operator_declaration, operator_provider)
                }
                return hir_expr_binary(op, left, right)
            case Call { callee, arguments }:
                let mut symbol_text: utf8 = ""
                let mut call_declaration: i32 = -1
                if expr_id >= 0 && expr_id < annotation.call_symbols.length() as i32 {
                    symbol_text = annotation.call_symbols⁅expr_id as usize⁆
                    call_declaration = annotation.call_declarations⁅expr_id as usize⁆
                }
                let callee_text: utf8 = valkyrie_expr_path_text(module, callee)
                if symbol_text.length() == 0 && expr_id >= 0 && expr_id < annotation.variant_types.length() as i32 {
                    let variant_type: utf8 = annotation.variant_types⁅expr_id as usize⁆
                    if variant_type.length() > 0 {
                        let variant_name: utf8 = annotation.variant_names⁅expr_id as usize⁆
                        let fields: [ValkyrieField] = self.unite_variant_fields(variant_type, variant_name)
                        let mut field_names: ArrayList<utf8> = ArrayList::new(fields.length())
                        let mut field_index: usize = 0
                        while field_index < fields.length() {
                            field_names.push(fields⁅field_index⁆.name)
                            field_index = field_index + 1
                        }
                        return hir_expr_variant_construct(variant_type, variant_name, field_names.to_array(), arguments)
                    }
                }
                let mut full_arguments: [i32] = arguments
                if expr_id >= 0 && expr_id < annotation.method_receivers.length() as i32 {
                    let receiver: i32 = annotation.method_receivers⁅expr_id as usize⁆
                    if receiver >= 0 {
                        let mut combined: ArrayList<i32> = ArrayList::new(arguments.length() + 1)
                        combined.push(receiver)
                        let mut argument_index: usize = 0
                        while argument_index < arguments.length() {
                            combined.push(arguments⁅argument_index⁆)
                            argument_index = argument_index + 1
                        }
                        full_arguments = combined.to_array()
                    }
                }
                # 数值类型转换语法 `i64(x)` 与数值透明别名 `Count(x)` 在 HIR 落成显式 Cast，而非空符号调用。
                if symbol_text.length() == 0 && full_arguments.length() == 1 && self.type_is_numeric_identity(callee_text) {
                    let cast_target: utf8 = self.resolve_transparent_alias(callee_text)
                    return hir_expr_cast(full_arguments⁅0⁆, cast_target)
                }
                # 合成操作码在 HIR 边界脱离文本前缀，携带净操作数与结构化操作。
                let call_provider: ProviderOperation = self.call_operation(symbol_text, call_declaration)
                return hir_expr_call(full_arguments, call_declaration, call_provider)
            case Field { object, field }:
                if expr_id >= 0 && expr_id < annotation.variant_types.length() as i32 && annotation.variant_types⁅expr_id as usize⁆.length() > 0 {
                    return hir_expr_enum_variant(annotation.variant_types⁅expr_id as usize⁆, annotation.variant_names⁅expr_id as usize⁆)
                }
                # 属性式零参方法调用：与显式 `obj.method()` 汇合到同一方法调用形态。
                if expr_id >= 0 && expr_id < annotation.call_symbols.length() as i32 && annotation.call_symbols⁅expr_id as usize⁆.length() > 0 {
                    let receiver_arguments: [i32] = [object]
                    let field_declaration: i32 = annotation.call_declarations⁅expr_id as usize⁆
                    let field_provider: ProviderOperation = self.call_operation(annotation.call_symbols⁅expr_id as usize⁆, field_declaration)
                    return hir_expr_call(receiver_arguments, field_declaration, field_provider)
                }
                return hir_expr_field(object, field)
            case Deref { value, mutable }:
                return hir_expr_deref(value, mutable)
            case Index { object, index, cardinal }:
                if expr_id >= 0 && expr_id < annotation.call_symbols.length() as i32 && annotation.call_symbols⁅expr_id as usize⁆.length() > 0 {
                    let args: [i32] = [object, index]
                    let index_declaration: i32 = annotation.call_declarations⁅expr_id as usize⁆
                    let index_provider: ProviderOperation = self.call_operation(annotation.call_symbols⁅expr_id as usize⁆, index_declaration)
                    return hir_expr_call(args, index_declaration, index_provider)
                }
                return hir_expr_index(object, index, cardinal)
            case Cast { value, ty }:
                return hir_expr_cast(value, ty)
            case StructLiteral { type_name, field_names, field_values }:
                if expr_id >= 0 && expr_id < annotation.variant_types.length() as i32 && annotation.variant_types⁅expr_id as usize⁆.length() > 0 {
                    let variant_type: utf8 = annotation.variant_types⁅expr_id as usize⁆
                    let variant_name: utf8 = annotation.variant_names⁅expr_id as usize⁆
                    let declared_fields: [ValkyrieField] = self.unite_variant_fields(variant_type, variant_name)
                    let mut ordered_names: ArrayList<utf8> = ArrayList::new(declared_fields.length())
                    let mut ordered_values: ArrayList<i32> = ArrayList::new(declared_fields.length())
                    let mut declared_index: usize = 0
                    while declared_index < declared_fields.length() {
                        let declared_name: utf8 = declared_fields⁅declared_index⁆.name
                        let mut found_value: i32 = -1
                        let mut source_index: usize = 0
                        while source_index < field_names.length() {
                            if field_names⁅source_index⁆ == declared_name {
                                found_value = field_values⁅source_index⁆
                            }
                            source_index = source_index + 1
                        }
                        if found_value >= 0 {
                            ordered_names.push(declared_name)
                            ordered_values.push(found_value)
                        }
                        declared_index = declared_index + 1
                    }
                    return hir_expr_variant_construct(variant_type, variant_name, ordered_names.to_array(), ordered_values.to_array())
                }
                return hir_expr_struct_literal(type_name, field_names, field_values)
            case ArrayLiteral { elements }:
                return hir_expr_array_literal(elements)
            case TupleLiteral { elements }:
                return hir_expr_tuple_literal(elements)
            case Lambda { function_index }:
                let function_count: i32 = module.functions.length() as i32
                if function_index >= 0 && function_index < function_count {
                    let symbol_entry: i32 = self.find_symbol_by_origin(module_index, function_index as usize)
                    if symbol_entry >= 0 {
                        return hir_expr_lambda(self._symbols⁅symbol_entry as usize⁆.symbol)
                    }
                    return hir_expr_lambda(module.functions⁅function_index as usize⁆.name.name)
                }
                return hir_expr_lambda("")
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
                let mut resolved_ty: utf8 = valkyrie_type_canonical(valkyrie_trim_type_text(ty))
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
            case LoopIn { name, iterable, body }:
                return hir_stmt_loop_in(name, iterable, body)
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
