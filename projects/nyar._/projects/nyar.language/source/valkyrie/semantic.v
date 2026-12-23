namespace nyar.language.valkyrie;

using nyar.language.valkyrie;

using std.collection::{ArrayList};
using std.io;
using std.data.text.valkyrie;
using std.text::{Utf8Builder};
using nyar.language.valkyrie.hir;

# Valkyrie 语义分析：跨包符号绑定、泛型实例化、类型检查与 HIR 构造。
# 每个失败仅记录首个诊断；调用方按 stage 判断失败归因。

class ValkyrieAnalyzer {
    # 模块、源码单元与符号表使用可变长容器：特化追加为摊还 O(1)，
    # 避免每新增一个泛型实例就整表复制（O(N²) 内存与时间）。
    _units: ArrayList<ValkyrieSourceUnit>
    # 每个源码单元所属的包实例身份与显式依赖边；为空表示未提供工程图。
    _unit_package_ids: ArrayList<utf8>
    _package_edges: ArrayList<ValkyriePackageEdge>
    _package_edge_index: ValkyrieNameTable
    _package_graph_active: bool
    _modules: ArrayList<ValkyrieModule>
    # 特化模块的调用方作用域模块下标（原始模块为 -1），用于解析调用方可见的类型。
    _specialized_scope: ArrayList<i32>
    _symbols: ArrayList<ValkyrieFunctionSymbol>
    _symbol_index: ValkyrieNameTable
    _symbol_next: ArrayList<i64>
    _symbol_full_index: ValkyrieNameTable
    _symbol_full_next: ArrayList<i64>
    # 符号来源索引：按模块直接索引函数槽位（模块序号 → 函数序号 → 符号下标），
    # 不再把 (模块, 函数) 拼成字符串键。
    _module_function_symbols: ArrayList<[i32]>
    # 方法候选索引：所有者键 → 该所有者下的成员名表（成员名 → 符号下标链），
    # 两级结构键替代 `owner_key#name` 拼接文本，避免按短名扫描全部同名方法。
    _method_entries: [i32]
    _method_owner_index: ValkyrieNameTable
    _method_owner_tables: [ValkyrieNameTable]
    _method_next: [i64]
    _annotations: ArrayList<ValkyrieModuleAnnotation>
    _failed: bool
    _error: ValkyrieCompileError
    _current_module: usize
    _current_function: usize
    _current_return_type: utf8
    _current_owner_type: utf8
    _current_type_parameters: [utf8]
    _current_locals: ArrayList<ValkyrieLocal>
    _current_loop_depth: i32
    _current_has_return: bool
    _expr_types: [utf8]
    _call_symbols: [utf8]
    _call_declarations: [i32]
    _call_synthetic: [ProviderOperation]
    _variant_types: [utf8]
    _variant_names: [utf8]
    _pattern_types: [utf8]
    _method_receivers: [i32]
    _constant_names: ArrayList<utf8>
    _constant_types: ArrayList<utf8>
    _constructor_variants: ArrayList<utf8>
    _constructor_variant_index: ValkyrieNameTable
    _alias_names: ArrayList<utf8>
    _alias_targets: ArrayList<utf8>
    # 每条别名的声明模块与同短名链条：别名按声明身份解析，不再全局按短名取第一条。
    _alias_modules: ArrayList<usize>
    _alias_next: ArrayList<i64>
    _alias_index: ValkyrieNameTable
    _expected_type_hint: utf8
    # 泛型特化实例总数、重复命中次数与上限，防止无限实例生成。
    _specialization_count: usize
    _specialization_reused: usize
    # 特化实例身份索引：声明身份与完整类型实参 → 已生成符号下标。
    _specialization_index: ArrayList<SpecializationInstanceEntry>
    # 特化工作量计数：实际触及的 AST 节点数与稀疏映射槽总数。
    _specialization_touched_nodes: usize
    _specialization_map_slots: usize
    # 特化证据链：每个新实例记录来源、泛型实参、约束与候选实现。
    _specialization_records: ArrayList<ValkyrieSpecializationRecord>
    # 类型声明索引：短名链式查找结构体/联合/枚举/flags/trait 声明。
    _type_entries: [ValkyrieTypeIndexEntry]
    _type_index: ValkyrieNameTable
    _type_next: [i64]
    # 自举身份表：键是 `[primitive]` 声明的规范身份，不是短名集合。
    _primitive_entries: ArrayList<ValkyriePrimitiveEntry>
    _primitive_identity_index: ValkyrieNameTable
    # 主机合同提供者：候选收集表登记合同声明→全部实现候选（收集期不选胜者），
    # 成功绑定表与冲突集表由目标决议落账；决议结果 unite ProviderResolution 三态互斥。
    # 不再以「合同符号 → 提供者符号」的字符串名表索引 provider（Task 2：发射前无字符串身份）。
    _provider_candidates: ArrayList<ProviderCandidate>
    _provider_bindings: ArrayList<ProviderBinding>
    _provider_conflicts: ArrayList<ProviderConflictSet>
    # 变体索引：变体名 → 联合声明与变体位置链。
    _variant_entries: [ValkyrieVariantIndexEntry]
    _variant_index: ValkyrieNameTable
    _variant_next: [i64]
    # 枚举成员索引：成员名 → 枚举声明与模块；短名成员解析按名命中。
    _enum_variant_entries: [ValkyrieVariantIndexEntry]
    _enum_variant_index: ValkyrieNameTable
    _enum_variant_next: [i64]
    # trait 实现索引：所有者类型键 → 实现声明链。
    _impl_entries: [ValkyrieTraitImplIndexEntry]
    _impl_owner_index: ValkyrieNameTable
    _impl_next: [i64]
    # 主空间 `namespace!`：每个命名空间至多一个主空间文件，其普通 `using` 对该命名空间的所有文件共享。
    _primary_module_index: ValkyrieNameTable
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
}

imply ValkyrieAnalyzer {
    micro new(units: [ValkyrieSourceUnit], modules: [ValkyrieModule]) -> Self {
        let mut unit_list: ArrayList<ValkyrieSourceUnit> = ArrayList::new(units.length())
        let mut unit_index: usize = 0
        while unit_index < units.length() {
            unit_list.push(units⁅unit_index⁆)
            unit_index = unit_index + 1
        }
        let mut module_list: ArrayList<ValkyrieModule> = ArrayList::new(modules.length())
        let mut module_index: usize = 0
        while module_index < modules.length() {
            module_list.push(modules⁅module_index⁆)
            module_index = module_index + 1
        }
        let mut unit_package_ids: ArrayList<utf8> = ArrayList::new(units.length())
        let mut unit_id_index: usize = 0
        while unit_id_index < units.length() {
            unit_package_ids.push("")
            unit_id_index = unit_id_index + 1
        }
        let mut specialized_scope: ArrayList<i32> = ArrayList::new(modules.length())
        let mut scope_index: usize = 0
        while scope_index < modules.length() {
            specialized_scope.push(-1)
            scope_index = scope_index + 1
        }
        return ValkyrieAnalyzer {
            _units: unit_list,
            _unit_package_ids: unit_package_ids,
            _package_edges: ArrayList::new(0),
            _package_edge_index: ValkyrieNameTable::new(0),
            _package_graph_active: false,
            _modules: module_list,
            _specialized_scope: specialized_scope,
            _symbols: ArrayList::new(0),
            _symbol_index: ValkyrieNameTable::new(0),
            _symbol_next: ArrayList::new(0),
            _symbol_full_index: ValkyrieNameTable::new(0),
            _symbol_full_next: ArrayList::new(0),
            _module_function_symbols: ArrayList::new(0),
            _method_entries: [],
            _method_owner_index: ValkyrieNameTable::new(0),
            _method_owner_tables: [],
            _method_next: [],
            _annotations: ArrayList::new(0),
            _failed: false,
            _error: empty_compile_error(),
            _current_module: 0,
            _current_function: 0,
            _current_return_type: "unit",
            _current_owner_type: "",
            _current_type_parameters: [],
            _current_locals: ArrayList::new(0),
            _current_loop_depth: 0,
            _current_has_return: false,
            _expr_types: [],
            _call_symbols: [],
            _call_declarations: [],
            _call_synthetic: [],
            _variant_types: [],
            _variant_names: [],
            _pattern_types: [],
            _method_receivers: [],
            _constant_names: ArrayList::new(0),
            _constant_types: ArrayList::new(0),
            _constructor_variants: ArrayList::new(0),
            _constructor_variant_index: ValkyrieNameTable::new(0),
            _alias_names: ArrayList::new(0),
            _alias_targets: ArrayList::new(0),
            _alias_modules: ArrayList::new(0),
            _alias_next: ArrayList::new(0),
            _alias_index: ValkyrieNameTable::new(0),
            _expected_type_hint: "",
            _specialization_count: 0,
            _specialization_reused: 0,
            _specialization_index: ArrayList<SpecializationInstanceEntry>::new(16),
            _specialization_touched_nodes: 0,
            _specialization_map_slots: 0,
            _specialization_records: ArrayList::new(0),
            _type_entries: [],
            _type_index: ValkyrieNameTable::new(0),
            _type_next: [],
            _primitive_entries: ArrayList::new(0),
            _primitive_identity_index: ValkyrieNameTable::new(0),
            _provider_candidates: ArrayList<ProviderCandidate>::new(0),
            _provider_bindings: ArrayList<ProviderBinding>::new(0),
            _provider_conflicts: ArrayList<ProviderConflictSet>::new(0),
            _variant_entries: [],
            _variant_index: ValkyrieNameTable::new(0),
            _variant_next: [],
            _enum_variant_entries: [],
            _enum_variant_index: ValkyrieNameTable::new(0),
            _enum_variant_next: [],
            _impl_entries: [],
            _impl_owner_index: ValkyrieNameTable::new(0),
            _impl_next: [],
            _primary_module_index: ValkyrieNameTable::new(0),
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
            _stage_log: false
        }
    }

    # 局部变量快照恢复：块/分支作用域退出时还原外层绑定。
    micro restore_locals(mut self, snapshot: [ValkyrieLocal]) -> unit {
        let mut restored: ArrayList<ValkyrieLocal> = ArrayList::new(snapshot.length())
        let mut index: usize = 0
        while index < snapshot.length() {
            restored.push(snapshot⁅index⁆)
            index = index + 1
        }
        self._current_locals = restored
    }

    # 调用声明槽位初始化：每个表达式槽先标记为未绑定（-1），由 Binder 决议后写入声明身份。
    micro make_unbound_declaration_ids(self, count: usize) -> [i32] {
        let mut ids: ArrayList<i32> = ArrayList::new(count)
        let mut index: usize = 0
        while index < count {
            ids.push(-1)
            index = index + 1
        }
        return ids.to_array()
    }

    # 合成操作默认值：每个表达式槽预置结构化 `NoProvider`，仅合成调用点在绑定期改写为具体操作。
    micro make_no_provider_ops(self, count: usize) -> [ProviderOperation] {
        let mut ops: ArrayList<ProviderOperation> = ArrayList::new(count)
        let mut index: usize = 0
        while index < count {
            ops.push(NoProvider)
            index = index + 1
        }
        return ops.to_array()
    }

    # 主空间：每个命名空间至多一个 `namespace!` 文件；重复声明结构化失败。
    micro collect_primary_namespaces(mut self) -> bool {
        let mut table: ValkyrieNameTable = ValkyrieNameTable::new(0)
        let mut module_index: usize = 0
        while module_index < self._modules.length() {
            let module: ValkyrieModule = self._modules⁅module_index⁆
            if module.is_primary_namespace {
                let key: utf8 = valkyrie_normalize_separators(module.namespace_path)
                if table.lookup(key) >= 0 {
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
                let normalized_path: utf8 = valkyrie_normalize_separators(item.path)
                let last_path: utf8 = valkyrie_last_segment_after_dot(normalized_path)
                let short_name: utf8 = if item.alias.length() > 0 { item.alias } else { last_path }
                let entry_index: i64 = entries.length() as i64
                entries.push(ValkyrieImportIndexEntry {
                    path: normalized_path,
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
        let shared: i64 = self._primary_module_index.lookup(valkyrie_normalize_separators(ns))
        if shared < 0 || shared as usize == module_index {
            return -1
        }
        return shared
    }

    micro clear_expected_type_hint(mut self) -> unit {
        let empty_hint: utf8 = ""
        self._expected_type_hint = empty_hint
    }

    # 注入工程会话的包实例身份与显式依赖边；未提供时保留单工程兼容路径。
    micro configure_package_graph(
        mut self,
        unit_package_ids: [utf8],
        edges: [ValkyriePackageEdge]
    ) -> unit {
        let mut index: usize = 0
        while index < unit_package_ids.length() && index < self._unit_package_ids.length() {
            self._unit_package_ids⁅index⁆ = unit_package_ids⁅index⁆
            index = index + 1
        }
        self._package_edges = ArrayList::new(edges.length())
        let mut edge_table: ValkyrieNameTable = ValkyrieNameTable::new(edges.length())
        let mut edge_index: usize = 0
        while edge_index < edges.length() {
            let edge: ValkyriePackageEdge = edges⁅edge_index⁆
            self._package_edges.push(edge)
            if edge.from_id.length() > 0 && edge.to_id.length() > 0 {
                edge_table = edge_table.insert(edge.from_id ++ "|" ++ edge.to_id, 1)
            }
            edge_index = edge_index + 1
        }
        self._package_edge_index = edge_table
        # 只要调用方提供了包实例 ID，就视为已提供工程包图；零条边表示互不可见。
        self._package_graph_active = unit_package_ids.length() > 0
    }

    micro package_edge_allows(self, from_id: utf8, to_id: utf8) -> bool {
        if from_id.length() == 0 || to_id.length() == 0 {
            return false
        }
        if from_id == to_id {
            return true
        }
        return self._package_edge_index.lookup(from_id ++ "|" ++ to_id) >= 0
    }

    micro failed(self) -> bool {
        return self._failed
    }

    micro error(self) -> ValkyrieCompileError {
        return self._error
    }

    micro modules(self) -> [ValkyrieModule] {
        return self._modules.to_array()
    }

    micro symbols(self) -> [ValkyrieFunctionSymbol] {
        return self._symbols.to_array()
    }

    micro annotations(self) -> [ValkyrieModuleAnnotation] {
        return self._annotations.to_array()
    }

    micro specialization_count(self) -> usize {
        return self._specialization_count
    }

    micro specialization_records(self) -> [ValkyrieSpecializationRecord] {
        return self._specialization_records.to_array()
    }

    micro specialization_reused(self) -> usize {
        return self._specialization_reused
    }

    micro specialization_touched_nodes(self) -> usize {
        return self._specialization_touched_nodes
    }

    micro specialization_map_slots(self) -> usize {
        return self._specialization_map_slots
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
        self._failed = true
    }

    micro collect_constructor_variant_names(mut self) -> unit {
        let mut names: ArrayList<utf8> = ArrayList::new(0)
        let mut name_table: ValkyrieNameTable = ValkyrieNameTable::new(0)
        let mut module_index: usize = 0
        while module_index < self._modules.length() {
            let module: ValkyrieModule = self._modules⁅module_index⁆
            let mut unite_index: usize = 0
            while unite_index < module.unites.length() {
                let item: ValkyrieUnite = module.unites⁅unite_index⁆
                let mut variant_index: usize = 0
                while variant_index < item.variants.length() {
                    let variant: ValkyrieVariant = item.variants⁅variant_index⁆
                    if self.variant_has_constructor(variant)
                        && name_table.lookup(variant.name) < 0 {
                        names.push(variant.name)
                        name_table = name_table.insert(variant.name, 1)
                    }
                    variant_index = variant_index + 1
                }
                unite_index = unite_index + 1
            }
            module_index = module_index + 1
        }
        self._constructor_variants = names
        self._constructor_variant_index = name_table
    }

    micro collect_alias_targets(mut self) -> unit {
        let mut names: ArrayList<utf8> = ArrayList::new(0)
        let mut targets: ArrayList<utf8> = ArrayList::new(0)
        let mut alias_modules: ArrayList<usize> = ArrayList::new(0)
        let mut alias_next: ArrayList<i64> = ArrayList::new(0)
        let mut alias_table: ValkyrieNameTable = ValkyrieNameTable::new(0)
        let mut module_index: usize = 0
        while module_index < self._modules.length() {
            let module: ValkyrieModule = self._modules⁅module_index⁆
            let mut structure_index: usize = 0
            while structure_index < module.structures.length() {
                let item: ValkyrieStructure = module.structures⁅structure_index⁆
                if item.fields.length() == 1 && item.fields⁅0⁆.name == "target" {
                    let alias_name: utf8 = valkyrie_type_last_segment(valkyrie_type_base(item.name.name))
                    let target: utf8 = valkyrie_trim_type_text(item.fields⁅0⁆.ty)
                    if alias_name.length() > 0 && target.length() > 0 && target != alias_name {
                        let previous: i64 = alias_table.lookup(alias_name)
                        let slot: i64 = names.length() as i64
                        names.push(alias_name)
                        targets.push(target)
                        alias_modules.push(module_index)
                        alias_next.push(previous)
                        alias_table = alias_table.insert(alias_name, slot)
                    }
                }
                structure_index = structure_index + 1
            }
            module_index = module_index + 1
        }
        self._alias_names = names
        self._alias_targets = targets
        self._alias_modules = alias_modules
        self._alias_next = alias_next
        self._alias_index = alias_table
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
                    kind: 0 as i32,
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
                    kind: 1 as i32,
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
                    kind: 2 as i32,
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
                    kind: 3 as i32,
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
                    kind: 4 as i32,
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

    # 自举 primitive 分类只读规范身份，不按短名拼写分派。
    micro primitive_kind_for_identity(self, identity: utf8) -> i32 {
        if identity == "std.primitive.i8" || identity == "std.primitive.i16"
            || identity == "std.primitive.i32" || identity == "std.primitive.i64"
            || identity == "std.primitive.i128" || identity == "std.primitive.u8"
            || identity == "std.primitive.u16" || identity == "std.primitive.u32"
            || identity == "std.primitive.u64" || identity == "std.primitive.u128" {
            return 1
        }
        if identity == "std.primitive.f32" || identity == "std.primitive.f64"
            || identity == "std.primitive.f128" {
            return 2
        }
        if identity == "std.primitive.bool" { return 3 }
        if identity == "std.text.char" { return 4 }
        if identity == "std.text.text" || identity == "std.text.utf8" || identity == "std.text.utf16"
            || identity == "std.text.Utf8Text" || identity == "std.text.Utf16Text" {
            return 5
        }
        if identity == "std.primitive.unit" { return 6 }
        if identity == "std.primitive.void" { return 7 }
        if identity == "std.primitive.any" { return 8 }
        if identity == "std.primitive.null" { return 10 }
        return 0
    }

    # 声明索引阶段消费 `[primitive]` 注解：以注解的规范身份登记，
    # 并校验身份与声明所在命名空间、实际名字一致，不一致即结构化失败。
    micro collect_primitive_declarations(mut self) -> unit {
        let mut entries: ArrayList<ValkyriePrimitiveEntry> = ArrayList::new(0)
        let mut identity_table: ValkyrieNameTable = ValkyrieNameTable::new(0)
        # §4.2 自举最小身份集合：std 尚不可见时也要按规范身份识别底层类型。
        let bootstrap: [utf8] = [
            "std.primitive.i8", "std.primitive.i16", "std.primitive.i32",
            "std.primitive.i64", "std.primitive.i128", "std.primitive.u8",
            "std.primitive.u16", "std.primitive.u32", "std.primitive.u64",
            "std.primitive.u128", "std.primitive.f32", "std.primitive.f64",
            "std.primitive.f128", "std.primitive.bool", "std.text.char",
            "std.primitive.unit", "std.primitive.void", "std.primitive.any",
            "std.primitive.null", "std.text.text", "std.text.utf8", "std.text.utf16"
        ]
        let mut bootstrap_index: usize = 0
        while bootstrap_index < bootstrap.length() {
            let bootstrap_identity: utf8 = bootstrap⁅bootstrap_index⁆
            let bootstrap_slot: i64 = entries.length() as i64
            entries.push(ValkyriePrimitiveEntry {
                identity: bootstrap_identity,
                declaration_key: bootstrap_identity,
                name: valkyrie_type_last_segment(bootstrap_identity),
                kind: self.primitive_kind_for_identity(bootstrap_identity)
            })
            identity_table = identity_table.insert(bootstrap_identity, bootstrap_slot)
            bootstrap_index = bootstrap_index + 1
        }
        let mut module_index: usize = 0
        while module_index < self._modules.length() && !self._failed {
            let module: ValkyrieModule = self._modules⁅module_index⁆
            let module_ns: utf8 = valkyrie_normalize_separators(self.module_namespace(module_index))
            let mut structure_index: usize = 0
            while structure_index < module.structures.length() && !self._failed {
                let item: ValkyrieStructure = module.structures⁅structure_index⁆
                let mut attr_index: usize = 0
                while attr_index < item.attributes.length() && !self._failed {
                    let attr: ValkyrieAttribute = item.attributes⁅attr_index⁆
                    if attr.name == "primitive" {
                        if attr.arguments.length() != 1 || attr.arguments⁅0⁆.length() == 0 {
                            self.fail_at_with_arguments(
                                Bind,
                                "valkyrie.bind.primitive_identity_malformed",
                                "",
                                [DiagnosticArgument { name: "type", value: item.name.name }],
                                module_index,
                                item.span)
                            break
                        }
                        let identity: utf8 = valkyrie_normalize_separators(
                            valkyrie_trim_type_text(attr.arguments⁅0⁆))
                        let declaration_key: utf8 = module_ns ++ "." ++ item.name.name
                        # 文本声明的编码规范身份（§4.2/§5.4）与声明名不同，二者仍须落在同一命名空间。
                        let identity_declaration: utf8 = module_ns ++ "." ++ valkyrie_type_last_segment(identity)
                        let identity_matches: bool = identity == declaration_key
                            || (declaration_key == "std.text.Utf8Text" && identity == "std.text.utf8")
                            || (declaration_key == "std.text.Utf16Text" && identity == "std.text.utf16")
                        if !identity_matches && (identity_declaration != declaration_key) {
                            self.fail_at_with_arguments(
                                Bind,
                                "valkyrie.bind.primitive_identity_mismatch",
                                "",
                                [
                                    DiagnosticArgument { name: "identity", value: identity },
                                    DiagnosticArgument { name: "declaration", value: declaration_key }
                                ],
                                module_index,
                                item.span)
                            break
                        }
                        let kind: i32 = self.primitive_kind_for_identity(identity)
                        if kind == 0 {
                            self.fail_at_with_arguments(
                                Bind,
                                "valkyrie.bind.primitive_not_bootstrap",
                                "",
                                [DiagnosticArgument { name: "identity", value: identity }],
                                module_index,
                                item.span)
                            break
                        }
                        if identity_table.lookup(identity) >= 0 {
                            # 已有自举身份条目时不再重复登记。
                            attr_index = attr_index + 1
                            continue
                        }
                        let slot: i64 = entries.length() as i64
                        entries.push(ValkyriePrimitiveEntry {
                            identity: identity,
                            declaration_key: declaration_key,
                            name: item.name.name,
                            kind: kind
                        })
                        identity_table = identity_table.insert(identity, slot)
                    }
                    attr_index = attr_index + 1
                }
                structure_index = structure_index + 1
            }
            module_index = module_index + 1
        }
        self._primitive_entries = entries
        self._primitive_identity_index = identity_table
    }

    micro collect_trait_impls(mut self) -> unit {
        let mut entries: ArrayList<ValkyrieTraitImplIndexEntry> = ArrayList::new(0)
        let mut next_list: ArrayList<i64> = ArrayList::new(0)
        let mut index_table: ValkyrieNameTable = ValkyrieNameTable::new(0)
        let mut module_index: usize = 0
        while module_index < self._modules.length() {
            let module: ValkyrieModule = self._modules⁅module_index⁆
            let mut impl_index: usize = 0
            while impl_index < module.trait_impls.length() {
                let impl_item: ValkyrieTraitImpl = module.trait_impls⁅impl_index⁆
                let owner_key: utf8 = self.method_owner_key_resolved(self.qualify_type_identity(impl_item.owner_type, module_index, valkan_empty_strings(0)))
                let previous: i64 = index_table.lookup(owner_key)
                next_list.push(previous)
                let entry_index: usize = entries.length()
                entries.push(ValkyrieTraitImplIndexEntry {
                    module_index: module_index,
                    impl_index: impl_index
                })
                index_table = index_table.insert(owner_key, entry_index as i64)
                impl_index = impl_index + 1
            }
            module_index = module_index + 1
        }
        self._impl_entries = entries.to_array()
        self._impl_next = next_list.to_array()
        self._impl_owner_index = index_table
    }

    micro collect_variant_declarations(mut self) -> unit {
        let mut entries: ArrayList<ValkyrieVariantIndexEntry> = ArrayList::new(0)
        let mut next_list: ArrayList<i64> = ArrayList::new(0)
        let mut index_table: ValkyrieNameTable = ValkyrieNameTable::new(0)
        let mut enum_entries: ArrayList<ValkyrieVariantIndexEntry> = ArrayList::new(0)
        let mut enum_next_list: ArrayList<i64> = ArrayList::new(0)
        let mut enum_index_table: ValkyrieNameTable = ValkyrieNameTable::new(0)
        let mut module_index: usize = 0
        while module_index < self._modules.length() {
            let module: ValkyrieModule = self._modules⁅module_index⁆
            let mut unite_index: usize = 0
            while unite_index < module.unites.length() {
                let item: ValkyrieUnite = module.unites⁅unite_index⁆
                let mut variant_index: usize = 0
                while variant_index < item.variants.length() {
                    let variant: ValkyrieVariant = item.variants⁅variant_index⁆
                    let name: utf8 = variant.name
                    let previous: i64 = index_table.lookup(name)
                    next_list.push(previous)
                    let entry_index: usize = entries.length()
                    entries.push(ValkyrieVariantIndexEntry {
                        name: name,
                        module_index: module_index,
                        unite_index: unite_index,
                        variant_index: variant_index
                    })
                    index_table = index_table.insert(name, entry_index as i64)
                    variant_index = variant_index + 1
                }
                unite_index = unite_index + 1
            }
            let mut enum_index: usize = 0
            while enum_index < module.enum_declarations.length() {
                let item: ValkyrieEnum = module.enum_declarations⁅enum_index⁆
                let mut member_index: usize = 0
                while member_index < item.variants.length() {
                    let name: utf8 = item.variants⁅member_index⁆
                    let previous: i64 = enum_index_table.lookup(name)
                    enum_next_list.push(previous)
                    let entry_index: usize = enum_entries.length()
                    enum_entries.push(ValkyrieVariantIndexEntry {
                        name: name,
                        module_index: module_index,
                        unite_index: enum_index,
                        variant_index: member_index
                    })
                    enum_index_table = enum_index_table.insert(name, entry_index as i64)
                    member_index = member_index + 1
                }
                enum_index = enum_index + 1
            }
            module_index = module_index + 1
        }
        self._variant_entries = entries.to_array()
        self._variant_next = next_list.to_array()
        self._variant_index = index_table
        self._enum_variant_entries = enum_entries.to_array()
        self._enum_variant_next = enum_next_list.to_array()
        self._enum_variant_index = enum_index_table
    }

    # 收集期：只登记合同声明→实现候选的关系及来源，绝不选胜者、绝不判定冲突。
    # 同一合同的多平台实现全部保留；是否歧义由 provider_resolution 依本次查询判定。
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
                    if attr.name == "host_provider" && attr.arguments.length() > 0 {
                        let contract_symbol: utf8 = valkyrie_normalize_separators(attr.arguments⁅0⁆)
                        let contract_index: i32 = self.find_symbol_by_name(contract_symbol)
                        let provider_index: i32 = self.find_symbol_by_origin(module_index, function_index)
                        if contract_index >= 0 && provider_index >= 0 {
                            self._provider_candidates.push(ProviderCandidate {
                                contract: contract_index,
                                implementation: provider_index
                            })
                        }
                    }
                    attr_index = attr_index + 1
                }
                function_index = function_index + 1
            }
            module_index = module_index + 1
        }
    }

    # 目标决议：对给定合同声明，按已收集候选去重后产出互斥结局。重复到达同一实现不
    # 制造歧义；仅当存在两个以上不同适用实现才判定歧义并落全部冲突来源。结果按合同
    # 幂等缓存，消费者须穷尽 match unite，非 Selected 分支无法取出绑定引用。
    micro provider_resolution(self, contract_declaration: i32) -> ProviderResolution {
        if contract_declaration < 0 {
            return NoCandidate
        }
        let mut cached: usize = 0
        while cached < self._provider_bindings.length() {
            if self._provider_bindings⁅cached⁆.contract == contract_declaration {
                return Selected { binding: cached as i32 }
            }
            cached = cached + 1
        }
        let mut conflicted: usize = 0
        while conflicted < self._provider_conflicts.length() {
            if self._provider_conflicts⁅conflicted⁆.contract == contract_declaration {
                return Ambiguous { candidates: conflicted as i32 }
            }
            conflicted = conflicted + 1
        }
        let mut distinct: [i32] = []
        let mut winner_candidate: i32 = -1
        let mut cursor: usize = 0
        while cursor < self._provider_candidates.length() {
            let entry: ProviderCandidate = self._provider_candidates⁅cursor⁆
            if entry.contract == contract_declaration {
                let mut seen: bool = false
                let mut d: usize = 0
                while d < distinct.length() {
                    if distinct⁅d⁆ == entry.implementation {
                        seen = true
                        d = distinct.length()
                    }
                    d = d + 1
                }
                if !seen {
                    distinct.push(entry.implementation)
                    winner_candidate = cursor as i32
                }
            }
            cursor = cursor + 1
        }
        if distinct.length() == 0 {
            return NoCandidate
        }
        if distinct.length() == 1 {
            self._provider_bindings.push(ProviderBinding {
                contract: contract_declaration,
                candidate: winner_candidate,
                implementation: distinct⁅0⁆
            })
            let binding_id: i32 = (self._provider_bindings.length() - 1) as i32
            return Selected { binding: binding_id }
        }
        self._provider_conflicts.push(ProviderConflictSet {
            contract: contract_declaration,
            candidates: distinct
        })
        let conflict_id: i32 = (self._provider_conflicts.length() - 1) as i32
        return Ambiguous { candidates: conflict_id }
    }

    # Selected 分支从成功绑定表取实现声明下标（纯数组下标，越界为编译器内部引用错误）。
    micro provider_selected_implementation(self, binding: i32) -> i32 {
        if binding < 0 || (binding as usize) >= self._provider_bindings.length() {
            return -1
        }
        return self._provider_bindings⁅binding as usize⁆.implementation
    }

    micro analyze(mut self) -> bool {
        let t0: i64 = std.io.monotonic()
        if !self.collect_primary_namespaces() {
            return false
        }
        self.collect_import_index()
        self.collect_type_declarations()
        self.collect_primitive_declarations()
        self.collect_variant_declarations()
        self.collect_trait_impls()
        self.collect_constructor_variant_names()
        self.collect_alias_targets()
        if self._stage_log {
            std.io.print_line("valkyrie.stage collect_indexes {std.io.monotonic() - t0}ms")
        }
        let t1: i64 = std.io.monotonic()
        self.collect_symbols()
        if self._failed {
            return false
        }
        if self._stage_log {
            std.io.print_line("valkyrie.stage collect_symbols {std.io.monotonic() - t1}ms")
        }
        let t2: i64 = std.io.monotonic()
        self.collect_host_providers()
        if self._stage_log {
            std.io.print_line("valkyrie.stage collect_host {std.io.monotonic() - t2}ms")
        }
        let t3: i64 = std.io.monotonic()
        self.typecheck_all()
        if self._failed {
            return false
        }
        if self._stage_log {
            std.io.print_line("valkyrie.stage typecheck_all {std.io.monotonic() - t3}ms modules={self._modules.length()} types={self._prof_types_count} known={self._prof_known_count} call={self._prof_call_count} method={self._prof_method_count} const={self._prof_const_count} field={self._prof_field_count} struct={self._prof_struct_count} variant={self._prof_variant_count} candidate_visits={self._prof_candidate_visits} candidate_hits={self._prof_candidate_hits}")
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

    # 链接符号中的类型片段只保留稳定标识字符，避免标签集出现空白或分隔符。
    # 按字节扫描并写入构建器，避免逐码点切片与逐字符拼接的平方成本。
    micro overload_symbol_sanitize(self, text: utf8) -> utf8 {
        let bytes: usize = text.byte_length()
        let mut builder: Utf8Builder = Utf8Builder::new(bytes)
        let mut byte_index: usize = 0
        while byte_index < bytes {
            let byte: u8 = text.byte_at(byte_index)
            let replace: bool = byte == 38 || byte == 60 || byte == 62 || byte == 44
                || byte == 91 || byte == 93 || byte == 32 || byte == 46 || byte == 58
                || byte == 47 || byte == 92 || byte == 123 || byte == 125
                || byte == 9 || byte == 10 || byte == 13
            if replace {
                builder.append('_')
            }
            else {
                builder.append(text.character_at_byte(byte_index))
            }
            let width: usize = text.char_width_at(byte_index)
            if width == 0 {
                byte_index = byte_index + 1
            }
            else {
                byte_index = byte_index + width
            }
        }
        return builder.build()
    }

    # 过渡期重载合成名：元数前缀 + `#` 分隔的规范类型文本，保证不同签名不再拼出同一字符串
    # （旧方案把参数用 `_` 连接，`i64_i64` 结构与 `i64, i64` 双参数会碰撞）。
    # `#` 不可能出现在类型文本中（注释前缀），元数前缀消除参数个数歧义。
    # 最终身份归 DeclarationId/ItemInstanceId 直引迁移（S 组），届时本函数整体退场。
    micro overload_symbol(self, base_symbol: utf8, param_types: [utf8]) -> utf8 {
        let mut suffix: utf8 = "{param_types.length()}"
        let mut index: usize = 0
        while index < param_types.length() {
            suffix = suffix ++ "#" ++ valkyrie_trim_type_text(param_types⁅index⁆)
            index = index + 1
        }
        return base_symbol ++ "$ov" ++ suffix
    }

    micro collect_symbols(mut self) -> unit {
        # 第一遍只统计函数总数与基础符号重数；名称表取代线性查找。
        let mut function_total: usize = 0
        let mut pre_module: usize = 0
        while pre_module < self._modules.length() {
            function_total = function_total + self._modules⁅pre_module⁆.functions.length()
            pre_module = pre_module + 1
        }
        let mut base_counts: ValkyrieNameTable = ValkyrieNameTable::new(function_total)
        pre_module = 0
        while pre_module < self._modules.length() {
            let pre_functions: [ValkyrieFunction] = self._modules⁅pre_module⁆.functions
            let mut pre_function: usize = 0
            while pre_function < pre_functions.length() {
                let base: utf8 = self.function_base_symbol(pre_module, pre_function)
                let count: i64 = base_counts.lookup(base)
                if count >= 0 {
                    base_counts = base_counts.insert(base, count + 1)
                }
                else {
                    base_counts = base_counts.insert(base, 1)
                }
                pre_function = pre_function + 1
            }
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
                let base_symbol: utf8 = self.function_base_symbol(module_index, function_index)
                let mut symbol_name: utf8 = base_symbol
                let base_count: i64 = base_counts.lookup(base_symbol)
                let overloaded: bool = base_count > 1
                if overloaded {
                    symbol_name = self.overload_symbol(base_symbol, param_types)
                }
                let is_exported: bool = hir_function_is_exported(function_decl.attributes)
                # 只有同基础名重载才可能重复；唯一名跳过全表精确比对。
                if overloaded {
                    let existing: i32 = self.find_symbol_exact(symbol_name, param_types)
                    if existing >= 0 {
                        self.fail_at_with_arguments(
                            Bind,
                            "valkyrie.bind.duplicate_function",
                            "",
                            [DiagnosticArgument { name: "name", value: symbol_name }],
                            module_index,
                            function_decl.span
                        )
                        return
                    }
                }
                let mut type_params_list: ArrayList<utf8> = ArrayList::new(function_decl.type_parameters.length())
                let mut tp_index: usize = 0
                while tp_index < function_decl.type_parameters.length() {
                    type_params_list.push(function_decl.type_parameters⁅tp_index⁆)
                    tp_index = tp_index + 1
                }
                let owner_params: [utf8] = valkyrie_owner_type_parameters(function_decl.owner_type)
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
                let self_args: [utf8] = [qualified_owner_type]
                let mut qualified_param_types: ArrayList<utf8> = ArrayList::new(param_types.length())
                let mut qualified_param_index: usize = 0
                while qualified_param_index < param_types.length() {
                    let raw_param_type: utf8 = param_types⁅qualified_param_index⁆
                    let substituted_param_type: utf8 = if qualified_owner_type.length() > 0 {
                        valkyrie_substitute_type(raw_param_type, self_params, self_args)
                    }
                    else {
                        raw_param_type
                    }
                    qualified_param_types.push(self.qualify_type_identity(substituted_param_type, module_index, symbol_type_params))
                    qualified_param_index = qualified_param_index + 1
                }
                let raw_return_type: utf8 = valkyrie_trim_type_text(function_decl.return_type)
                let substituted_return_type: utf8 = if qualified_owner_type.length() > 0 {
                    valkyrie_substitute_type(raw_return_type, self_params, self_args)
                }
                else {
                    raw_return_type
                }
                let qualified_return_type: utf8 = self.qualify_type_identity(substituted_return_type, module_index, symbol_type_params)
                let mut provider_operation: ProviderOperation = NoProvider
                let mut pa: usize = 0
                while pa < function_decl.attributes.length() {
                    let pattr: ValkyrieAttribute = function_decl.attributes[pa]
                    if pattr.name == "x86_64_operator" && pattr.arguments.length() > 0 {
                        provider_operation = x64_provider_operation(pattr.arguments[0])
                    }
                    pa = pa + 1
                }
                symbols.push(ValkyrieFunctionSymbol {
                    declaration_id: symbols.length() as i32,
                    provider_operation: provider_operation,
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
        let mut full_next_list: ArrayList<i64> = ArrayList::new(symbol_count)
        let mut fill_index: usize = 0
        while fill_index < symbol_count {
            next_list.push(-1)
            full_next_list.push(-1)
            fill_index = fill_index + 1
        }
        let mut symbol_index: ValkyrieNameTable = ValkyrieNameTable::new(symbol_count)
        let mut symbol_full_index: ValkyrieNameTable = ValkyrieNameTable::new(symbol_count)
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
            next_list⁅index_cursor⁆ = previous_head
            symbol_index = symbol_index.insert(short_name, index_cursor as i64)
            let full_name: utf8 = self._symbols⁅index_cursor⁆.symbol
            let previous_full_head: i64 = symbol_full_index.lookup(full_name)
            full_next_list⁅index_cursor⁆ = previous_full_head
            symbol_full_index = symbol_full_index.insert(full_name, index_cursor as i64)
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
        self._symbol_full_index = symbol_full_index
        self._symbol_full_next = full_next_list
        self._module_function_symbols = module_function_symbols
        let mut method_entries: ArrayList<i32> = ArrayList::new(symbol_count)
        let mut method_next_list: ArrayList<i64> = ArrayList::new(symbol_count)
        let mut method_owner_index: ValkyrieNameTable = ValkyrieNameTable::new(symbol_count)
        let mut method_owner_tables: ArrayList<ValkyrieNameTable> = ArrayList::new(16)
        let mut method_cursor: usize = 0
        while method_cursor < symbol_count {
            let method_symbol: ValkyrieFunctionSymbol = self._symbols⁅method_cursor⁆
            let mut owner_key: utf8 = self.method_owner_key_resolved(method_symbol.owner_type)
            if owner_key.length() == 0 {
                owner_key = valkyrie_free_method_owner_key()
            }
            let mut owner_slot: i64 = method_owner_index.lookup(owner_key)
            if owner_slot < 0 {
                method_owner_tables.push(ValkyrieNameTable::new(4))
                owner_slot = method_owner_tables.length() as i64 - 1
                method_owner_index = method_owner_index.insert(owner_key, owner_slot)
            }
            let mut owner_table: ValkyrieNameTable = method_owner_tables.get((owner_slot + 1) as isize).unwrap()
            let previous: i64 = owner_table.lookup(method_symbol.name)
            method_next_list.push(previous)
            let entry_index: usize = method_entries.length()
            method_entries.push(method_cursor as i32)
            owner_table = owner_table.insert(method_symbol.name, entry_index as i64)
            method_owner_tables.set((owner_slot + 1) as isize, owner_table)
            method_cursor = method_cursor + 1
        }
        self._method_entries = method_entries.to_array()
        self._method_next = method_next_list.to_array()
        self._method_owner_index = method_owner_index
        self._method_owner_tables = method_owner_tables.to_array()
    }

    micro method_candidates_head(self, owner_key: utf8, name: utf8) -> i64 {
        let owner_slot: i64 = self._method_owner_index.lookup(owner_key)
        if owner_slot < 0 {
            return -1
        }
        let slot: usize = owner_slot as usize
        if slot >= self._method_owner_tables.length() {
            return -1
        }
        return self._method_owner_tables⁅slot⁆.lookup(name)
    }

    micro find_symbol_by_name(self, symbol: utf8) -> i32 {
        return self._symbol_full_index.lookup(symbol) as i32
    }

    micro find_symbol_exact(self, symbol: utf8, param_types: [utf8]) -> i32 {
        let mut cursor: i64 = self._symbol_full_index.lookup(symbol)
        while cursor >= 0 {
            let candidate: ValkyrieFunctionSymbol = self._symbols⁅cursor as usize⁆
            if candidate.symbol == symbol && candidate.param_types.length() == param_types.length() {
                let mut same: bool = true
                let mut param_index: usize = 0
                while param_index < param_types.length() {
                    if candidate.param_types⁅param_index⁆ != param_types⁅param_index⁆ {
                        same = false
                    }
                    param_index = param_index + 1
                }
                if same {
                    return cursor as i32
                }
            }
            cursor = self._symbol_full_next⁅cursor as usize⁆
        }
        return -1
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
        if !self._package_graph_active {
            return true
        }
        if from_module >= self._unit_package_ids.length() || target_module >= self._unit_package_ids.length() {
            return true
        }
        return self.package_edge_allows(
            self._unit_package_ids⁅from_module⁆,
            self._unit_package_ids⁅target_module⁆)
    }

    micro import_target_exists(self, from_module: usize, path: utf8) -> bool {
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
                if self.package_target_allowed(from_module, module_index) {
                    return true
                }
            }
            if module.namespace_path.starts_with(path ++ ".") {
                if self.package_target_allowed(from_module, module_index) {
                    return true
                }
            }
            if target_member.length() > 0
                && (unit.package_name == target_namespace || module.namespace_path == target_namespace)
                && self.module_declares_name(module, target_member) {
                if self.package_target_allowed(from_module, module_index) {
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
        let mut module_index: usize = 0
        while module_index < self._modules.length() && !self._failed {
            let module: ValkyrieModule = self._modules⁅module_index⁆
            let module_started: i64 = std.io.monotonic()
            self._current_module = module_index
            # 特化实例仍带未解析类型形参时不进入发射，跳过其函数体检查以控制自建成本。
            if module_index < self._specialized_scope.length()
                && self._specialized_scope⁅module_index⁆ >= 0
                && module.functions.length() == 1 {
                let specialized_decl: ValkyrieFunction = module.functions⁅0⁆
                if specialized_decl.type_parameters.length() > 0
                    || self.owner_has_unresolved_type_params(specialized_decl.owner_type) {
                    self._annotations.push(ValkyrieModuleAnnotation {
                        expr_types: [],
                        call_symbols: [],
                        call_declarations: [],
                        call_synthetic: [],
                        variant_types: [],
                        variant_names: [],
                        pattern_types: [],
                        method_receivers: []
                    })
                    module_index = module_index + 1
                    continue
                }
            }
            self._expr_types = valkan_empty_strings(module.expressions.length())
            self._call_symbols = valkan_empty_strings(module.expressions.length())
            self._call_declarations = self.make_unbound_declaration_ids(module.expressions.length())
            self._call_synthetic = self.make_no_provider_ops(module.expressions.length())
            self._variant_types = valkan_empty_strings(module.expressions.length())
            self._variant_names = valkan_empty_strings(module.expressions.length())
            self._pattern_types = valkan_empty_strings(module.patterns.length())
            self._method_receivers = valkan_filled_i32(module.expressions.length(), -1)
            self.check_type_declarations(module_index)
            if self._failed {
                return
            }
            let mut constant_index: usize = 0
            while constant_index < module.constants.length() && !self._failed {
                let constant: ValkyrieConstant = module.constants⁅constant_index⁆
                self._current_locals = ArrayList::new(0)
                self._current_type_parameters = []
                let mut declared: utf8 = valkyrie_trim_type_text(constant.ty)
                let mut init_type: utf8 = "unit"
                if constant.has_init && constant.init >= 0 {
                    init_type = self.check_expr(constant.init)
                    if self._failed {
                        return
                    }
                }
                if !constant.has_type {
                    declared = init_type
                }
                else if constant.has_init {
                    if !self.types_compatible(declared, init_type, constant.init) {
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
            let mut function_index: usize = 0
            while function_index < module.functions.length() && !self._failed {
                let function_started: i64 = std.io.monotonic()
                self.check_function(module_index, function_index)
                let function_ms: i64 = std.io.monotonic() - function_started
                if function_ms >= 5 {
                    let done_name: utf8 = module.functions⁅function_index⁆.name.name
                    if self._stage_log {
                        std.io.print_line("valkyrie.stage fnmod {module_index}/{function_index} {function_ms}ms {done_name}")
                    }
                }
                function_index = function_index + 1
            }
            self._annotations.push(ValkyrieModuleAnnotation {
                expr_types: self._expr_types,
                call_symbols: self._call_symbols,
                call_declarations: self._call_declarations,
                call_synthetic: self._call_synthetic,
                variant_types: self._variant_types,
                variant_names: self._variant_names,
                pattern_types: self._pattern_types,
                method_receivers: self._method_receivers
            })
            let module_ms: i64 = std.io.monotonic() - module_started
            if module_index % 20 == 0 || module_index >= 210 {
                if self._stage_log {
                    std.io.print_line("valkyrie.stage module {module_index}/{self._modules.length()} {module_ms}ms spec={self._specialization_count} types={self._prof_types_count} known={self._prof_known_count} call={self._prof_call_count} method={self._prof_method_count} const={self._prof_const_count} field={self._prof_field_count} struct={self._prof_struct_count} variant={self._prof_variant_count} {module.path}")
                }
            }
            module_index = module_index + 1
        }
        # 声明身份一致性断言（01 §4.17 第①步）：调用点身份所指的声明必须解析回同一调用拼写。
        # 只校验已选中声明的调用点；字符串操作码与未选中点身份为 -1，跳过。
        let mut assertion_module: usize = 0
        while assertion_module < self._annotations.length() {
            let annotation: ValkyrieModuleAnnotation = self._annotations⁅assertion_module⁆
            let mut call_index: usize = 0
            while call_index < annotation.call_symbols.length() {
                let declaration: i32 = annotation.call_declarations⁅call_index⁆
                if declaration >= 0 {
                    let declared: ValkyrieFunctionSymbol = self._symbols⁅declaration as usize⁆
                    let expected: utf8 = self.resolve_target_symbol(declared)
                    if expected != annotation.call_symbols⁅call_index⁆ {
                        self.fail_at_with_arguments(
                            Typecheck,
                            "valkyrie.internal.declaration_identity_mismatch",
                            "声明身份与调用拼写分裂：" ++ expected,
                            [DiagnosticArgument { name: "symbol", value: annotation.call_symbols⁅call_index⁆ }],
                            assertion_module,
                            ValkyrieSpan { start: 0, stop: 0 }
                        )
                        return
                    }
                }
                call_index = call_index + 1
            }
            assertion_module = assertion_module + 1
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
        let mut flag_index: usize = 0
        while flag_index < module.flag_declarations.length() {
            let item: ValkyrieFlags = module.flag_declarations⁅flag_index⁆
            let mut member_index: usize = 0
            while member_index < item.members.length() {
                let member: ValkyrieFlagMember = item.members⁅member_index⁆
                let mut previous: usize = 0
                while previous < member_index {
                    if item.members⁅previous⁆.name == member.name {
                        self.fail_at_with_arguments(
                            Typecheck,
                            "valkyrie.typecheck.flags_duplicate",
                            "",
                            [
                                DiagnosticArgument { name: "flags", value: item.name.name },
                                DiagnosticArgument { name: "member", value: member.name }
                            ],
                            module_index,
                            item.span
                        )
                        return
                    }
                    previous = previous + 1
                }
                if member.value_expr < 0 {
                    self.fail_at_with_arguments(
                        Typecheck,
                        "valkyrie.typecheck.flags_value_missing",
                        "",
                        [
                            DiagnosticArgument { name: "flags", value: item.name.name },
                            DiagnosticArgument { name: "member", value: member.name }
                        ],
                        module_index,
                        member.span
                    )
                    return
                }
                let value: i64 = valkyrie_flags_eval(module, item, member.value_expr, 0)
                if value < 0 {
                    self.fail_at_with_arguments(
                        Typecheck,
                        "valkyrie.typecheck.flags_value_invalid",
                        "",
                        [
                            DiagnosticArgument { name: "flags", value: item.name.name },
                            DiagnosticArgument { name: "member", value: member.name }
                        ],
                        module_index,
                        member.span
                    )
                    return
                }
                if value > 0 && (value & (value - (1 as i64))) == 0 {
                    let mut bit_previous: usize = 0
                    while bit_previous < member_index {
                        let previous_member: ValkyrieFlagMember = item.members⁅bit_previous⁆
                        if previous_member.value_expr >= 0 {
                            let previous_value: i64 = valkyrie_flags_eval(module, item, previous_member.value_expr, 0)
                            if previous_value == value {
                                self.fail_at_with_arguments(
                                    Typecheck,
                                    "valkyrie.typecheck.flags_duplicate_bit",
                                    "",
                                    [
                                        DiagnosticArgument { name: "flags", value: item.name.name },
                                        DiagnosticArgument { name: "member", value: member.name }
                                    ],
                                    module_index,
                                    member.span
                                )
                                return
                            }
                        }
                        bit_previous = bit_previous + 1
                    }
                }
                member_index = member_index + 1
            }
            flag_index = flag_index + 1
        }
    }

}
