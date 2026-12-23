namespace nyar.language.valkyrie;

using nyar.language.valkyrie;

using std.types::{Result};
using std.collection::{ArrayList};
using std.io;
using std.data.text.valkyrie;
using nyar.language.valkyrie.hir;
using nyar.language.valkyrie.mir;

# Valkyrie 编译器生产入口。
# 前端的真实执行链：解析 → 绑定/泛型/类型 → HIR → 私有 MIR（含结构验证）。
# 目标校验与机器发射单列；发射尚未实现时明确返回首个失败阶段，不伪造成功。

micro valkyrie_target_is_supported(target: utf8) -> bool {
    if target == "x86_64-pc-windows-msvc" || target == "x86_64-unknown-linux-gnu" {
        return true
    }
    if target == "wasm" || target == "wasm32-unknown-unknown-wasm" {
        return true
    }
    if target == "ovm" || target == "ovm-unknown-unknown" || target == "clr" || target == "jvm" {
        return true
    }
    return false
}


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

micro valkyrie_run_frontend(units: [ValkyrieSourceUnit]) -> ValkyrieCompileResult {
    let no_ids: [utf8] = []
    let no_edges: [ValkyriePackageEdge] = []
    return valkyrie_run_frontend_with_graph(units, no_ids, no_edges, false)
}

micro valkyrie_run_frontend_with_graph(
    units: [ValkyrieSourceUnit],
    unit_package_ids: [utf8],
    package_edges: [ValkyriePackageEdge],
    stage_log: bool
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

    let parse_started: i64 = std.io.monotonic()
    if stage_log {
        std.io.print_line("valkyrie.stage parse.begin units={units.length()}")
    }
    let mut parsed_modules_list: ArrayList<ValkyrieModule> = ArrayList::new(units.length())
    let mut unit_index: usize = 0
    while unit_index < units.length() {
        let unit: ValkyrieSourceUnit = units⁅unit_index⁆
        match parse_valkyrie(unit.path, unit.source) {
            case Fine(module):
                parsed_modules_list.push(module)
            case Fail(diagnostic):
                let error: ValkyrieCompileError = compile_error_with_owner(
                    Parse,
                    diagnostic.owner,
                    diagnostic.code,
                    diagnostic.message,
                    diagnostic.arguments,
                    diagnostic.path,
                    diagnostic.span,
                    diagnostic.line,
                    diagnostic.column)
                return failed_compile_result(error)
        }
        unit_index = unit_index + 1
    }

    let parsed_modules: [ValkyrieModule] = parsed_modules_list.to_array()
    if stage_log {
        std.io.print_line("valkyrie.stage parse.end {std.io.monotonic() - parse_started}ms units={parsed_modules.length()}")
    }
    let mut analyzer: ValkyrieAnalyzer = ValkyrieAnalyzer::new(units, parsed_modules)
    analyzer._stage_log = stage_log
    analyzer.configure_package_graph(unit_package_ids, package_edges)
    let analyze_started: i64 = std.io.monotonic()
    if stage_log {
        std.io.print_line("valkyrie.stage analyze.begin")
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
        std.io.print_line("valkyrie.stage analyze.end {std.io.monotonic() - analyze_started}ms")
    }
    let hir_started: i64 = std.io.monotonic()
    let hir_modules: [HirModule] = analyzer.build_hir_modules()
    if stage_log {
        std.io.print_line("valkyrie.stage hir.end {std.io.monotonic() - hir_started}ms modules={hir_modules.length()}")
    }
    let mir_started: i64 = std.io.monotonic()
    let mut mir_modules_list: ArrayList<MirModule> = ArrayList::new(hir_modules.length())
    let mut hir_index: usize = 0
    while hir_index < hir_modules.length() {
        let outcome: MirLowerOutcome = mir_lower_hir_module(hir_modules⁅hir_index⁆)
        if !outcome.ok {
            let source: utf8 = if hir_index < units.length() { units⁅hir_index⁆.source } else { "" }
            let path: utf8 = if hir_index < units.length() { units⁅hir_index⁆.path } else { "" }
            let position: TextPosition = valkyrie_position_at(source, outcome.error_span.start)
            let error: ValkyrieCompileError = compile_error_with_owner(
                Mir,
                "nyar.language.valkyrie",
                outcome.error_code,
                "",
                outcome.error_arguments,
                path,
                outcome.error_span,
                position.line,
                position.column)
            return failed_compile_result_with_stats(error, ValkyrieCompileStats {
                specialization_instances: analyzer.specialization_count(),
                specialization_reused: analyzer.specialization_reused(),
                specialization_touched_nodes: analyzer.specialization_touched_nodes(),
                specialization_map_slots: analyzer.specialization_map_slots()
            })
        }
        mir_modules_list.push(outcome.module)
        hir_index = hir_index + 1
    }

    if stage_log {
        std.io.print_line("valkyrie.stage mir.end {std.io.monotonic() - mir_started}ms modules={mir_modules_list.length()}")
    }
    let mir_modules: [MirModule] = mir_modules_list.to_array()
    let exported: [utf8] = valkyrie_collect_exports(analyzer.symbols())
    let entry_symbol: utf8 = if exported.length() > 0 { exported⁅0⁆ } else { "" }
    return ValkyrieCompileResult {
        success: true,
        stage: Complete,
        error: empty_compile_error(),
        parsed_modules: parsed_modules,
        hir_modules: hir_modules,
        mir_modules: mir_modules,
        entry_symbol: entry_symbol,
        exported_symbols: exported,
        artifact: [],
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

micro valkyrie_merge_mir_functions(modules: [MirModule]) -> [MirFunction] {
    let mut functions: ArrayList<MirFunction> = ArrayList::new(0)
    let mut module_index: usize = 0
    while module_index < modules.length() {
        let module: MirModule = modules⁅module_index⁆
        let mut function_index: usize = 0
        while function_index < module.functions.length() {
            functions.push(module.functions⁅function_index⁆)
            function_index = function_index + 1
        }
        module_index = module_index + 1
    }
    return functions.to_array()
}

# 合并各模块的类型声明，供机器发射按结构名解析字段布局。
micro valkyrie_merge_mir_types(modules: [MirModule]) -> [MirTypeDecl] {
    let mut types: ArrayList<MirTypeDecl> = ArrayList::new(0)
    let mut module_index: usize = 0
    while module_index < modules.length() {
        let module: MirModule = modules⁅module_index⁆
        let mut type_index: usize = 0
        while type_index < module.types.length() {
            types.push(module.types⁅type_index⁆)
            type_index = type_index + 1
        }
        module_index = module_index + 1
    }
    return types.to_array()
}
