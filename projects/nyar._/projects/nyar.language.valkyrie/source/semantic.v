namespace nyar.language.valkyrie;

using nyar.language.valkyrie;

using std.collection::{ArrayList, HashMap};
using std.types.{Option, Some, None};
using std.io;
using std.data.text.valkyrie;
using nyar.language.valkyrie.hir;
using nyar.language.valkyrie.type_table;

# Valkyrie 语义分析：跨包符号绑定、泛型实例化、类型检查与 HIR 构造。
# 每个失败仅记录首个诊断；调用方按 stage 判断失败归因。

class ValkyrieAnalyzer {
    # Source inputs do not grow when the work list discovers more instances.
    _units: [ValkyrieSourceUnit]
    # 每个源码单元所属的包实例身份与显式依赖边；为空表示未提供工程图。
    _unit_package_ids: [utf8]
    _package_scope: ValkyriePackageScope
    _modules: [ValkyrieModule]
    _body: ValkyrieBodySyntax
    _substitution: Option<ValkyrieInstanceBindings>
    _instance_bodies: InstanceBodies
    _symbols: ArrayList<ValkyrieFunctionSymbol>
    _open_signatures: HashMap<usize, OpenSignature>
    _symbol_index: ValkyrieNameTable
    _symbol_next: ArrayList<i64>
    # 符号来源索引：按模块直接索引函数槽位（模块序号 → 函数序号 → 符号下标），
    # 不再把 (模块, 函数) 拼成字符串键。
    _module_function_symbols: ArrayList<[i32]>
    # Declaration slot -> member name table -> candidate chain.
    _method_entries: [IndexedMethod]
    _method_owner_index: [i64]
    _method_owner_tables: [ValkyrieNameTable]
    _method_next: [i64]
    _annotations: ArrayList<ValkyrieModuleAnnotation>
    _demand: ValkyrieBodyDemand
    _failed: bool
    _error: ValkyrieCompileError
    _current_module: usize
    _current_function: usize
    _current_return_type: Option<ValkyrieCheckedType>
    _current_owner_type: utf8
    _current_type_parameters: [utf8]
    _current_locals: ArrayList<ValkyrieLocal>
    _local_bindings: ValkyrieLocalBindings
    _local_frames: ArrayList<ValkyrieLocalFrame>
    # The innermost loop owns its breaks. None is the function boundary.
    _loop_has_break: Option<bool>
    _non_fallthrough_loops: Option<HashMap<i32, bool>>
    _flags: [FlagFacts]
    _flag_reads: Option<HashMap<i32, FlagMemberId>>
    _expr_types: [ValkyrieCheckedType]
    _literals: LiteralFacts
    _bound_signatures: [Option<OpenSignature>]
    _field_projections: Option<HashMap<i32, ValkyrieProjection>>
    _writes: Option<HashMap<i32, i32>>
    _call_declarations: [Option<DeclarationId>]
    _function_value_declarations: [Option<DeclarationId>]
    _loop_bindings: [Option<ValkyrieLoopBinding>]
    _indirect_calls: [bool]
    _constructions: Option<HashMap<i32, BoundConstruction>>
    _pattern_variants: [Option<BoundVariantPattern>]
    _exhaustive_matches: Option<HashMap<i32, bool>>
    _pattern_literals: [Option<HirPatternValue>]
    _method_receivers: [i32]
    _constant_names: ArrayList<utf8>
    _constant_types: ArrayList<utf8>
    _aliases: AliasEnvironment
    _expected_type_hint: utf8
    _instances: SpecializationTable
    # 类型声明索引：短名链式查找结构体/联合/枚举/flags/trait 声明。
    _type_entries: [ValkyrieTypeIndexEntry]
    _type_index: ValkyrieNameTable
    _type_next: [i64]
    # HIR/MIR 类型驻留；在 HIR 构造期间由本分析器填充，驻留后随模块带走。
    _hir_types: TypeTable
    _applications: TypeApplications
    _hir_binder_kind: TypeBinderKind
    _hir_binder_id: u32
    _hir_type_parameters: [utf8]
    # 每模块的 HIR 类型文本缓存：键为绑定上下文 + 规范化类型文本，避免重复解析与线性驻留。
    _hir_type_text_ids: ValkyrieNameTable
    _hir_type_text_module: usize
    _hir_type_text_binder_kind: TypeBinderKind
    _hir_type_text_binder_id: u32
    _hir_type_text_owner: utf8
    _hir_missing_text: utf8
    _analysis: ValkyrieModelBindings
    _literal_candidates: ArrayList<[TypeDeclId]>
    # Declaration relations and their closed instances. Selection belongs to the target.
    _provider_candidates: ArrayList<ProviderCandidate>
    _closed_providers: ArrayList<ValkyrieProviderCandidate>
    _type_hosts: TypeHostDeclarations
    # Name lookup ends at the declaration and member position.
    _variant_entries: [TypeVariantId]
    _variant_index: ValkyrieNameTable
    _variant_next: [i64]
    # trait 实现索引：所有者类型键 → 实现声明链。
    _impl_entries: [IndexedImplementation]
    _model_impls: [usize]
    _impl_owner_index: [i64]
    _impl_next: [i64]
    # 主空间 `namespace!`：每个命名空间至多一个主空间文件，其普通 `using` 对该命名空间的所有文件共享。
    _primary_module_index: ValkyrieNameTable
    _primary_next: ArrayList<i64>
    # 有效导入索引：一次建立后按 (模块, 路径) 与 (模块, 别名/短名) 直接检索。
    _import_entries: [ValkyrieImportIndexEntry]
    # 按模块索引的可变容器：特化模块复制原模块导入，追加共享同一导入表。
    _import_path_tables: ArrayList<ValkyrieNameTable>
    _import_path_next: [i64]
    _import_prefix_tables: ArrayList<ValkyrieNameTable>
    _import_prefix_next: [i64]
    _prof_types_count: i64
    _prof_known_count: i64
    _prof_call_count: i64
    _prof_method_count: i64
    _prof_const_count: i64
    _prof_field_count: i64
    _prof_struct_count: i64
    _prof_variant_count: i64
    # 候选搜索工作量：同名候选链访问次数与通过可见性过滤的候选数（P0-5 观测）。
    _prof_candidate_visits: i64
    _prof_candidate_hits: i64
    # 阶段观测开关（账本 P0-3）：默认关闭，开启后输出阶段计时与工作量。
    _stage_log: bool
    _body_costs: BodyCosts
    # 类型驻留表：类型身份为 TypeId（记录下标），显示文本不是身份。
    _type_store: ValkyrieTypeStore
}

imply ValkyrieAnalyzer {
    micro new(units: [ValkyrieSourceUnit], modules: [ValkyrieModule]) -> Self {
        let mut types: TypeTable = type_table_new()
        return ValkyrieAnalyzer {
            _units: units,
            _unit_package_ids: valkan_empty_strings(units.length()),
            _package_scope: ValkyriePackageScope::new([], []),
            _modules: modules,
            _body: ValkyrieBodySyntax { expressions: [], statements: [], blocks: [], patterns: [], match_arms: [], functions: [], symbols: [] },
            _substitution: None,
            _instance_bodies: InstanceBodies::new(),
            _symbols: ArrayList::new(0),
            _open_signatures: HashMap::new(0),
            _symbol_index: ValkyrieNameTable::new(0),
            _symbol_next: ArrayList::new(0),
            _module_function_symbols: ArrayList::new(0),
            _method_entries: [],
            _method_owner_index: [],
            _method_owner_tables: [],
            _method_next: [],
            _annotations: ArrayList::new(0),
            _demand: ValkyrieBodyDemand::all(),
            _failed: false,
            _error: empty_compile_error(),
            _current_module: 0,
            _current_function: 0,
            _current_return_type: None,
            _current_owner_type: "",
            _current_type_parameters: [],
            _current_locals: ArrayList::new(0),
            _local_bindings: valkyrie_local_bindings(0, 0, 0),
            _local_frames: ArrayList::new(0),
            _loop_has_break: None,
            _non_fallthrough_loops: None,
            _flags: [],
            _flag_reads: None,
            _expr_types: [],
            _literals: LiteralFacts::new(),
            _bound_signatures: [],
            _field_projections: None,
            _writes: None,
            _call_declarations: [],
            _function_value_declarations: [],
            _loop_bindings: [],
            _indirect_calls: [],
            _constructions: None,
            _pattern_variants: [],
            _exhaustive_matches: None,
            _pattern_literals: [],
            _method_receivers: [],
            _constant_names: ArrayList::new(0),
            _constant_types: ArrayList::new(0),
            _aliases: empty_alias_environment(),
            _expected_type_hint: "",
            _instances: SpecializationTable::new(valkyrie_default_instance_budget()),
            _type_entries: [],
            _type_index: ValkyrieNameTable::new(0),
            _type_next: [],
            _hir_types: types,
            _applications: type_applications(),
            _hir_binder_kind: TypeDeclaration,
            _hir_binder_id: 0,
            _hir_type_parameters: [],
            _hir_type_text_ids: ValkyrieNameTable::new(0),
            _hir_type_text_module: 0,
            _hir_type_text_binder_kind: TypeDeclaration,
            _hir_type_text_binder_id: 0,
            _hir_type_text_owner: "",
            _hir_missing_text: "",
            _analysis: ValkyrieModelBindings::new(types),
            _literal_candidates: ArrayList::new(units.length()),
            _provider_candidates: ArrayList::new(0),
            _closed_providers: ArrayList::new(0),
            _type_hosts: empty_type_host_declarations(),
            _variant_entries: [],
            _variant_index: ValkyrieNameTable::new(0),
            _variant_next: [],
            _impl_entries: [],
            _model_impls: [],
            _impl_owner_index: [],
            _impl_next: [],
            _primary_module_index: ValkyrieNameTable::new(0),
            _primary_next: ArrayList::new(0),
            _import_entries: [],
            _import_path_tables: ArrayList::new(0),
            _import_path_next: [],
            _import_prefix_tables: ArrayList::new(0),
            _import_prefix_next: [],
            _prof_types_count: 0,
            _prof_known_count: 0,
            _prof_call_count: 0,
            _prof_method_count: 0,
            _prof_const_count: 0,
            _prof_field_count: 0,
            _prof_struct_count: 0,
            _prof_variant_count: 0,
            _prof_candidate_visits: 0,
            _prof_candidate_hits: 0,
            _stage_log: false,
            _body_costs: BodyCosts::new(),
            _type_store: valkyrie_type_store_new()
        }
    }

    # 局部变量快照恢复：块/分支作用域退出时还原外层绑定。


    micro make_unbound_declaration_ids(self, count: usize) -> [Option<DeclarationId>] {
        let mut ids: ArrayList<Option<DeclarationId>> = ArrayList::new(count)
        let empty: Option<DeclarationId> = None
        let mut index: usize = 0
        while index < count {
            ids.push(empty)
            index = index + 1
        }
        return ids.to_array()
    }

    micro bind_call_declaration(mut self, expr: usize, declaration: i32) -> unit {
        if declaration >= 0 {
            let id: DeclarationId = DeclarationId { index: declaration as usize }
            self._call_declarations⁅expr⁆ = Some(id)
            self._demand.request(id)
        }
        else {
            self._call_declarations⁅expr⁆ = None
        }
    }

    # 主空间：每个命名空间至多一个 `namespace!` 文件；重复声明结构化失败。
    micro collect_primary_namespaces(mut self) -> bool {
        let mut table: ValkyrieNameTable = ValkyrieNameTable::new(0)
        self._primary_next = ArrayList::new(self._modules.length())
        let mut module_index: usize = 0
        while module_index < self._modules.length() {
            let module: ValkyrieModule = self._modules⁅module_index⁆
            self._primary_next.push(-1)
            if module.is_primary_namespace {
                let key: utf8 = valkyrie_normalize_separators(module.namespace_path)
                let head: i64 = table.lookup(key)
                self._primary_next⁅module_index⁆ = head
                if self.primary_in_package(module_index, head) >= 0 {
                    self.fail_at_with_arguments(
                        Typecheck,
                        "valkyrie.typecheck.primary_namespace_duplicate",
                        "",
                        [DiagnosticArgument { name: "namespace", value: module.namespace_path }],
                        module_index,
                        ValkyrieSpan { start: 0, stop: 0 }
                    )
                    return false
                }
                table = table.insert(key, module_index as i64)
            }
            module_index = module_index + 1
        }
        self._primary_module_index = table
        return true
    }

    # 有效导入索引：把每个文件的 `using` 导入规范化一次，建立按目标路径与别名/短名的检索链。
    # 候选符号可见性查询只做哈希命中，不再逐候选重扫导入并重复替换、切分路径文本。
    micro collect_import_index(mut self) -> unit {
        let mut entries: ArrayList<ValkyrieImportIndexEntry> = ArrayList::new(0)
        let mut path_next: ArrayList<i64> = ArrayList::new(0)
        let mut prefix_next: ArrayList<i64> = ArrayList::new(0)
        let mut path_tables: ArrayList<ValkyrieNameTable> = ArrayList::new(self._modules.length())
        let mut prefix_tables: ArrayList<ValkyrieNameTable> = ArrayList::new(self._modules.length())
        let mut module_index: usize = 0
        while module_index < self._modules.length() {
            let module: ValkyrieModule = self._modules⁅module_index⁆
            let mut path_table: ValkyrieNameTable = ValkyrieNameTable::new(module.imports.length())
            let mut prefix_table: ValkyrieNameTable = ValkyrieNameTable::new(module.imports.length())
            let mut import_index: usize = 0
            while import_index < module.imports.length() {
                let item: ValkyrieImport = module.imports⁅import_index⁆
                let local_path: utf8 = valkyrie_normalize_separators(item.path)
                let target: ImportTarget = self.import_target(module_index, local_path)
                let normalized_path: utf8 = target.path
                let last_path: utf8 = valkyrie_last_segment_after_dot(local_path)
                let short_name: utf8 = if item.alias.length() > 0 { item.alias } else { last_path }
                let entry_index: i64 = entries.length() as i64
                entries.push(ValkyrieImportIndexEntry {
                    path: normalized_path,
                    target: target,
                    short_name: short_name,
                    glob: item.glob,
                    bindings: item.bindings
                })
                let previous_path: i64 = path_table.lookup(normalized_path)
                path_next.push(previous_path)
                path_table = path_table.insert(normalized_path, entry_index)
                let previous_prefix: i64 = prefix_table.lookup(short_name)
                prefix_next.push(previous_prefix)
                prefix_table = prefix_table.insert(short_name, entry_index)
                import_index = import_index + 1
            }
            path_tables.push(path_table)
            prefix_tables.push(prefix_table)
            module_index = module_index + 1
        }
        self._import_entries = entries.to_array()
        self._import_path_next = path_next.to_array()
        self._import_prefix_next = prefix_next.to_array()
        self._import_path_tables = path_tables
        self._import_prefix_tables = prefix_tables
    }

    # 当前文件所属命名空间的主空间文件下标；无主空间或当前文件即主空间文件时返回 -1。
    micro primary_shared_module(self, module_index: usize) -> i64 {
        if module_index >= self._modules.length() {
            return -1
        }
        let ns: utf8 = self.module_namespace(module_index)
        if ns.length() == 0 {
            return -1
        }
        let shared: i64 = self.primary_in_package(module_index, self._primary_module_index.lookup(valkyrie_normalize_separators(ns)))
        if shared < 0 || shared as usize == module_index {
            return -1
        }
        return shared
    }

    micro clear_expected_type_hint(mut self) -> unit {
        let empty_hint: utf8 = ""
        self._expected_type_hint = empty_hint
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
        return self._symbols.to_array()
    }

    micro annotations(self) -> [ValkyrieModuleAnnotation] {
        return self._annotations.to_array()
    }

    micro specialization_count(self) -> usize {
        return self._instances.records.length()
    }

    micro export_instances(mut self, mut mapping: TypeRemap) -> [ValkyrieSpecializationRecord] {
        let mut records: ArrayList<ValkyrieSpecializationRecord> = ArrayList::new(self._instances.records.length())
        let mut i: usize = 0
        while i < self._instances.records.length() {
            let item: ValkyrieSpecializationRecord = self._instances.records⁅i⁆
            match transfer_instance_key(mapping, item.key) {
                case Some(key): records.push(ValkyrieSpecializationRecord { instance: item.instance, key: key, body: item.body })
                case None:
                    let symbol: ValkyrieFunctionSymbol = self._symbols⁅item.key.declaration.index⁆
                    let decl: ValkyrieFunction = self._modules⁅symbol.module_index⁆.functions⁅symbol.function_index⁆
                    self.fail_at_with_arguments(Hir, "valkyrie.hir.invalid_instance_type", "", [], symbol.module_index, decl.span)
                    return []
            }
            i = i + 1
        }
        return records.to_array()
    }

    micro specialization_reused(self) -> usize {
        return self._instances.reused
    }

    micro specialization_touched_nodes(self) -> usize {
        return self._instances.touched_nodes
    }

    micro specialization_map_slots(self) -> usize {
        return self._instances.map_slots
    }

    # 结构化诊断：message 留空，由诊断呈现层按 owner/code 与参数渲染本地化文案。
    micro fail_at_with_arguments(
        mut self,
        stage: CompilationStage,
        code: utf8,
        message: utf8,
        arguments: [DiagnosticArgument],
        module_index: usize,
        span: ValkyrieSpan
    ) -> unit {
        if self._failed {
            return
        }
        if module_index >= self._units.length() {
            self._error = compile_error_with_owner(stage, "nyar.language.valkyrie", code, message, arguments, "", span, 1, 1)
            self._failed = true
            return
        }
        let unit: ValkyrieSourceUnit = self._units⁅module_index⁆
        let position: TextPosition = valkyrie_position_at(unit.source, span.start)
        self._error = compile_error_with_owner(
            stage,
            "nyar.language.valkyrie",
            code,
            message,
            arguments,
            unit.path,
            span,
            position.line,
            position.column
        )
        if module_index < self._unit_package_ids.length() {
            self._error.package_id = self._unit_package_ids⁅module_index⁆
        }
        self._failed = true
    }

    micro collect_type_declarations(mut self) -> unit {
        let mut entries: ArrayList<ValkyrieTypeIndexEntry> = ArrayList::new(0)
        let mut next_list: ArrayList<i64> = ArrayList::new(0)
        let mut index_table: ValkyrieNameTable = ValkyrieNameTable::new(0)
        let mut module_index: usize = 0
        while module_index < self._modules.length() {
            let module: ValkyrieModule = self._modules⁅module_index⁆
            let mut structure_index: usize = 0
            while structure_index < module.structures.length() {
                let name: utf8 = module.structures⁅structure_index⁆.name.name
                let previous: i64 = index_table.lookup(name)
                next_list.push(previous)
                let entry_index: usize = entries.length()
                entries.push(ValkyrieTypeIndexEntry {
                    name: name,
                    module_index: module_index,
                    kind: Structure,
                    decl_index: structure_index
                })
                index_table = index_table.insert(name, entry_index as i64)
                structure_index = structure_index + 1
            }
            let mut unite_index: usize = 0
            while unite_index < module.unites.length() {
                let name: utf8 = module.unites⁅unite_index⁆.name.name
                let previous: i64 = index_table.lookup(name)
                next_list.push(previous)
                let entry_index: usize = entries.length()
                entries.push(ValkyrieTypeIndexEntry {
                    name: name,
                    module_index: module_index,
                    kind: Unite,
                    decl_index: unite_index
                })
                index_table = index_table.insert(name, entry_index as i64)
                unite_index = unite_index + 1
            }
            let mut enum_index: usize = 0
            while enum_index < module.enum_declarations.length() {
                let name: utf8 = module.enum_declarations⁅enum_index⁆.name.name
                let previous: i64 = index_table.lookup(name)
                next_list.push(previous)
                let entry_index: usize = entries.length()
                entries.push(ValkyrieTypeIndexEntry {
                    name: name,
                    module_index: module_index,
                    kind: Enum,
                    decl_index: enum_index
                })
                index_table = index_table.insert(name, entry_index as i64)
                enum_index = enum_index + 1
            }
            let mut flag_index: usize = 0
            while flag_index < module.flag_declarations.length() {
                let name: utf8 = module.flag_declarations⁅flag_index⁆.name.name
                let previous: i64 = index_table.lookup(name)
                next_list.push(previous)
                let entry_index: usize = entries.length()
                entries.push(ValkyrieTypeIndexEntry {
                    name: name,
                    module_index: module_index,
                    kind: Flag,
                    decl_index: flag_index
                })
                index_table = index_table.insert(name, entry_index as i64)
                flag_index = flag_index + 1
            }
            let mut trait_index: usize = 0
            while trait_index < module.traits.length() {
                let name: utf8 = module.traits⁅trait_index⁆.name.name
                let previous: i64 = index_table.lookup(name)
                next_list.push(previous)
                let entry_index: usize = entries.length()
                entries.push(ValkyrieTypeIndexEntry {
                    name: name,
                    module_index: module_index,
                    kind: Trait,
                    decl_index: trait_index
                })
                index_table = index_table.insert(name, entry_index as i64)
                trait_index = trait_index + 1
            }
            module_index = module_index + 1
        }
        self._type_entries = entries.to_array()
        self._type_next = next_list.to_array()
        self._type_index = index_table
    }

    # Structural receivers share a candidate bucket only. Unification checks
    # the full pattern; the bucket is never a declaration or type identity.
    micro owner_bucket(self, ty: TypeId) -> usize {
        let record: TypeRecord = self._hir_types.records⁅ty.value as usize⁆
        match record.kind {
            case Nominal: return record.declaration.value as usize
            else: return self._type_entries.length()
        }
    }

    micro owner_heads(self) -> [i64] {
        let mut heads: ArrayList<i64> = ArrayList::new(self._type_entries.length() + 1)
        while heads.length() <= self._type_entries.length() { heads.push(-1) }
        return heads.to_array()
    }

    micro impl_head(self, ty: TypeId) -> i64 {
        return self._impl_owner_index⁅self.owner_bucket(ty)⁆
    }

    micro collect_trait_impls(mut self) -> unit {
        let mut entries: ArrayList<IndexedImplementation> = ArrayList::new(0)
        let mut modeled: ArrayList<usize> = ArrayList::new(0)
        let mut next_list: ArrayList<i64> = ArrayList::new(0)
        let mut index_table: [i64] = self.owner_heads()
        let mut module_index: usize = 0
        while module_index < self._modules.length() {
            let module: ValkyrieModule = self._modules⁅module_index⁆
            let mut impl_index: usize = 0
            while impl_index < module.trait_impls.length() {
                let impl_item: ValkyrieTraitImpl = module.trait_impls⁅impl_index⁆
                let names: [utf8] = self.owner_binders(impl_item.owner_type, module_index)
                let env: ValkyrieInstanceBindings = self.open_type_parameters(names, Implementation, entries.length() as u32)
                let ty: TypeId = self.bind_type_syntax(impl_item.owner_type, module_index, Some(env))
                let bucket: usize = self.owner_bucket(ty)
                next_list.push(index_table⁅bucket⁆)
                let entry_index: usize = entries.length()
                let slot: i64 = self.trait_slot(impl_item.trait_name, module_index, names)
                let mut protocol: Option<TypeDeclId> = None
                if slot >= 0 { protocol = Some(TypeDeclId { value: slot as u32 }) }
                entries.push(IndexedImplementation {
                    origin: ValkyrieTraitImplIndexEntry { module_index: module_index, impl_index: impl_index },
                    protocol: protocol, parameters: names, owner: ty
                })
                if protocol.is_some() && type_model(self._hir_types, ty).is_some() { modeled.push(entry_index) }
                index_table⁅bucket⁆ = entry_index as i64
                impl_index = impl_index + 1
            }
            module_index = module_index + 1
        }
        self._impl_entries = entries.to_array()
        self._model_impls = modeled.to_array()
        self._impl_next = next_list.to_array()
        self._impl_owner_index = index_table
    }

    micro collect_variant_declarations(mut self) -> unit {
        let mut entries: ArrayList<TypeVariantId> = ArrayList::new(0)
        let mut next_list: ArrayList<i64> = ArrayList::new(0)
        let mut index_table: ValkyrieNameTable = ValkyrieNameTable::new(0)
        let mut slot: usize = 0
        while slot < self._type_entries.length() {
            let owner: ValkyrieTypeIndexEntry = self._type_entries⁅slot⁆
            let declaration: TypeDeclId = TypeDeclId { value: slot as u32 }
            slot = slot + 1
            let module: ValkyrieModule = self._modules⁅owner.module_index⁆
            let mut names: ArrayList<utf8> = ArrayList::new(0)
            if type_declaration_is_unite(owner.kind) {
                let variants: [ValkyrieVariant] = module.unites⁅owner.decl_index⁆.variants
                while names.length() < variants.length() { names.push(variants⁅names.length()⁆.name) }
            }
            else if type_declaration_is_enum(owner.kind) {
                let members: [utf8] = module.enum_declarations⁅owner.decl_index⁆.variants
                while names.length() < members.length() { names.push(members⁅names.length()⁆) }
            }
            let mut member: usize = 0
            while member < names.length() {
                let name: utf8 = names⁅member⁆
                next_list.push(index_table.lookup(name))
                index_table = index_table.insert(name, entries.length() as i64)
                entries.push(TypeVariantId { declaration: declaration, index: member as u32 })
                member = member + 1
            }
        }
        self._variant_entries = entries.to_array()
        self._variant_next = next_list.to_array()
        self._variant_index = index_table
    }

    # Bind each reference once and retain every implementation candidate.
    micro collect_host_providers(mut self) -> unit {
        let mut module_index: usize = 0
        while module_index < self._modules.length() {
            let module: ValkyrieModule = self._modules⁅module_index⁆
            let mut function_index: usize = 0
            while function_index < module.functions.length() {
                let candidate: ValkyrieFunction = module.functions⁅function_index⁆
                let mut attr_index: usize = 0
                while attr_index < candidate.attributes.length() {
                    let attr: ValkyrieAttribute = candidate.attributes⁅attr_index⁆
                    if attr.name == "host_provider" {
                        let provider_index: i32 = self.find_symbol_by_origin(module_index, function_index)
                        if attr.arguments.length() != 1 || provider_index < 0
                            || !self.provider_has_implementation(self._symbols⁅provider_index as usize⁆) {
                            self.fail_at_with_arguments(Bind, "valkyrie.bind.invalid_provider", "", [], module_index, attr.span)
                            return
                        }
                        let reference: [utf8] = declaration_reference(module, attr.arguments⁅0⁆.expression)
                        if reference.length() == 0 || attr.arguments⁅0⁆.label.length() > 0 {
                            self.fail_at_with_arguments(Bind, "valkyrie.bind.invalid_provider", "", [], module_index, attr.span)
                            return
                        }
                        self.bind_provider(reference, provider_index, attr.span)
                        if self._failed { return }
                    }
                    attr_index = attr_index + 1
                }
                function_index = function_index + 1
            }
            module_index = module_index + 1
        }
    }

    micro analyze(mut self) -> bool {
        if self._failed { return false }
        let t0: i64 = if self._stage_log { std.io.monotonic() } else { 0 }
        if !self.collect_primary_namespaces() {
            return false
        }
        self.collect_import_index()
        self.collect_type_declarations()
        if self._failed { return false }
        self.bind_analysis_models()
        if self._failed { return false }
        self.collect_variant_declarations()
        self.collect_alias_targets()
        if self._failed { return false }
        self.collect_trait_impls()
        self.bind_type_requirements()
        if self._failed { return false }
        self.collect_type_hosts()
        if self._failed { return false }
        if self._stage_log {
            valkyrie_stage_trace("valkyrie.stage collect_indexes {std.io.monotonic() - t0}ms")
        }
        let t1: i64 = if self._stage_log { std.io.monotonic() } else { 0 }
        self.collect_symbols()
        if self._failed { return false }
        self.check_declared_applications()
        if self._failed { return false }
        if self._stage_log {
            valkyrie_stage_trace("valkyrie.stage collect_symbols {std.io.monotonic() - t1}ms")
        }
        let t2: i64 = if self._stage_log { std.io.monotonic() } else { 0 }
        self.collect_host_providers()
        if self._failed { return false }
        if self._stage_log {
            valkyrie_stage_trace("valkyrie.stage collect_host {std.io.monotonic() - t2}ms")
        }
        let t3: i64 = if self._stage_log { std.io.monotonic() } else { 0 }
        self.typecheck_all()
        if self._failed {
            return false
        }
        if self._stage_log {
            valkyrie_stage_trace("valkyrie.stage typecheck_all {std.io.monotonic() - t3}ms modules={self._modules.length()} types={self._prof_types_count} known={self._prof_known_count} call={self._prof_call_count} method={self._prof_method_count} const={self._prof_const_count} field={self._prof_field_count} struct={self._prof_struct_count} variant={self._prof_variant_count} candidate_visits={self._prof_candidate_visits} candidate_hits={self._prof_candidate_hits}")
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

    micro function_base_symbol(self, module_index: usize, function_index: usize) -> utf8 {
        let function_decl: ValkyrieFunction = self._modules⁅module_index⁆.functions⁅function_index⁆
        if function_decl.is_lambda { return "" }
        let ns: utf8 = self.function_namespace(module_index, function_index)
        if function_decl.owner_type.length() > 0 {
            let owner_base: utf8 = valkyrie_type_base(function_decl.owner_type)
            if ns.length() > 0 {
                return ns ++ "." ++ owner_base ++ "." ++ function_decl.name.name
            }
            return owner_base ++ "." ++ function_decl.name.name
        }
        if ns.length() > 0 {
            return ns ++ "." ++ function_decl.name.name
        }
        return function_decl.name.name
    }

    micro collect_symbols(mut self) -> unit {
        let mut function_total: usize = 0
        let mut pre_module: usize = 0
        while pre_module < self._modules.length() {
            function_total = function_total + self._modules⁅pre_module⁆.functions.length()
            pre_module = pre_module + 1
        }
        let mut symbols: ArrayList<ValkyrieFunctionSymbol> = ArrayList::new(function_total)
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
                let mut param_names_list: ArrayList<utf8> = ArrayList::new(function_decl.parameters.length())
                let mut param_types_list: ArrayList<utf8> = ArrayList::new(function_decl.parameters.length())
                let mut has_self: bool = false
                let mut param_index: usize = 0
                while param_index < function_decl.parameters.length() {
                    let param: ValkyrieParameter = function_decl.parameters⁅param_index⁆
                    param_names_list.push(param.name.name)
                    let mut p_ty: utf8 = valkyrie_trim_type_text(param.ty)
                    if param.is_self {
                        if param_index != 0 {
                            self.fail_at_with_arguments(Bind, "valkyrie.bind.receiver_position", "",
                                [DiagnosticArgument { name: "name", value: function_decl.name.name }], module_index, param.span)
                            return
                        }
                        has_self = true
                        if p_ty.length() == 0 {
                            p_ty = function_decl.owner_type
                        }
                    }
                    param_types_list.push(p_ty)
                    param_index = param_index + 1
                }
                let param_names: [utf8] = param_names_list.to_array()
                let param_types: [utf8] = param_types_list.to_array()
                let symbol_name: utf8 = self.function_base_symbol(module_index, function_index)
                let is_exported: bool = hir_function_is_exported(function_decl.attributes)
                let mut type_params_list: ArrayList<utf8> = ArrayList::new(function_decl.type_parameters.length())
                let mut tp_index: usize = 0
                while tp_index < function_decl.type_parameters.length() {
                    type_params_list.push(function_decl.type_parameters⁅tp_index⁆)
                    tp_index = tp_index + 1
                }
                let owner_params: [utf8] = self.owner_binders(function_decl.owner_type, module_index)
                let mut owner_param_index: usize = 0
                while owner_param_index < owner_params.length() {
                    if valkan_string_list_index(type_params_list.to_array(), owner_params⁅owner_param_index⁆) < 0 {
                        type_params_list.push(owner_params⁅owner_param_index⁆)
                    }
                    owner_param_index = owner_param_index + 1
                }
                # 符号携带限定类型身份：跨模块调用按声明命名空间比较类型，不再只比较短名。
                let symbol_type_params: [utf8] = type_params_list.to_array()
                let qualified_owner_type: utf8 = self.qualify_type_identity(function_decl.owner_type, module_index, symbol_type_params)
                let self_params: [utf8] = ["Self"]
                let trait_member: bool = self.trait_member_template(module_index, function_index)
                let self_args: [utf8] = if trait_member { ["Self"] } else { [qualified_owner_type] }
                let mut qualified_param_types: ArrayList<utf8> = ArrayList::new(param_types.length())
                let mut qualified_param_index: usize = 0
                while qualified_param_index < param_types.length() {
                    let raw_param_type: utf8 = if trait_member && function_decl.parameters⁅qualified_param_index⁆.is_self
                        && function_decl.parameters⁅qualified_param_index⁆.ty.length() == 0 {
                        "Self"
                    } else { param_types⁅qualified_param_index⁆ }
                    let substituted_param_type: utf8 = if qualified_owner_type.length() > 0 {
                        self.valkyrie_substitute_type(raw_param_type, self_params, self_args)
                    }
                    else {
                        raw_param_type
                    }
                    qualified_param_types.push(self.qualify_type_identity(substituted_param_type, module_index, symbol_type_params))
                    qualified_param_index = qualified_param_index + 1
                }
                let raw_return_type: utf8 = valkyrie_trim_type_text(function_decl.return_type)
                let substituted_return_type: utf8 = if qualified_owner_type.length() > 0 {
                    self.valkyrie_substitute_type(raw_return_type, self_params, self_args)
                }
                else {
                    raw_return_type
                }
                let qualified_return_type: utf8 = self.qualify_type_identity(substituted_return_type, module_index, symbol_type_params)
                let implementation: Option<CallableSource> = self.bind_callable_source(module_index, function_decl)
                if self._failed { return }
                if implementation.is_none() && !trait_member {
                    self.fail_at_with_arguments(Bind, "valkyrie.bind.missing_implementation", "",
                        [DiagnosticArgument { name: "name", value: function_decl.name.name }], module_index, function_decl.span)
                    return
                }
                symbols.push(ValkyrieFunctionSymbol {
                    implementation: implementation,
                    declaration_id: symbols.length() as i32,

                    symbol: symbol_name,
                    package_name: self._units⁅module_index⁆.package_name,
                    namespace_name: ns,
                    owner_type: qualified_owner_type,
                    name: function_decl.name.name,
                    module_index: module_index,
                    function_index: function_index,
                    param_names: param_names,
                    param_types: qualified_param_types.to_array(),
                    return_type: qualified_return_type,
                    type_parameters: type_params_list.to_array(),
                    is_private: function_decl.is_private,
                    is_exported: is_exported,
                    has_self: has_self
                })
                function_index = function_index + 1
            }
            module_index = module_index + 1
        }
        self._symbols = symbols
        let symbol_count: usize = self._symbols.length()
        let mut next_list: ArrayList<i64> = ArrayList::new(symbol_count)
        let mut fill_index: usize = 0
        while fill_index < symbol_count {
            next_list.push(-1)
            fill_index = fill_index + 1
        }
        let mut symbol_index: ValkyrieNameTable = ValkyrieNameTable::new(symbol_count)
        let mut module_function_symbols: ArrayList<[i32]> = ArrayList::new(self._modules.length())
        let mut module_slot_index: usize = 0
        while module_slot_index < self._modules.length() {
            let function_count: usize = self._modules⁅module_slot_index⁆.functions.length()
            let mut slots: ArrayList<i32> = ArrayList::new(function_count)
            let mut slot_index: usize = 0
            while slot_index < function_count {
                slots.push(-1)
                slot_index = slot_index + 1
            }
            module_function_symbols.push(slots.to_array())
            module_slot_index = module_slot_index + 1
        }
        let mut index_cursor: usize = 0
        while index_cursor < symbol_count {
            let short_name: utf8 = self._symbols⁅index_cursor⁆.name
            let previous_head: i64 = symbol_index.lookup(short_name)
            let item: ValkyrieFunctionSymbol = self._symbols⁅index_cursor⁆
            let decl: ValkyrieFunction = self._modules⁅item.module_index⁆.functions⁅item.function_index⁆
            if !decl.is_lambda {
                next_list⁅index_cursor⁆ = previous_head
                symbol_index = symbol_index.insert(short_name, index_cursor as i64)
            }
            let mut previous: i64 = previous_head
            while previous >= 0 && !decl.is_lambda {
                let other: ValkyrieFunctionSymbol = self._symbols⁅previous as usize⁆
                if self.same_declaration_signature(item, other) {
                    self.fail_at_with_arguments(Bind, "valkyrie.bind.duplicate_function", "",
                        [DiagnosticArgument { name: "name", value: item.symbol }], item.module_index, decl.span)
                    return
                }
                previous = next_list⁅previous as usize⁆
            }
            let origin_module: usize = self._symbols⁅index_cursor⁆.module_index
            let origin_function: usize = self._symbols⁅index_cursor⁆.function_index
            if origin_module < module_function_symbols.length() {
                let mut origin_slots: [i32] = module_function_symbols⁅origin_module⁆
                if origin_function < origin_slots.length() {
                    origin_slots⁅origin_function⁆ = index_cursor as i32
                    module_function_symbols.set((origin_module + 1) as isize, origin_slots)
                }
            }
            index_cursor = index_cursor + 1
        }
        self._symbol_index = symbol_index
        self._symbol_next = next_list
        self._module_function_symbols = module_function_symbols
        let mut method_entries: ArrayList<IndexedMethod> = ArrayList::new(symbol_count)
        let mut method_next_list: ArrayList<i64> = ArrayList::new(symbol_count)
        let mut method_owner_index: [i64] = self.owner_heads()
        let mut method_owner_tables: ArrayList<ValkyrieNameTable> = ArrayList::new(16)
        let mut method_cursor: usize = 0
        while method_cursor < symbol_count {
            let method_symbol: ValkyrieFunctionSymbol = self._symbols⁅method_cursor⁆
            let entry_index: usize = method_entries.length()
            if method_symbol.owner_type.length() > 0 && !self._modules⁅method_symbol.module_index⁆.functions⁅method_symbol.function_index⁆.is_lambda {
                let pattern: TypeId = self.signature_pattern(method_symbol, method_symbol.module_index, method_symbol.owner_type)
                let bucket: usize = self.owner_bucket(pattern)
                let mut owner_slot: i64 = method_owner_index⁅bucket⁆
                if owner_slot < 0 {
                    method_owner_tables.push(ValkyrieNameTable::new(4))
                    owner_slot = method_owner_tables.length() as i64 - 1
                    method_owner_index⁅bucket⁆ = owner_slot
                }
                let mut owner_table: ValkyrieNameTable = method_owner_tables⁅owner_slot as usize⁆
                let previous: i64 = owner_table.lookup(method_symbol.name)
                method_next_list.push(previous)
                method_entries.push(IndexedMethod { declaration: DeclarationId { index: method_cursor }, owner: pattern })
                owner_table = owner_table.insert(method_symbol.name, entry_index as i64)
                method_owner_tables.set((owner_slot + 1) as isize, owner_table)
            }
            method_cursor = method_cursor + 1
        }
        self._method_entries = method_entries.to_array()
        self._method_next = method_next_list.to_array()
        self._method_owner_index = method_owner_index
        self._method_owner_tables = method_owner_tables.to_array()
    }

    micro method_candidates_head(self, owner: TypeId, name: utf8) -> i64 {
        let owner_slot: i64 = self._method_owner_index⁅self.owner_bucket(owner)⁆
        if owner_slot < 0 {
            return -1
        }
        let slot: usize = owner_slot as usize
        if slot >= self._method_owner_tables.length() {
            return -1
        }
        return self._method_owner_tables⁅slot⁆.lookup(name)
    }

    micro same_impl_scope(self, left: ValkyrieFunctionSymbol, right: ValkyrieFunctionSymbol) -> bool {
        let a: i64 = self.impl_scope(left)
        let b: i64 = self.impl_scope(right)
        if a < 0 && b < 0 { return true }
        return a == b && left.module_index == right.module_index
    }

    micro impl_scope(self, item: ValkyrieFunctionSymbol) -> i64 {
        let module: ValkyrieModule = self._modules⁅item.module_index⁆
        let mut i: usize = 0
        while i < module.trait_impls.length() {
            let implementation: ValkyrieTraitImpl = module.trait_impls⁅i⁆
            let mut j: usize = 0
            while j < implementation.members.length() {
                if implementation.members⁅j⁆.index == item.function_index { return i as i64 }
                j = j + 1
            }
            i = i + 1
        }
        return -1
    }

    micro same_declaration_signature(mut self, left: ValkyrieFunctionSymbol, right: ValkyrieFunctionSymbol) -> bool {
        if left.namespace_name != right.namespace_name || left.owner_type != right.owner_type
            || left.has_self != right.has_self || left.param_types.length() != right.param_types.length()
            || left.type_parameters.length() != right.type_parameters.length()
            || !self.same_package(left.module_index, right.module_index) || !self.same_impl_scope(left, right) { return false }
        let a: ValkyrieFunction = self._modules⁅left.module_index⁆.functions⁅left.function_index⁆
        let b: ValkyrieFunction = self._modules⁅right.module_index⁆.functions⁅right.function_index⁆
        if b.is_lambda || !valkyrie_function_form_matches(a.form, b.form) { return false }
        if self.trait_member_template(left.module_index, left.function_index)
            || self.trait_member_template(right.module_index, right.function_index) { return false }
        let mut i: usize = 0
        while i < left.param_types.length() {
            if a.parameters⁅i⁆.is_mutable != b.parameters⁅i⁆.is_mutable
                || !self.same_signature_type(left.param_types⁅i⁆, right.param_types⁅i⁆, left, right) { return false }
            i = i + 1
        }
        return true
    }

    micro module_declares_name(self, module: ValkyrieModule, name: utf8) -> bool {
        let mut index: usize = 0
        while index < module.structures.length() {
            if module.structures⁅index⁆.name.name == name {
                return true
            }
            index = index + 1
        }
        index = 0
        while index < module.unites.length() {
            if module.unites⁅index⁆.name.name == name {
                return true
            }
            index = index + 1
        }
        index = 0
        while index < module.enum_declarations.length() {
            if module.enum_declarations⁅index⁆.name.name == name {
                return true
            }
            index = index + 1
        }
        index = 0
        while index < module.flag_declarations.length() {
            if module.flag_declarations⁅index⁆.name.name == name {
                return true
            }
            index = index + 1
        }
        index = 0
        while index < module.traits.length() {
            if module.traits⁅index⁆.name.name == name {
                return true
            }
            index = index + 1
        }
        index = 0
        while index < module.functions.length() {
            if module.functions⁅index⁆.name.name == name {
                return true
            }
            index = index + 1
        }
        index = 0
        while index < module.constants.length() {
            if module.constants⁅index⁆.name.name == name {
                return true
            }
            index = index + 1
        }
        return false
    }

    micro package_target_allowed(self, from_module: usize, target_module: usize) -> bool {
        if !self._package_scope.active {
            return true
        }
        if from_module >= self._unit_package_ids.length() || target_module >= self._unit_package_ids.length() {
            return false
        }
        return self._package_scope.allows(
            self._unit_package_ids⁅from_module⁆,
            self._unit_package_ids⁅target_module⁆)
    }

    micro import_target_exists(self, from_module: usize, local_path: utf8) -> bool {
        let target: ImportTarget = self.import_target(from_module, local_path)
        let path: utf8 = target.path
        let dot_index: i32 = valkyrie_last_separator_index(path)
        let mut target_namespace: utf8 = path
        let mut target_member: utf8 = ""
        if dot_index > 0 {
            target_namespace = path.slice(0, dot_index as usize)
            target_member = path.slice(dot_index as usize + 1, path.length() - dot_index as usize - 1)
        }
        let mut module_index: usize = 0
        while module_index < self._modules.length() {
            let module: ValkyrieModule = self._modules⁅module_index⁆
            let unit: ValkyrieSourceUnit = self._units⁅module_index⁆
            if unit.package_name == path || module.namespace_path == path {
                if self.import_selects(from_module, target, module_index) {
                    return true
                }
            }
            if module.namespace_path.starts_with(path ++ ".") {
                if self.import_selects(from_module, target, module_index) {
                    return true
                }
            }
            if target_member.length() > 0
                && (unit.package_name == target_namespace || module.namespace_path == target_namespace)
                && self.module_declares_name(module, target_member) {
                if self.import_selects(from_module, target, module_index) {
                    return true
                }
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
            if !self.import_target_exists(module_index, normalized) {
                self.fail_at_with_arguments(
                    Bind,
                    "valkyrie.bind.missing_dependency",
                    "",
                    [DiagnosticArgument { name: "path", value: item.path }],
                    module_index,
                    item.span
                )
                return
            }
            import_index = import_index + 1
        }
    }

    # ── 类型检查阶段 ──────────────────────────────────────────

    micro typecheck_all(mut self) -> unit {
        self._constant_names = ArrayList::new(0)
        self._constant_types = ArrayList::new(0)
        self.seed_package_bodies()
        if self._failed { return }
        self.publish_full_check_providers()
        let mut module_index: usize = 0
        while module_index < self._modules.length() && !self._failed {
            let module: ValkyrieModule = self._modules⁅module_index⁆
            self.select_source_body(module_index)
            self.begin_body_annotations()
            self.check_type_declarations(module_index)
            if self._failed {
                return
            }
            let mut constant_index: usize = 0
            while constant_index < module.constants.length() && !self._failed {
                let constant: ValkyrieConstant = module.constants⁅constant_index⁆
                self._current_locals.clear()
                self._current_type_parameters = []
                let mut declared: utf8 = valkyrie_trim_type_text(constant.ty)
                self.check_application_syntax(declared, module_index, None, constant.span)
                if self._failed { return }
                let mut init_type: utf8 = ""
                if constant.has_init && constant.init >= 0 {
                    init_type = self.check_with_hint(constant.init, declared)
                    if self._failed {
                        return
                    }
                }
                if !constant.has_type {
                    declared = init_type
                }
                else if constant.has_init {
                    if !self.compatible_checked(valkyrie_type_syntax(declared), self.checked_result(constant.init, init_type)) {
                        self.fail_at_with_arguments(
                            Typecheck,
                            "valkyrie.typecheck.constant_initialization_mismatch",
                            "",
                            [
                                DiagnosticArgument { name: "expected", value: declared },
                                DiagnosticArgument { name: "actual", value: init_type }
                            ],
                            module_index,
                            constant.span
                        )
                        return
                    }
                }
                let ns: utf8 = self.module_namespace(module_index)
                let full_name: utf8 = if ns.length() > 0 { ns ++ "." ++ constant.name.name } else { constant.name.name }
                self._constant_names.push(full_name)
                self._constant_types.push(declared)
                constant_index = constant_index + 1
            }
            if self._demand.root.is_none() {
                let mut function_index: usize = 0
                while function_index < module.functions.length() && !self._failed {
                    self.check_function(module_index, function_index)
                    function_index = function_index + 1
                }
            }
            self._annotations.push(self.current_annotations())
            module_index = module_index + 1
        }
        if self._stage_log { valkyrie_stage_trace("valkyrie.stage declarations.end roots={self._demand.roots.length()} types={self._hir_types.records.length()}") }
        self.check_pending_bodies()
        self._substitution = None
        self._hir_type_text_ids = ValkyrieNameTable::new(0)
        if !self._failed { self.check_application_fields() }
    }

    micro check_type_declarations(mut self, module_index: usize) -> unit {
        let module: ValkyrieModule = self._modules⁅module_index⁆
        let mut index: usize = 0
        while index < module.structures.length() {
            let item: ValkyrieStructure = module.structures⁅index⁆
            self._current_type_parameters = item.type_parameters
            let mut field_index: usize = 0
            while field_index < item.fields.length() {
                let field: ValkyrieField = item.fields⁅field_index⁆
                if field.ty.length() > 0 && !self.type_is_known(field.ty) {
                    self.fail_at_with_arguments(
                        Typecheck,
                        "valkyrie.typecheck.unknown_field_type",
                        "",
                        [DiagnosticArgument { name: "type", value: field.ty }],
                        module_index,
                        field.span
                    )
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
                        self.fail_at_with_arguments(
                            Typecheck,
                            "valkyrie.typecheck.enum_duplicate",
                            "",
                            [
                                DiagnosticArgument { name: "enum", value: item.name.name },
                                DiagnosticArgument { name: "variant", value: item.variants⁅variant_index⁆ }
                            ],
                            module_index,
                            item.span
                        )
                        return
                    }
                    previous = previous + 1
                }
                variant_index = variant_index + 1
            }
            enum_index = enum_index + 1
        }
        let mut unite_index: usize = 0
        while unite_index < module.unites.length() {
            let item: ValkyrieUnite = module.unites⁅unite_index⁆
            let mut variant_index: usize = 0
            while variant_index < item.variants.length() {
                let variant: ValkyrieVariant = item.variants⁅variant_index⁆
                let mut constructor_attr: i32 = -1
                let mut attr_index: usize = 0
                while attr_index < variant.attributes.length() {
                    if variant.attributes⁅attr_index⁆.name == "constructor" {
                        constructor_attr = attr_index as i32
                    }
                    attr_index = attr_index + 1
                }
                if constructor_attr >= 0 && (!variant.has_payload || variant.fields.length() == 0) {
                    let attr_span: ValkyrieSpan = variant.attributes⁅constructor_attr as usize⁆.span
                    self.fail_at_with_arguments(
                        Typecheck,
                        "valkyrie.typecheck.constructor_attr",
                        "",
                        [DiagnosticArgument { name: "variant", value: item.name.name ++ "." ++ variant.name }],
                        module_index,
                        attr_span
                    )
                    return
                }
                variant_index = variant_index + 1
            }
            unite_index = unite_index + 1
        }
        self._flags = self.check_flags(module_index, module)
    }

}
