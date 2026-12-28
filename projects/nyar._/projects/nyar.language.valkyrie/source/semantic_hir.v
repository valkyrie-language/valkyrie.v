namespace nyar.language.valkyrie;

using nyar.language.valkyrie;
using nyar.analysis.integer.{nonnegative_integer};

using std.data.text.valkyrie;
using std.collection::{ArrayList, ArrayStorage, HashMap};
using std.io;
using std.types.{Result, Fine, Fail, Option, Some, None};
using nyar.language.valkyrie.hir;
using nyar.language.valkyrie.type_table;

imply ValkyrieAnalyzer {
    # ── HIR 构造 ──────────────────────────────────────────────

    micro hir_declaration_id_in_module(self, module_index: usize, name: utf8) -> Result<TypeDeclId, utf8> {
        let key: utf8 = valkyrie_normalize_separators(self.module_namespace(module_index)) ++ "." ++ name
        let slot: i64 = self.declaration_slot(name, module_index)
        if slot >= 0 {
            return Fine(TypeDeclId { value: slot as u32 })
        }
        return Fail("模块声明未绑定：{key}")
    }

    micro optional_collapses(self, child: TypeId) -> bool {
        match self._hir_types.records⁅child.value as usize⁆.kind {
            case Optional: return true
            else: return self._hir_types.null_values.contains(type_model(self._hir_types, child))
        }
    }

    micro hir_type_id(mut self, ty: utf8) -> TypeId {
        return self.bind_type_syntax(ty, self._current_module, self._substitution)
    }

    micro bind_type_syntax(mut self, ty: utf8, scope: usize, substitution: Option<ValkyrieInstanceBindings>) -> TypeId {
        if !self._body_costs.active { return self.bind_type_syntax_inner(ty, scope, substitution) }
        let started: i64 = self._body_costs.start()
        let value: TypeId = self.bind_type_syntax_inner(ty, scope, substitution)
        let elapsed: i64 = self._body_costs.finish(started)
        self._body_costs.binding = self._body_costs.binding + elapsed
        return value
    }

    micro bind_standard_array(mut self, scope: usize) -> Option<TypeDeclId> {
        let slot: i64 = self.standard_declaration_slot("std.collection.Array", scope)
        if slot < 0 { return None }
        let declaration: TypeDeclId = TypeDeclId { value: slot as u32 }
        if !type_table_is_array_declaration(self._hir_types, declaration) {
            self._hir_types.array_declarations.push(declaration)
        }
        return Some(declaration)
    }

    micro array_from_element(mut self, child: TypeId, scope: usize, display: utf8) -> TypeId {
        let mut kind: TypeKind = ArraySyntax
        let mut declaration: u32 = 0
        match self.bind_standard_array(scope) {
            case Some(bound):
                kind = Nominal
                declaration = bound.value
            case None: ()
        }
        let children: [u32] = [child.value]
        let record: TypeRecord = TypeRecord {
            kind: kind, child_ids: children, writable_params: [], tuple_labels: [], mutable: false,
            parameter_index: 0, binder_kind: self._hir_binder_kind, binder_id: self._hir_binder_id,
            unknown_token: 0, declaration: TypeDeclId { value: declaration }, display: display
        }
        return type_table_intern(self._hir_types, record)
    }

    micro bind_type_syntax_inner(mut self, ty: utf8, scope: usize, substitution: Option<ValkyrieInstanceBindings>) -> TypeId {
        # A concrete substitution is not a source spelling cache entry.
        match substitution {
            case Some(bound):
                let name: utf8 = valkyrie_trim_type_text(ty)
                let slot: i32 = valkan_string_list_index(bound.parameters, valkyrie_normalize_separators(name))
                if slot >= 0 { return bound.arguments⁅slot as usize⁆ }
                if valkyrie_type_is_self(name) && bound.receiver.is_some() { return bound.receiver.unwrap() }
                if bound.projection_owner.is_some() && valkyrie_type_base(name) == name {
                    match self.bind_associated_path(name, bound) {
                        case Some(id): return id
                        case None: ()
                    }
                }
            case None: ()
        }
        # The text index is local to one binding context and one type table.
        if substitution.is_none() && (self._hir_type_text_module != scope
            || self._hir_type_text_binder_id != self._hir_binder_id
            || !type_binder_kind_equal(self._hir_type_text_binder_kind, self._hir_binder_kind)
            || self._hir_type_text_owner != self._current_owner_type) {
            self._hir_type_text_ids = ValkyrieNameTable::new(0)
            self._hir_type_text_module = scope
            self._hir_type_text_binder_kind = self._hir_binder_kind
            self._hir_type_text_binder_id = self._hir_binder_id
            self._hir_type_text_owner = self._current_owner_type
        }
        let raw_cached_id: i64 = if substitution.is_none() && ty.byte_length() > 0 { self._hir_type_text_ids.lookup(ty) } else { -1 }
        if raw_cached_id >= 0 {
            return TypeId { value: raw_cached_id as u32 }
        }
        let mut trimmed: utf8 = valkyrie_type_canonical(valkyrie_trim_type_text(ty))
        # Explicit environments are complete, even when they bind no names.
        let local: bool = substitution.is_none() && scope == self._current_module
        if local && valkyrie_type_is_self(trimmed) && self._current_owner_type.length() > 0 {
            trimmed = valkyrie_type_canonical(self._current_owner_type)
        }
        # Alias arguments belong to the use site, while every unbound name on
        # the right belongs to the definition. Never substitute through display.
        if (!local || !valkan_string_list_contains(self._hir_type_parameters, trimmed))
            && self._aliases.definitions.length() > 0 && valkyrie_node_is_nominal(valkyrie_type_node(trimmed)) {
            let alias: i64 = self.alias_slot(trimmed, scope)
            if alias >= 0 {
                let def: AliasDefinition = self._aliases.definitions⁅alias as usize⁆
                let parts: [utf8] = valkyrie_type_arguments(trimmed)
                if parts.length() != def.declaration.type_parameters.length() { return type_table_error(self._hir_types, trimmed) }
                let mut arguments: ArrayList<TypeId> = ArrayList::new(parts.length())
                let mut i: usize = 0
                while i < parts.length() {
                    arguments.push(self.bind_type_syntax(parts⁅i⁆, scope, substitution))
                    i = i + 1
                }
                let env: ValkyrieInstanceBindings = ValkyrieInstanceBindings {
                    parameters: def.declaration.type_parameters, arguments: arguments.to_array(), projection_owner: None, receiver: None
                }
                return self.bind_type_syntax(def.declaration.fields⁅0⁆.ty, def.module_index, Some(env))
            }
        }
        let cached_id: i64 = if substitution.is_none() && trimmed.byte_length() > 0 { self._hir_type_text_ids.lookup(trimmed) } else { -1 }
        if cached_id >= 0 {
            if ty.byte_length() > 0 {
                self._hir_type_text_ids = self._hir_type_text_ids.insert(ty, cached_id)
            }
            return TypeId { value: cached_id as u32 }
        }
        let node: ValkyrieTypeNode = valkyrie_type_node(trimmed)
        let mut kind: TypeKind = Unknown
        let mut children: ArrayList<u32> = ArrayList::new(4)
        let mut tuple_labels: ArrayList<u32> = ArrayList::new(0)
        let mut writable: [u32] = []
        let mut declaration_value: u32 = 0
        let mut parameter_index: u32 = 0
        let mut mutable_flag: bool = false
        if trimmed.length() == 0 {
            kind = Unit
        }
        else if valkyrie_node_is_array(node) {
            let element: TypeId = self.bind_type_syntax(node.inner, scope, substitution)
            let array: TypeId = self.array_from_element(element, scope, trimmed)
            if substitution.is_none() { self._hir_type_text_ids = self._hir_type_text_ids.insert(ty, array.value as i64) }
            return array
        }
        else if valkyrie_node_is_reference(node) {
            kind = Reference
            mutable_flag = node.mutable
            let child: TypeId = self.bind_type_syntax(node.inner, scope, substitution)
            children.push(child.value)
        }
        else if valkyrie_node_is_pointer(node) {
            kind = Pointer
            mutable_flag = node.mutable
            let child: TypeId = self.bind_type_syntax(node.inner, scope, substitution)
            children.push(child.value)
        }
        else if valkyrie_node_is_optional(node) {
            kind = Optional
            let child: TypeId = self.bind_type_syntax(node.inner, scope, substitution)
            if self.optional_collapses(child) { return child }
            children.push(child.value)
        }
        else if valkyrie_node_is_function(node) {
            kind = Function
            let mut positions: ArrayList<u32> = ArrayList::new(0)
            let mut parameter_index_usize: usize = 0
            while parameter_index_usize < node.parameters.length() {
                let part: utf8 = node.parameters⁅parameter_index_usize⁆
                let inner: utf8 = valkyrie_strip_mut_prefix(part)
                if inner != part { positions.push(parameter_index_usize as u32) }
                let child: TypeId = self.bind_type_syntax(inner, scope, substitution)
                children.push(child.value)
                parameter_index_usize = parameter_index_usize + 1
            }
            writable = positions.to_array()
            let return_child: TypeId = self.bind_type_syntax(node.return_type, scope, substitution)
            children.push(return_child.value)
        }
        else if valkyrie_node_is_tuple(node) {
            kind = Tuple
            let mut part_index: usize = 0
            while part_index < node.parameters.length() {
                let part: utf8 = node.parameters⁅part_index⁆
                let label: utf8 = valkyrie_type_element_label(part)
                tuple_labels.push(type_table_intern_tuple_label(self._hir_types, label))
                let child: TypeId = self.bind_type_syntax(valkyrie_type_element_type(part), scope, substitution)
                children.push(child.value)
                part_index = part_index + 1
            }
        }
        else {
            let base_name: utf8 = valkyrie_type_base(trimmed)
            let generic_args: [utf8] = valkyrie_type_arguments(trimmed)
            let param_slot: i32 = if local { valkan_string_list_index(self._hir_type_parameters, base_name) } else { -1 }
            let slot: i64 = self.declaration_slot(base_name, scope)
            if param_slot >= 0 {
                kind = Parameter
                parameter_index = param_slot as u32
            }
            else if slot >= 0 {
                kind = Nominal
                declaration_value = slot as u32
                let mut arg_index: usize = 0
                while arg_index < generic_args.length() {
                    let child: TypeId = self.bind_type_syntax(generic_args⁅arg_index⁆, scope, substitution)
                    children.push(child.value)
                    arg_index = arg_index + 1
                }
            }
            else { kind = Error }
        }
        let declaration: TypeDeclId = TypeDeclId { value: declaration_value }
        let record: TypeRecord = TypeRecord {
            kind: kind,
            child_ids: children.to_array(),
            writable_params: writable, tuple_labels: tuple_labels.to_array(),
            mutable: mutable_flag,
            parameter_index: parameter_index,
            binder_kind: self._hir_binder_kind,
            binder_id: self._hir_binder_id,
            unknown_token: 0,
            declaration: declaration,
            display: trimmed
        }
        let interned: TypeId = type_table_intern(self._hir_types, record)
        if substitution.is_some() { return interned }
        if trimmed.byte_length() > 0 {
            self._hir_type_text_ids = self._hir_type_text_ids.insert(trimmed, interned.value as i64)
        }
        if ty.byte_length() > 0 && ty != trimmed {
            self._hir_type_text_ids = self._hir_type_text_ids.insert(ty, interned.value as i64)
        }
        return interned
    }

    micro hir_missing_type_id(mut self, display: utf8) -> TypeId {
        return type_table_error(self._hir_types, display)
    }

    micro import_instance_bindings(mut self, mut mapping: TypeRemap, bound: ValkyrieInstanceBindings) -> Option<ValkyrieInstanceBindings> {
        let mut arguments: ArrayList<TypeId> = ArrayList::new(bound.arguments.length())
        let mut i: usize = 0
        while i < bound.arguments.length() {
            match mapping.transfer(bound.arguments⁅i⁆) {
                case Some(local): arguments.push(local)
                case None: return None
            }
            i = i + 1
        }
        let mut receiver: Option<TypeId> = None
        match bound.receiver {
            case Some(id):
                receiver = mapping.transfer(id)
                if receiver.is_none() { return None }
            case None: ()
        }
        self._hir_types = mapping.destination
        return Some(ValkyrieInstanceBindings { parameters: bound.parameters, arguments: arguments.to_array(), projection_owner: None, receiver: receiver })
    }

    micro build_hir_modules(mut self) -> [HirModule] {
        let source: TypeTable = self._hir_types
        let mut instance_slots: usize = 0
        let mut instance_types: usize = 0
        let mut result: ArrayList<HirModule> = ArrayList::new(self._modules.length())
        let mut module_index: usize = 0
        while module_index < self._modules.length() && !self._failed {
            self.select_source_body(module_index)
            self._hir_types = type_table_for_module(source)
            let mut mapping: TypeRemap = TypeRemap::new(source, self._hir_types)
            result.push(self.build_hir_fragment(module_index, self._annotations⁅module_index⁆, mapping))
            module_index = module_index + 1
        }
        let mut index: usize = 0
        while index < self._instance_bodies.checked.length() && !self._failed {
            let body: CheckedInstanceBody = self._instance_bodies.checked⁅index⁆
            let record: ValkyrieSpecializationRecord = self._instances.records⁅body.instance.index⁆
            let symbol: ValkyrieFunctionSymbol = self._symbols⁅record.key.declaration.index⁆
            self._hir_types = type_table_for_module(source)
            let mut mapping: TypeRemap = TypeRemap::new(source, self._hir_types)
            self._body = body.syntax
            self._substitution = self.import_instance_bindings(mapping, self.body_bindings(body.instance))
            if self._substitution.is_none() {
                let decl: ValkyrieFunction = self._modules⁅symbol.module_index⁆.functions⁅symbol.function_index⁆
                self.fail_at_with_arguments(Hir, "valkyrie.hir.invalid_instance_type", "", [], symbol.module_index, decl.span)
                break
            }
            result.push(self.build_hir_fragment(symbol.module_index, body.facts, mapping))
            if self._stage_log {
                instance_slots = instance_slots + mapping.slot_count()
                instance_types = instance_types + self._hir_types.records.length()
            }
            index = index + 1
        }
        if self._stage_log {
            valkyrie_stage_trace("valkyrie.stage instance_hir fragments={index} remap_entries={instance_slots} local_types={instance_types}")
        }
        self._substitution = None
        self._hir_types = source
        self._hir_type_text_ids = ValkyrieNameTable::new(0)
        return result.to_array()
    }

    micro lower_checked_type(mut self, ty: ValkyrieCheckedType, mut mapping: TypeRemap) -> TypeId {
        match ty.identity {
            case Some(id): return self.transfer_checked_id(id, mapping)
            case None: return self.hir_type_id(ty.syntax)
        }
    }

    micro transfer_checked_id(mut self, id: TypeId, mut mapping: TypeRemap) -> TypeId {
        mapping.destination = self._hir_types
        match mapping.transfer(id) {
            case Some(local):
                self._hir_types = mapping.destination
                return local
            case None:
                self.fail_at_with_arguments(Hir, "valkyrie.hir.invalid_instance_type", "", [], self._current_module, ValkyrieSpan { start: 0, stop: 0 })
                return self.hir_missing_type_id("invalid-instance-type")
        }
    }

    micro build_hir_fragment(mut self, module_index: usize, annotation: ValkyrieModuleAnnotation, mut mapping: TypeRemap) -> HirModule {
        self._current_module = module_index
        self._hir_type_text_ids = ValkyrieNameTable::new(0)
        self._hir_type_parameters = []
        self._hir_binder_kind = TypeDeclaration
        self._hir_binder_id = 0
        self._current_owner_type = ""
        let source: ValkyrieModule = self._modules⁅module_index⁆
        let mut lowered: HirModule = empty_hir_module(self._units⁅module_index⁆.package_name, source.path, module_index)
        lowered.namespace_name = self.module_namespace(module_index)
        if self._substitution.is_none() {
            lowered = self.lower_file_declarations(module_index, source, annotation, lowered)
            if self._failed { return lowered }
        }
        return self.lower_body_fragment(module_index, self._body, annotation, mapping, lowered)
    }

    micro lower_file_declarations(mut self, module_index: usize, module: ValkyrieModule, annotation: ValkyrieModuleAnnotation, initial: HirModule) -> HirModule {
        let mut lowered: HirModule = initial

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
            let declaration: TypeDeclId = self.hir_declaration_id_in_module(module_index, item.name.name).unwrap()
            self._hir_binder_kind = TypeDeclaration
            self._hir_binder_id = declaration.value
            self._hir_type_parameters = item.type_parameters
            let mut fields: ArrayList<HirField> = ArrayList::new(item.fields.length())
            let mut field_index: usize = 0
            while field_index < item.fields.length() {
                let field: ValkyrieField = item.fields⁅field_index⁆
                fields.push(HirField {
                    name: field.name,
                    ty: self.hir_type_id(field.ty),
                    is_mutable: field.is_mutable
                })
                field_index = field_index + 1
            }
            self._hir_type_parameters = []
            self._hir_binder_kind = TypeDeclaration
            self._hir_binder_id = 0
            structures.push(HirStruct {
                declaration: declaration,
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
            let declaration: TypeDeclId = self.hir_declaration_id_in_module(module_index, item.name.name).unwrap()
            self._hir_binder_kind = TypeDeclaration
            self._hir_binder_id = declaration.value
            self._hir_type_parameters = item.type_parameters
            let mut variants: ArrayList<HirVariant> = ArrayList::new(item.variants.length())
            let mut variant_index: usize = 0
            while variant_index < item.variants.length() {
                let variant: ValkyrieVariant = item.variants⁅variant_index⁆
                let mut fields: ArrayList<HirField> = ArrayList::new(variant.fields.length())
                let mut field_index: usize = 0
                while field_index < variant.fields.length() {
                    let field: ValkyrieField = variant.fields⁅field_index⁆
                    fields.push(HirField {
                        name: field.name,
                        ty: self.hir_type_id(field.ty),
                        is_mutable: field.is_mutable
                    })
                    field_index = field_index + 1
                }
                variants.push(HirVariant { name: variant.name, fields: fields.to_array() })
                variant_index = variant_index + 1
            }
            self._hir_type_parameters = []
            self._hir_binder_kind = TypeDeclaration
            self._hir_binder_id = 0
            unites.push(HirUnite {
                declaration: declaration,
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
                declaration: self.hir_declaration_id_in_module(module_index, item.name.name).unwrap(),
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
            if flag_index >= annotation.flags.length() || annotation.flags⁅flag_index⁆.members.length() != item.members.length() {
                self.fail_at_with_arguments(Typecheck, "valkyrie.typecheck.flags_facts_missing", "", [
                    DiagnosticArgument { name: "flags", value: item.name.name }
                ], module_index, item.span)
                return lowered
            }
            flags.push(HirFlags {
                declaration: self.hir_declaration_id_in_module(module_index, item.name.name).unwrap(),
                name: item.name.name,
                namespace_name: item.namespace_path,
                members: annotation.flags⁅flag_index⁆.members
            })
            flag_index = flag_index + 1
        }
        lowered.flags = flags.to_array()
        return lowered
    }

    micro lower_body_fragment(mut self, module_index: usize, module: ValkyrieBodySyntax, annotation: ValkyrieModuleAnnotation,
        mut mapping: TypeRemap, initial: HirModule) -> HirModule {
        let mut lowered: HirModule = initial
        let mut match_patterns: ArrayStorage<HirMatchPattern> = ArrayStorage::with_capacity(module.patterns.length())
        let mut pattern_index: usize = 0
        while pattern_index < module.patterns.length() {
            let pattern: ValkyriePattern = module.patterns⁅pattern_index⁆
            let mut variant_test: Option<HirVariantPattern> = None
            let mut bindings: ArrayList<HirPatternBinding> = ArrayList::new(pattern.bindings.length())
            match annotation.pattern_variants⁅pattern_index⁆ {
                case Some(bound):
                    variant_test = Some(HirVariantPattern {
                        variant: bound.variant, condition_type: self.transfer_checked_id(bound.condition_type, mapping)
                    })
                    let mut i: usize = 0
                    while i < bound.bindings.length() {
                        let binding: HirPatternBinding = bound.bindings⁅i⁆
                        bindings.push(HirPatternBinding {
                            local: binding.local, field: binding.field, ty: self.transfer_checked_id(binding.ty, mapping)
                        })
                        i = i + 1
                    }
                case None: ()
            }
            let mut literal: Option<HirPatternValue> = None
            if pattern_index < annotation.pattern_literals.length() {
                literal = annotation.pattern_literals⁅pattern_index⁆
            }
            let pattern_name: utf8 = match pattern.kind {
                case Literal: ""
                else: pattern.text
            }
            match_patterns.initialize(HirMatchPattern {
                kind: pattern.kind,
                text: pattern_name,
                literal: literal,
                variant: variant_test,
                bindings: bindings.to_array()
            })
            pattern_index = pattern_index + 1
        }
        lowered.match_patterns = match_patterns.finalize()

        let mut match_arms: ArrayStorage<HirMatchArm> = ArrayStorage::with_capacity(module.match_arms.length())
        let mut match_arm_index: usize = 0
        while match_arm_index < module.match_arms.length() {
            let arm: ValkyrieMatchArm = module.match_arms⁅match_arm_index⁆
            match_arms.initialize(HirMatchArm {
                pattern: arm.pattern,
                guard: arm.guard,
                body: arm.body
            })
            match_arm_index = match_arm_index + 1
        }
        lowered.match_arms = match_arms.finalize()

        # 表达式按 AST 索引同序逐项转换，保持操作数索引一致。
        # Each syntax slot maps to one result slot. Publish the initialized storage directly.
        let mut expressions: ArrayStorage<HirExpr> = ArrayStorage::with_capacity(module.expressions.length())
        let mut expr_index: usize = 0
        while expr_index < module.expressions.length() {
            let expr: ValkyrieExpression = module.expressions⁅expr_index⁆
            let expr_ty: TypeId = if expr_index < annotation.expr_types.length() &&
                (annotation.expr_types⁅expr_index⁆.identity.is_some() || annotation.expr_types⁅expr_index⁆.syntax.length() > 0) {
                self.lower_checked_type(annotation.expr_types⁅expr_index⁆, mapping)
            }
            else { self.hir_missing_type_id("missing-expression-type") }
            let kind: HirExprKind = self.lower_hir_expr_kind(module_index, module, expr_index as i32, expr, annotation, mapping)
            expressions.initialize(HirExpr {
                kind: kind,
                ty: expr_ty,
                span: expr.span
            })
            expr_index = expr_index + 1
        }
        lowered.expressions = expressions.finalize()

        let mut statements: ArrayStorage<HirStatement> = ArrayStorage::with_capacity(module.statements.length())
        let mut stmt_index: usize = 0
        while stmt_index < module.statements.length() {
            let stmt: ValkyrieStatement = module.statements⁅stmt_index⁆
            let kind: HirStmtKind = self.lower_hir_stmt_kind(stmt_index, stmt, annotation, mapping)
            statements.initialize(HirStatement { kind: kind, span: stmt.span })
            stmt_index = stmt_index + 1
        }
        lowered.statements = statements.finalize()

        let mut blocks: ArrayStorage<HirBlock> = ArrayStorage::with_capacity(module.blocks.length())
        let mut block_index: usize = 0
        while block_index < module.blocks.length() {
            let block: ValkyrieBlock = module.blocks⁅block_index⁆
            blocks.initialize(HirBlock {
                statements: block.statements,
                has_tail: block.has_tail,
                tail: block.tail,
                span: block.span
            })
            block_index = block_index + 1
        }
        lowered.blocks = blocks.finalize()

        let mut functions: ArrayList<HirFunction> = ArrayList::new(module.functions.length())
        let mut function_index: usize = 0
        while function_index < module.functions.length() {
            let function_decl: ValkyrieFunction = module.functions⁅function_index⁆
            let symbol_entry: i32 = module.symbols⁅function_index⁆
            # 泛型模板只用于特化，不直接发射：未替换的类型形参上无法确定 trait 方法实现。
            if self._substitution.is_none() && (function_decl.type_parameters.length() > 0 || self.trait_member_template(module_index, function_index)
                || self.owner_has_unresolved_type_params(function_decl.owner_type)) {
                function_index = function_index + 1
                continue
            }
            if symbol_entry < 0 {
                self.fail_at_with_arguments(Hir, "valkyrie.hir.function_declaration_missing", "", [], module_index, function_decl.span)
                return lowered
            }
            let declaration: DeclarationId = DeclarationId { index: symbol_entry as usize }
            let source: Option<CallableSource> = self._symbols⁅declaration.index⁆.implementation
            if source.is_none() {
                function_index = function_index + 1
                continue
            }
            let implementation: CallableSource = source.unwrap()
            if !self._demand.includes(declaration) {
                function_index = function_index + 1
                continue
            }
            let symbol_name: utf8 = self._symbols⁅declaration.index⁆.symbol
            self._current_owner_type = function_decl.owner_type
            self._hir_type_parameters = function_decl.type_parameters
            self._hir_binder_kind = FunctionDeclaration
            self._hir_binder_id = declaration.index as u32
            let mut params: ArrayList<HirParam> = ArrayList::new(function_decl.parameters.length())
            let mut param_index: usize = 0
            while param_index < function_decl.parameters.length() {
                let param: ValkyrieParameter = function_decl.parameters⁅param_index⁆
                let mut p_ty: utf8 = valkyrie_type_canonical(valkyrie_trim_type_text(param.ty))
                if param.is_self && p_ty.length() == 0 {
                    p_ty = valkyrie_type_canonical(function_decl.owner_type)
                }
                params.push(HirParam {
                    local: LocalId { owner: declaration, index: param_index },
                    ty: self.hir_type_id(p_ty),
                    is_mutable: param.is_mutable,
                    is_self: param.is_self
                })
                param_index = param_index + 1
            }
            let return_type: TypeId = if function_decl.is_lambda && function_index < annotation.closure_returns.length() {
                self.lower_checked_type(annotation.closure_returns⁅function_index⁆, mapping)
            } else { self.hir_type_id(function_decl.return_type) }
            self._hir_type_parameters = []
            self._hir_binder_kind = TypeDeclaration
            self._hir_binder_id = 0
            let mut attr_index: usize = 0
            let mut export_case: utf8 = ""
            while attr_index < function_decl.attributes.length() {
                let attr: ValkyrieAttribute = function_decl.attributes⁅attr_index⁆
                if attr.name == "export" && attr.arguments.length() > 0 {
                    export_case = attribute_string(self._modules⁅module_index⁆, attr.arguments⁅0⁆)
                    if attr.arguments.length() != 1 || export_case.length() == 0 || (attr.arguments⁅0⁆.label != "case" && attr.arguments⁅0⁆.label != "") {
                        self.fail_at_with_arguments(Hir, "valkyrie.hir.invalid_export", "", [], module_index, attr.span)
                        return lowered
                    }
                }
                attr_index = attr_index + 1
            }
            let mut body: Option<i32> = None
            let mut local_count: usize = function_decl.parameters.length()
            let mut captures: [HirCapture] = []
            if implementation.has_body() {
                match annotation.locals.functions⁅function_index⁆ {
                    case Some(frame):
                        body = Some(function_decl.body_block)
                        local_count = frame.next
                        captures = self.hir_captures(frame, mapping)
                    case None:
                        # An anonymous body in an uninstantiated template has no binding frame.
                        if function_decl.is_lambda {
                            function_index = function_index + 1
                            continue
                        }
                        self.fail_at_with_arguments(Hir, "valkyrie.hir.local_frame_missing", "", [], module_index, function_decl.span)
                        return lowered
                }
            }
            functions.push(HirFunction {
                implementation: implementation,
                declaration: declaration,
                symbol: symbol_name,
                name: function_decl.name.name,
                package_name: self._units⁅module_index⁆.package_name,
                namespace_name: self._symbols⁅declaration.index⁆.namespace_name,
                owner_type: function_decl.owner_type,
                type_parameters: function_decl.type_parameters,
                params: params.to_array(),
                return_type: return_type,
                body_block: body,
                local_count: local_count,
                captures: captures,
                export_case: export_case,
                is_private: function_decl.is_private,
                is_exported: self._symbols⁅declaration.index⁆.is_exported,
                span: function_decl.span
            })
            function_index = function_index + 1
        }
        lowered.functions = functions.to_array()
        lowered.types = self._hir_types
        return lowered
    }

    micro hir_captures(mut self, frame: ValkyrieLocalFrame, mut mapping: TypeRemap) -> [HirCapture] {
        let mut captures: ArrayList<HirCapture> = ArrayList::new(frame.captures.length())
        let mut index: usize = 0
        while index < frame.captures.length() {
            let item: ValkyrieBoundCapture = frame.captures⁅index⁆
            captures.push(HirCapture {
                source: item.source, local: item.local, field: item.field,
                ty: self.lower_checked_type(item.ty, mapping), shared: item.shared
            })
            index = index + 1
        }
        return captures.to_array()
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

    micro hir_missing_diag(mut self, expr_id: i32, site: utf8) -> HirExprKind {
        return hir_expr_missing()
    }

    micro lower_hir_expr_kind(mut self, module_index: usize, module: ValkyrieBodySyntax, expr_id: i32, expr: ValkyrieExpression, annotation: ValkyrieModuleAnnotation, mut mapping: TypeRemap) -> HirExprKind {
        # Attributes and undemanded bodies share the syntax arena. Untyped
        # slots are not constants, even if a candidate probed them.
        let selected: Option<TypeId> = if expr_id >= 0 && (expr_id as usize) < annotation.expr_types.length() {
            annotation.expr_types⁅expr_id as usize⁆.identity
        } else { None }
        match annotation.constructions {
            case Some(bindings):
                match bindings.get(expr_id) {
                    case Some(binding):
                        match binding {
                            case Member { variant }: return hir_expr_enum_variant(variant)
                            case Payload { variant, fields, values }: return hir_expr_variant_construct(variant, fields, values)
                            case Record { declaration, fields, values }: return hir_expr_struct_literal(declaration, fields, values)
                        }
                    case None: ()
                }
            case None: ()
        }
        match expr.kind {
            case IntegerLiteral { value }:
                if selected.is_none() { return Missing }
                match annotation.literals.integers.get(expr_id) {
                    case Some(decoded):
                        match decoded {
                            case Some(magnitude): return hir_expr_integer(nonnegative_integer(magnitude))
                            case None: ()
                        }
                    case None: ()
                }
                self.fail_at_with_arguments(Hir, "valkyrie.hir.invalid_integer_literal", "", [], module_index, expr.span)
                return Missing
            case FloatLiteral { value }:
                if selected.is_none() { return Missing }
                match annotation.literals.checked_float(expr_id, selected.unwrap()) {
                    case Some(rounded): return hir_expr_float(rounded)
                    case None:
                        self.fail_at_with_arguments(Hir, "valkyrie.hir.invalid_float_literal", "", [], module_index, expr.span)
                        return Missing
                }
            case StringLiteral { value, quote, quote_prefix, template }:
                if selected.is_none() { return Missing }
                let concrete: TypeId = selected.unwrap()
                if type_table_is_char(mapping.source, concrete) { return hir_expr_char(value.character_at_byte(0)) }
                if type_table_is_utf8(mapping.source, concrete) { return hir_expr_string(value) }
                self.fail_at_with_arguments(Hir, "valkyrie.hir.invalid_string_literal", "", [], module_index, expr.span)
                return Missing
            case BoolLiteral { value }:
                if selected.is_none() { return Missing }
                return hir_expr_bool(value)
            case UnitLiteral:
                if selected.is_none() { return Missing }
                return hir_expr_unit()
            case NullLiteral:
                if selected.is_none() { return Missing }
                return hir_expr_null()
            case Name { path, applied_types }:
                match annotation.flag_reads {
                    case Some(reads):
                        match reads.get(expr_id) {
                            case Some(member): return FlagRead { member: member }
                            case None: ()
                        }
                    case None: ()
                }
                if expr_id >= 0 && (expr_id as usize) < annotation.function_value_declarations.length() {
                    match annotation.function_value_declarations⁅expr_id as usize⁆ {
                        case Some(declaration):
                            return hir_expr_callable_reference(declaration, [])
                        case None:
                            ()
                    }
                }
                if expr_id >= 0 && expr_id < annotation.call_declarations.length() as i32 && annotation.call_declarations⁅expr_id as usize⁆.is_some() {
                    let name_declaration: Option<DeclarationId> = annotation.call_declarations⁅expr_id as usize⁆
                    return hir_expr_call([], name_declaration)
                }
                match annotation.locals.expressions⁅expr_id as usize⁆ {
                    case Some(binding):
                        match binding.capture {
                            case Some(field): return CaptureField { field: field }
                            case None: return Local { local: binding.local }
                        }
                    case None: return self.hir_missing_diag(expr_id, "value_binding")
                }
            case LocaleRef { key, arguments }:
                if selected.is_none() { return Missing }
                return MessageReference { key: key, arguments: arguments }
            case PrefixCall { spelling, operator_span, operand }:
                if expr_id < 0 || expr_id as usize >= annotation.call_declarations.length() {
                    return self.hir_missing_diag(expr_id, "prefix_call_declaration")
                }
                let prefix_declaration: Option<DeclarationId> = annotation.call_declarations⁅expr_id as usize⁆
                if prefix_declaration.is_none() {
                    return self.hir_missing_diag(expr_id, "prefix_call_declaration")
                }
                return hir_expr_call([operand], prefix_declaration)
            case InfixCall { spelling, operator_span, left, right }:
                if expr_id < 0 || expr_id as usize >= annotation.call_declarations.length() {
                    return self.hir_missing_diag(expr_id, "infix_call_declaration")
                }
                let declaration: Option<DeclarationId> = annotation.call_declarations⁅expr_id as usize⁆
                if declaration.is_none() {
                    return self.hir_missing_diag(expr_id, "infix_call_declaration")
                }
                return hir_expr_call([left, right], declaration)
            case Call { callee, arguments }:
                let mut call_declaration: Option<DeclarationId> = None
                if expr_id >= 0 && expr_id < annotation.call_declarations.length() as i32 {
                    call_declaration = annotation.call_declarations⁅expr_id as usize⁆
                }
                # 只有已绑定声明的直接调用或函数值间接调用进入 HIR；合成库操作旁路已清退。
                let is_indirect: bool = expr_id >= 0 && (expr_id as usize) < annotation.indirect_calls.length() && annotation.indirect_calls⁅expr_id as usize⁆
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
                if is_indirect {
                    return InvokeValue { callee: callee, arguments: full_arguments }
                }
                return hir_expr_call(full_arguments, call_declaration)
            case Field { object, field }:
                # 属性式零参方法调用：与显式 `obj.method()` 汇合到同一方法调用形态。
                if expr_id >= 0 && expr_id < annotation.call_declarations.length() as i32 && annotation.call_declarations⁅expr_id as usize⁆.is_some() {
                    let receiver_arguments: [i32] = [object]
                    let field_declaration: Option<DeclarationId> = annotation.call_declarations⁅expr_id as usize⁆
                    return hir_expr_call(receiver_arguments, field_declaration)
                }
                match annotation.field_projections {
                    case Some(fields):
                        match fields.get(expr_id) {
                            case Some(projection):
                                match projection {
                                    case NominalField { field }: return hir_expr_field(object, field)
                                    case TuplePosition { index }: return hir_expr_tuple_field(object, index)
                                }
                            case None: ()
                        }
                    case None:
                        ()
                }
                return self.hir_missing_diag(expr_id, "unbound-field-projection")
            case Deref { value, mutable }:
                return hir_expr_deref(value, mutable)
            case Index { object, index, cardinal }:
                if expr_id < 0 || expr_id as usize >= annotation.call_declarations.length() {
                    return self.hir_missing_diag(expr_id, "index_call_declaration")
                }
                let index_declaration: Option<DeclarationId> = annotation.call_declarations⁅expr_id as usize⁆
                if index_declaration.is_none() {
                    return self.hir_missing_diag(expr_id, "index_call_declaration")
                }
                match self.write_value(annotation, expr_id) {
                    case Some(value): return hir_expr_call([object, index, value], index_declaration)
                    case None: ()
                }
                return hir_expr_call([object, index], index_declaration)
            case Cast { value, ty }:
                if selected.is_none() { return Missing }
                let destination: TypeId = selected.unwrap()
                if type_table_data_pointer(mapping.source, destination).is_some() {
                    match annotation.literals.integers.get(value) {
                        case Some(decoded):
                            match decoded {
                                case Some(magnitude):
                                    if magnitude.bit_length == 0 { return NullDataPointer }
                                case None: ()
                            }
                        case None: ()
                    }
                }
                return hir_expr_cast(value, self.lower_checked_type(annotation.expr_types⁅expr_id as usize⁆, mapping))
            case StructLiteral { type_name, field_names, field_values }:
                return hir_expr_missing()
            case ArrayLiteral { elements }:
                return hir_expr_array_literal(elements)
            case TupleLiteral { elements }:
                return hir_expr_tuple_literal(elements)
            case Lambda { function_index }:
                if function_index >= 0 && (function_index as usize) < annotation.locals.functions.length() {
                    match annotation.locals.functions⁅function_index as usize⁆ {
                        case Some(frame): return hir_expr_callable_reference(frame.owner, self.hir_captures(frame, mapping))
                        case None: ()
                    }
                }
                return self.hir_missing_diag(expr_id, "closure_declaration")
            case IfExpr { condition, then_block, has_else, else_block }:
                return hir_expr_if(condition, then_block, has_else, else_block)
            case BlockExpr { block }:
                return hir_expr_block(block)
            case MatchExpr { scrutinee, arms }:
                return hir_expr_match(scrutinee, arms)
            case Interpolation { segments }:
                return hir_expr_missing()
            case InterpolationHole { value }:
                if value >= 0 && value < module.expressions.length() as i32 {
                    return self.lower_hir_expr_kind(module_index, module, value, module.expressions⁅value as usize⁆, annotation, mapping)
                }
                return hir_expr_missing()
            case Missing:
                return self.hir_missing_diag(expr_id, "s11")
        }
    }

    micro write_value(self, annotation: ValkyrieModuleAnnotation, target: i32) -> Option<i32> {
        match annotation.writes {
            case Some(writes): return writes.get(target)
            case None: return None
        }
    }

    micro lower_hir_stmt_kind(mut self, statement_index: usize, stmt: ValkyrieStatement, annotation: ValkyrieModuleAnnotation, mut mapping: TypeRemap) -> HirStmtKind {
        match stmt.kind {
            case Let { is_mutable, name, ty, has_type, has_init, init }:
                let mut resolved_ty: ValkyrieCheckedType = valkyrie_type_syntax(valkyrie_type_canonical(valkyrie_trim_type_text(ty)))
                if !has_type {
                    if has_init && init >= 0 && init < annotation.expr_types.length() as i32 {
                        resolved_ty = annotation.expr_types⁅init as usize⁆
                    }
                }
                let slot: Option<LocalId> = annotation.locals.statements⁅statement_index⁆
                if slot.is_none() { return hir_stmt_nop() }
                let local: LocalId = slot.unwrap()
                return hir_stmt_let(is_mutable, local, self.lower_checked_type(resolved_ty, mapping), has_init, init)
            case Assign { target, value }:
                if self.write_value(annotation, target).is_some() {
                    return hir_stmt_expr(target)
                }
                return hir_stmt_assign(target, value)
            case Expr { expr }:
                return hir_stmt_expr(expr)
            case Return { has_value, value }:
                return hir_stmt_return(has_value, value)
            case If { condition, then_block, has_else, else_block }:
                return hir_stmt_if(condition, then_block, has_else, else_block)
            case While { condition, body }:
                let falls_through: bool = match annotation.non_fallthrough_loops {
                    case Some(loops): loops.get(statement_index as i32).is_none()
                    case None: true
                }
                return hir_stmt_while(condition, body, falls_through)
            case LoopIn { name, iterable, body }:
                # Unchecked generic template bodies have no selected protocol.
                if statement_index >= annotation.loop_bindings.length() {
                    return hir_stmt_nop()
                }
                let binding: ValkyrieLoopBinding = match annotation.loop_bindings⁅statement_index⁆ {
                    case Some(value): value
                    case None: return hir_stmt_nop()
                }
                let iterator_type: TypeId = self.transfer_checked_id(binding.iterator_type, mapping)
                let item_type: TypeId = self.transfer_checked_id(binding.item_type, mapping)
                let option_type: TypeId = self.transfer_checked_id(binding.option_type, mapping)
                let condition_type: TypeId = self.transfer_checked_id(binding.condition_type, mapping)
                let slot: Option<LocalId> = annotation.locals.statements⁅statement_index⁆
                if slot.is_none() { return hir_stmt_nop() }
                let local: LocalId = slot.unwrap()
                return hir_stmt_loop_in(local, iterable, body, iterator_type, item_type, option_type, condition_type,
                    binding.into_iterator, binding.next, binding.success, binding.payload)
            case Break:
                return hir_stmt_break()
            case Continue:
                return hir_stmt_continue()
            case Raise { value }:
                return Raise { value: value }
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
