namespace nyar.language.valkyrie;

using nyar.language.valkyrie;
using nyar;

using std.types::{Result, Option};
using std.diagnostic.{Diagnostic};
using std.collection::{ArrayList};
using std.io;
using std.data.text.{TextSource, new_syntax_tree_view, text_source_for_label};
using std.data.text.valkyrie;
using nyar.language.valkyrie.hir;
using nyar.language.valkyrie.type_table.{TypeTable, TypeRemap, type_table_for_module};
using nyar.language.valkyrie.mir;

# Valkyrie 编译器生产入口。
# 前端的真实执行链：解析 → 绑定/泛型/类型 → HIR → 私有 MIR（含结构验证）。
# 目标校验与机器发射单列；发射尚未实现时明确返回首个失败阶段，不伪造成功。

# 目标选择与可发射能力由目标服务判断，语言前端不维护机器目标字符串清单。

micro valkyrie_collect_exports(symbols: [ValkyrieFunctionSymbol]) -> [utf8] {
    let mut result: ArrayList<utf8> = ArrayList::new(0)
    let mut index: usize = 0
    while index < symbols.length() {
        if symbols⁅index⁆.is_exported {
            result.push(symbols⁅index⁆.symbol)
        }
        index = index + 1
    }
    return result.to_array()
}

micro valkyrie_stage_trace(message: utf8) -> unit {
    std.io.print_line(message)
}

micro valkyrie_run_frontend(units: [ValkyrieSourceUnit]) -> ValkyrieCompileResult {
    return valkyrie_run_frontend_with_target(units, None)
}

micro valkyrie_run_frontend_with_target(units: [ValkyrieSourceUnit], target_arch: Option<utf8>) -> ValkyrieCompileResult {
    let no_ids: [utf8] = []
    let no_edges: [ValkyriePackageEdge] = []
    return valkyrie_run_frontend_with_graph_target(units, no_ids, no_edges, false, target_arch)
}

micro valkyrie_run_frontend_with_graph(
    units: [ValkyrieSourceUnit],
    unit_package_ids: [utf8],
    package_edges: [ValkyriePackageEdge],
    stage_log: bool
) -> ValkyrieCompileResult {
    return valkyrie_run_frontend_with_graph_target(units, unit_package_ids, package_edges, stage_log, None)
}

micro valkyrie_run_frontend_with_graph_target(
    units: [ValkyrieSourceUnit],
    unit_package_ids: [utf8],
    package_edges: [ValkyriePackageEdge],
    stage_log: bool,
    target_arch: Option<utf8>
) -> ValkyrieCompileResult {
    return valkyrie_run_frontend_with_analysis_target(units, unit_package_ids, package_edges, stage_log, [], target_arch)
}

micro valkyrie_run_frontend_with_analysis(
    units: [ValkyrieSourceUnit], unit_package_ids: [utf8], package_edges: [ValkyriePackageEdge],
    stage_log: bool, extensions: [AnalysisExtension]
) -> ValkyrieCompileResult {
    return valkyrie_run_frontend_with_analysis_target(units, unit_package_ids, package_edges, stage_log, extensions, None)
}

micro valkyrie_diagnostic_failure(diagnostic: ValkyrieDiagnostic) -> ValkyrieCompileResult {
    return failed_compile_result(compile_error_with_owner(
        Parse,
        diagnostic.owner,
        diagnostic.code,
        diagnostic.message,
        diagnostic.arguments,
        diagnostic.path,
        diagnostic.span,
        diagnostic.line,
        diagnostic.column))
}

micro valkyrie_run_frontend_with_analysis_target(
    units: [ValkyrieSourceUnit], unit_package_ids: [utf8], package_edges: [ValkyriePackageEdge],
    stage_log: bool, extensions: [AnalysisExtension], target_arch: Option<utf8>
) -> ValkyrieCompileResult {
    if units.length() == 0 {
        return failed_compile_result(compile_error_with_owner(
            Parse,
            "nyar.language.valkyrie",
            "valkyrie.parse.no_sources",
            "",
            [],
            "",
            ValkyrieSpan { start: 0, stop: 0 },
            1,
            1))
    }

    let parse_started: i64 = if stage_log { std.io.monotonic() } else { 0 }
    if stage_log {
        valkyrie_stage_trace("valkyrie.stage parse.begin units={units.length()}")
    }
    let mut parsed_modules_list: ArrayList<ValkyrieModule> = ArrayList::new(units.length())
    let mut unit_index: usize = 0
    while unit_index < units.length() {
        let unit: ValkyrieSourceUnit = units⁅unit_index⁆
        let unit_label: utf8 = "nyar.language.valkyrie:" + unit.package_name + ":" + unit.path
        # 批编译快照身份由所有者包作用域与单元序号产生（非标签哈希/代次恒 0 自证）；
        # 初始修订代次取显式非零常量，后续编辑经 data_revision_advance 严格递增。
        let unit_snapshot: TextSource = text_source_for_owner(unit.package_name, unit_index, unit_label, valkyrie_batch_initial_generation(), unit.source)
        match parse_valkyrie_document(unit.path, unit_snapshot) {
            case Fine(document):
                match new_syntax_tree_view(document.cst, document.source) {
                    case Some(view):
                        # 目标 arch 由调用方显式传入；未传入时 match arch 给出精确 valkyrie.macro.missing_target 诊断，不硬编码目标。
                        let macro_result: ValkyrieMacroExpansion = valkyrie_macro_expand_for_target(view, target_arch)
                        if macro_result.diagnostics.length() > 0 {
                            let macro_error: Diagnostic = macro_result.diagnostics⁅0⁆
                            let mut byte_start: usize = macro_error.span.start
                            let mut byte_stop: usize = macro_error.span.end
                            let source_bytes: usize = unit.source.byte_length()
                            if byte_start > source_bytes { byte_start = source_bytes }
                            if byte_stop > source_bytes { byte_stop = source_bytes }
                            let scalar_start: usize = unit.source.byte_slice(0, byte_start).length()
                            let scalar_stop: usize = unit.source.byte_slice(0, byte_stop).length()
                            let macro_pos = valkyrie_position_at(unit.source, scalar_start)
                            return failed_compile_result(compile_error_with_owner(
                                Parse,
                                "nyar.language.valkyrie",
                                macro_error.code,
                                macro_error.message,
                                [],
                                unit.path,
                                ValkyrieSpan { start: scalar_start, stop: scalar_stop },
                                macro_pos.line,
                                macro_pos.column))
                        }
                        if macro_result.source_changed {
                            let expanded_snapshot: TextSource = text_source_for_owner(
                                unit.package_name, unit_index, unit_label,
                                valkyrie_batch_initial_generation(), macro_result.expanded_text)
                            match parse_valkyrie_document(unit.path, expanded_snapshot) {
                                case Fine(expanded_doc):
                                    parsed_modules_list.push(valkyrie_desugar_module_interpolations(expanded_doc.module))
                                case Partial(expanded_partial):
                                    return valkyrie_diagnostic_failure(expanded_partial.diagnostics⁅0⁆)
                                case Failed(expanded_failed):
                                    return valkyrie_diagnostic_failure(expanded_failed⁅0⁆)
                            }
                        } else {
                            parsed_modules_list.push(valkyrie_desugar_module_interpolations(document.module))
                        }
                    case None:
                        # 视图无法绑定到解析快照：不得跳过宏检查继续发布模块。
                        return failed_compile_result(compile_error_with_owner(
                            Parse,
                            "nyar.language.valkyrie",
                            "valkyrie.parse.view_unbound",
                            "syntax tree view could not bind to the parsed source snapshot",
                            [],
                            unit.path,
                            ValkyrieSpan { start: 0, stop: 0 },
                            1,
                            1))
                }
            case Partial(document):
                return valkyrie_diagnostic_failure(document.diagnostics⁅0⁆)
            case Failed(diagnostics):
                return valkyrie_diagnostic_failure(diagnostics⁅0⁆)
        }
        unit_index = unit_index + 1
    }

    let parsed_modules: [ValkyrieModule] = parsed_modules_list.to_array()
    if stage_log {
        valkyrie_stage_trace("valkyrie.stage parse.end {std.io.monotonic() - parse_started}ms units={parsed_modules.length()}")
    }
    return valkyrie_analyze_modules(units, parsed_modules, unit_package_ids, package_edges, stage_log, ValkyrieBodyDemand::all(), valkyrie_default_instance_budget(), valkyrie_default_application_budget(), extensions)
}

private micro mir_type_failure_span(analyzer: ValkyrieAnalyzer, failure: MirTypeFailure) -> ValkyrieSpan {
    let slot: usize = failure.declaration.value as usize
    let missing: ValkyrieSpan = ValkyrieSpan { start: 0, stop: 0 }
    if slot >= analyzer._type_entries.length() { return missing }
    let entry: ValkyrieTypeIndexEntry = analyzer._type_entries⁅slot⁆
    if entry.module_index != failure.module_index { return missing }
    let source: ValkyrieModule = analyzer._modules⁅entry.module_index⁆
    match entry.kind {
        case Structure: return source.structures⁅entry.decl_index⁆.span
        case Unite: return source.unites⁅entry.decl_index⁆.span
        case Enum: return source.enum_declarations⁅entry.decl_index⁆.span
        case Flag:
            let item: ValkyrieFlags = source.flag_declarations⁅entry.decl_index⁆
            if failure.member.is_some() && failure.member.unwrap() < item.members.length() {
                return item.members⁅failure.member.unwrap()⁆.span
            }
            return item.span
        else: return missing
    }
}

micro valkyrie_analyze_modules(
    units: [ValkyrieSourceUnit],
    parsed_modules: [ValkyrieModule],
    unit_package_ids: [utf8],
    package_edges: [ValkyriePackageEdge],
    stage_log: bool,
    demand: ValkyrieBodyDemand, instance_budget: usize, application_budget: usize, extensions: [AnalysisExtension]
) -> ValkyrieCompileResult {
    let mut analyzer: ValkyrieAnalyzer = ValkyrieAnalyzer::new(units, parsed_modules)
    analyzer._analysis.install_analysis(extensions)
    analyzer._demand = demand
    analyzer._instances.limit = instance_budget
    analyzer._applications.limit = application_budget
    analyzer._stage_log = stage_log
    analyzer.configure_package_graph(unit_package_ids, package_edges)
    let analyze_started: i64 = if stage_log { std.io.monotonic() } else { 0 }
    if stage_log {
        valkyrie_stage_trace("valkyrie.stage analyze.begin")
    }
    if !analyzer.analyze() {
        return failed_compile_result_with_stats(analyzer.error(), ValkyrieCompileStats {
            specialization_instances: analyzer.specialization_count(),
            specialization_reused: analyzer.specialization_reused(),
            specialization_touched_nodes: analyzer.specialization_touched_nodes(),
            specialization_map_slots: analyzer.specialization_map_slots()
        })
    }

    if stage_log {
        valkyrie_stage_trace("valkyrie.stage analyze.end {std.io.monotonic() - analyze_started}ms")
    }
    let hir_started: i64 = if stage_log { std.io.monotonic() } else { 0 }
    let hir_modules: [HirModule] = analyzer.build_hir_modules()
    if analyzer.failed() {
        return failed_compile_result_with_stats(analyzer.error(), ValkyrieCompileStats {
            specialization_instances: analyzer.specialization_count(),
            specialization_reused: analyzer.specialization_reused(),
            specialization_touched_nodes: analyzer.specialization_touched_nodes(),
            specialization_map_slots: analyzer.specialization_map_slots()
        })
    }
    if stage_log {
        valkyrie_stage_trace("valkyrie.stage hir.end {std.io.monotonic() - hir_started}ms modules={hir_modules.length()}")
    }
    let mir_started: i64 = if stage_log { std.io.monotonic() } else { 0 }
    # IR fragments refer to the defining input; they are not new source files.
    let mut owners: ArrayList<utf8> = ArrayList::new(hir_modules.length())
    let mut fragment: usize = 0
    while fragment < hir_modules.length() {
        owners.push(analyzer._unit_package_ids⁅hir_modules⁅fragment⁆.source_index⁆)
        fragment = fragment + 1
    }
    let module_package_ids: [utf8] = owners.to_array()
    let mut linked_types: TypeTable = type_table_for_module(analyzer._hir_types)
    let mut mir_modules_list: ArrayList<MirModule> = ArrayList::new(hir_modules.length())
    let mut hir_index: usize = 0
    while hir_index < hir_modules.length() {
        let outcome: MirLowerOutcome = mir_lower_hir_module(hir_modules⁅hir_index⁆, linked_types)
        if !outcome.ok {
            let source: utf8 = units⁅hir_modules⁅hir_index⁆.source_index⁆.source
            let path: utf8 = units⁅hir_modules⁅hir_index⁆.source_index⁆.path
            let position: TextPosition = valkyrie_position_at(source, outcome.error_span.start)
            let mut error: ValkyrieCompileError = compile_error_with_owner(
                Mir,
                "nyar.language.valkyrie",
                outcome.error_code,
                "",
                outcome.error_arguments,
                path,
                outcome.error_span,
                position.line,
                position.column)
            error.package_id = module_package_ids⁅hir_index⁆
            return failed_compile_result_with_stats(error, ValkyrieCompileStats {
                specialization_instances: analyzer.specialization_count(),
                specialization_reused: analyzer.specialization_reused(),
                specialization_touched_nodes: analyzer.specialization_touched_nodes(),
                specialization_map_slots: analyzer.specialization_map_slots()
            })
        }
        linked_types = outcome.module.type_table
        mir_modules_list.push(outcome.module)
        hir_index = hir_index + 1
    }

    let mut mapping: TypeRemap = TypeRemap::new(analyzer._hir_types, linked_types)
    let instances: [ValkyrieSpecializationRecord] = analyzer.export_instances(mapping)
    if analyzer.failed() { return failed_compile_result(analyzer.error()) }
    let applications: [TypeApplicationEvidence] = analyzer.export_type_applications(mapping)
    if analyzer.failed() { return failed_compile_result(analyzer.error()) }
    linked_types = mapping.destination
    # Publish the final table only after every module has contributed its
    # referenced types. Earlier table snapshots may have different buckets.
    let mut mir_lowered: [MirModule] = mir_modules_list.to_array()
    let mut m: usize = 0
    while m < mir_lowered.length() {
        let mut module: MirModule = mir_lowered⁅m⁆
        module.type_table = linked_types
        mir_lowered⁅m⁆ = module
        m = m + 1
    }
    let global_types: MirGlobalTypeSlots = match mir_collect_global_type_slots(mir_lowered, analyzer._type_entries.length()) {
        case Fine(slots): slots
        case Fail(failure):
            let index: usize = failure.module_index
            let span: ValkyrieSpan = mir_type_failure_span(analyzer, failure)
            let position: TextPosition = valkyrie_position_at(units⁅hir_modules⁅index⁆.source_index⁆.source, span.start)
            let mut error: ValkyrieCompileError = compile_error_with_owner(Mir, "nyar.language.valkyrie", failure.code, "",
                [DiagnosticArgument { name: "declaration", value: "{failure.declaration.value}" }],
                units⁅hir_modules⁅index⁆.source_index⁆.path, span, position.line, position.column)
            error.package_id = module_package_ids⁅index⁆
            return failed_compile_result_with_stats(error, ValkyrieCompileStats {
                specialization_instances: analyzer.specialization_count(),
                specialization_reused: analyzer.specialization_reused(),
                specialization_touched_nodes: analyzer.specialization_touched_nodes(),
                specialization_map_slots: analyzer.specialization_map_slots()
            })
    }
    let callables: MirCallableIndex = match mir_index_callables(mir_lowered) {
        case Fine(bound): bound
        case Fail(error):
            return failed_compile_result(compile_error_with_owner(Mir, "nyar.language.valkyrie", error.code, "",
                error.arguments, "", ValkyrieSpan { start: 0, stop: 0 }, 1, 1))
    }
    let mut verify_index: usize = 0
    while verify_index < mir_lowered.length() {
        let verify_module: MirModule = mir_lowered⁅verify_index⁆
        let mut verify_function_index: usize = 0
        while verify_function_index < verify_module.functions.length() {
            let function: MirFunction = verify_module.functions⁅verify_function_index⁆
            let type_failure: MirVerifyFailure = mir_verify_linked(function, linked_types, callables, global_types)
            if type_failure.code.length() > 0 {
                let path: utf8 = units⁅hir_modules⁅verify_index⁆.source_index⁆.path
                let position: TextPosition = valkyrie_position_at(units⁅hir_modules⁅verify_index⁆.source_index⁆.source, type_failure.span.start)
                let mut error: ValkyrieCompileError = compile_error_with_owner(
                    Mir,
                    "nyar.language.valkyrie",
                    type_failure.code,
                    "",
                    type_failure.arguments,
                    path,
                    type_failure.span,
                    position.line,
                    position.column)
                error.package_id = module_package_ids⁅verify_index⁆
                return failed_compile_result_with_stats(error, ValkyrieCompileStats {
                    specialization_instances: analyzer.specialization_count(),
                    specialization_reused: analyzer.specialization_reused(),
                    specialization_touched_nodes: analyzer.specialization_touched_nodes(),
                    specialization_map_slots: analyzer.specialization_map_slots()
                })
            }
            verify_function_index = verify_function_index + 1
        }
        verify_index = verify_index + 1
    }
    if stage_log {
        valkyrie_stage_trace("valkyrie.stage mir.end {std.io.monotonic() - mir_started}ms modules={mir_modules_list.length()}")
    }
    let mir_modules: [MirModule] = mir_lowered
    let exported: [utf8] = valkyrie_collect_exports(analyzer.symbols())
    return ValkyrieCompileResult {
        origins: analyzer.declaration_origins(),
        success: true,
        stage: Complete,
        error: empty_compile_error(),
        parsed_modules: parsed_modules,
        module_package_ids: module_package_ids,
        hir_modules: hir_modules,
        mir_modules: mir_modules,
        exported_symbols: exported,
        provider_candidates: analyzer._closed_providers.to_array(),
        type_hosts: analyzer._type_hosts,
        instances: instances,
        type_applications: applications,
        stats: ValkyrieCompileStats {
            specialization_instances: analyzer.specialization_count(),
            specialization_reused: analyzer.specialization_reused(),
            specialization_touched_nodes: analyzer.specialization_touched_nodes(),
            specialization_map_slots: analyzer.specialization_map_slots()
        }
    }
}

micro valkyrie_collect_locale_references(
    units: [ValkyrieSourceUnit],
    modules: [ValkyrieModule]
) -> [LocaleReference] {
    let mut references: ArrayList<LocaleReference> = ArrayList::new(0)
    let mut module_index: usize = 0
    while module_index < modules.length() {
        let module: ValkyrieModule = modules⁅module_index⁆
        let path: utf8 = if module_index < units.length() { units⁅module_index⁆.path } else { module.path }
        let mut expr_index: usize = 0
        while expr_index < module.expressions.length() {
            match module.expressions⁅expr_index⁆.kind {
                case LocaleRef { key, arguments }:
                    references.push(LocaleReference {
                        key: key,
                        argument_count: arguments.length(),
                        dynamic: false,
                        path: path
                    })
                else:
                    ()
            }
            expr_index = expr_index + 1
        }
        module_index = module_index + 1
    }
    return references.to_array()
}

# 带 Locale Space 校验的前端入口：资源键、参数数量与冲突按独立空间检查，
# 不依赖 Name Space 或 Type Space 的绑定结果。
micro valkyrie_run_frontend_with_locale(
    units: [ValkyrieSourceUnit],
    resources: [LocaleResource],
    language: utf8
) -> ValkyrieCompileResult {
    let frontend: ValkyrieCompileResult = valkyrie_run_frontend(units)
    if !frontend.success {
        return frontend
    }
    let references: [LocaleReference] = valkyrie_collect_locale_references(units, frontend.parsed_modules)
    let validation: LocaleValidation = locale_validate(resources, language, references)
    if !validation.ok {
        let mut code: utf8 = "valkyrie.locale.invalid"
        let mut arguments: [DiagnosticArgument] = [
            DiagnosticArgument { name: "language", value: language }
        ]
        if validation.conflicts.length() > 0 {
            code = "valkyrie.locale.key_conflict"
            arguments = [DiagnosticArgument { name: "key", value: validation.conflicts⁅0⁆.key }]
        }
        else if validation.missing_keys.length() > 0 {
            code = "valkyrie.locale.missing_key"
            arguments = [DiagnosticArgument { name: "key", value: validation.missing_keys⁅0⁆ }]
        }
        else if validation.argument_errors.length() > 0 {
            code = "valkyrie.locale.argument_error"
            arguments = [DiagnosticArgument { name: "detail", value: validation.argument_errors⁅0⁆ }]
        }
        return failed_compile_result(compile_error_with_owner(
            Locale,
            "nyar.language.valkyrie",
            code,
            "",
            arguments,
            "",
            ValkyrieSpan { start: 0, stop: 0 },
            1,
            1))
    }
    return frontend
}


micro valkyrie_batch_initial_generation() -> usize {
    return 1
}
