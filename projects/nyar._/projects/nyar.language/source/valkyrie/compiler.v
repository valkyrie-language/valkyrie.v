namespace nyar.language.valkyrie;

using std.data.text.valkyrie;
using nyar.language.valkyrie.hir;
using nyar.language.valkyrie.mir;

# Valkyrie 编译器生产入口。
# 前端的真实执行链：解析 → 绑定/泛型/类型 → HIR → 私有 MIR（含结构验证）。
# 目标校验与机器发射单列；发射尚未实现时明确返回首个失败阶段，不伪造成功。

micro valkyrie_push_item<T>(items: [T], value: T) -> [T] {
    let mut list: ArrayList<T> = ArrayList::new(items.length() + 1)
    let mut index: usize = 0
    while index < items.length() {
        list.push(items⁅index⁆)
        index = index + 1
    }
    list.push(value)
    return list.to_array()
}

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

micro valkyrie_target_is_retired(target: utf8) -> bool {
    return target == "wasm-node" || target == "node-wasm" || target == "wasm32-node-unknown-wasm"
}

micro valkyrie_collect_exports(symbols: [ValkyrieFunctionSymbol]) -> [utf8] {
    let mut result: [utf8] = []
    let mut index: usize = 0
    while index < symbols.length() {
        if symbols⁅index⁆.is_exported {
            result = valkyrie_push_item(result, symbols⁅index⁆.symbol)
        }
        index = index + 1
    }
    return result
}

micro valkyrie_run_frontend(units: [ValkyrieSourceUnit]) -> ValkyrieCompileResult {
    if units.length() == 0 {
        return failed_stage_result(Parse, "VAL_PARSE_NO_SOURCES", "没有可编译的 Valkyrie 源文件")
    }

    let mut parsed_modules: [ValkyrieModule] = []
    let mut unit_index: usize = 0
    while unit_index < units.length() {
        let unit: ValkyrieSourceUnit = units⁅unit_index⁆
        match parse_valkyrie(unit.path, unit.source) {
            case Fine(module):
                parsed_modules = valkyrie_push_item(parsed_modules, module)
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

    let mut analyzer: ValkyrieAnalyzer = ValkyrieAnalyzer::new(units, parsed_modules)
    if !analyzer.analyze() {
        return failed_compile_result(analyzer.error())
    }

    let hir_modules: [HirModule] = analyzer.build_hir_modules()
    let mut mir_modules: [MirModule] = []
    let mut hir_index: usize = 0
    while hir_index < hir_modules.length() {
        let outcome: MirLowerOutcome = mir_lower_hir_module(hir_modules⁅hir_index⁆)
        if !outcome.ok {
            let source: utf8 = if hir_index < units.length() { units⁅hir_index⁆.source } else { "" }
            let path: utf8 = if hir_index < units.length() { units⁅hir_index⁆.path } else { "" }
            let error: ValkyrieCompileError = compile_error_at_source(
                source, Mir, "VAL_MIR_INVALID", outcome.error, path, outcome.error_span)
            return failed_compile_result(error)
        }
        mir_modules = valkyrie_push_item(mir_modules, outcome.module)
        hir_index = hir_index + 1
    }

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
        exported_symbols: exported
    }
}

micro valkyrie_collect_locale_references(
    units: [ValkyrieSourceUnit],
    modules: [ValkyrieModule]
) -> [LocaleReference] {
    let mut references: [LocaleReference] = []
    let mut module_index: usize = 0
    while module_index < modules.length() {
        let module: ValkyrieModule = modules⁅module_index⁆
        let path: utf8 = if module_index < units.length() { units⁅module_index⁆.path } else { module.path }
        let mut expr_index: usize = 0
        while expr_index < module.expressions.length() {
            match module.expressions⁅expr_index⁆.kind {
                case LocaleRef { key, arguments }:
                    references = valkyrie_push_item(references, LocaleReference {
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
    return references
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
        let mut message: utf8 = "locale 资源校验失败"
        if validation.conflicts.length() > 0 {
            message = "locale 资源键冲突：" ++ validation.conflicts⁅0⁆.key
        }
        else if validation.missing_keys.length() > 0 {
            message = "缺少 locale 资源：" ++ validation.missing_keys⁅0⁆
        }
        else if validation.argument_errors.length() > 0 {
            message = validation.argument_errors⁅0⁆
        }
        let arguments: [DiagnosticArgument] = [
            DiagnosticArgument { name: "language", value: language }
        ]
        return failed_compile_result(compile_error_with_owner(
            Locale,
            "nyar.language.valkyrie",
            "VAL_LOCALE_INVALID",
            message,
            arguments,
            "",
            ValkyrieSpan { start: 0, stop: 0 },
            1,
            1))
    }
    return frontend
}

# 完整编译入口：前端通过后依次校验目标、进入机器发射与制品提交。
# 当前仅完成到私有 MIR；机器发射未实现时以 emit 阶段失败闭合，绝不发布新代。
micro compile_valkyrie_project(target: utf8, units: [ValkyrieSourceUnit]) -> ValkyrieCompileResult {
    let frontend: ValkyrieCompileResult = valkyrie_run_frontend(units)
    if !frontend.success {
        return frontend
    }
    if valkyrie_target_is_retired(target) {
        return ValkyrieCompileResult {
            success: false,
            stage: Target,
            error: compile_error(Target, "VAL_TARGET_RETIRED",
                "目标 `wasm-node` 已撤销；请选择 `wasm`（Wasm 模块与 JS 胶水）或 `node`（宿主平台与 Node-API 扩展）", "", ValkyrieSpan { start: 0, stop: 0 }, 1, 1),
            parsed_modules: frontend.parsed_modules,
            hir_modules: frontend.hir_modules,
            mir_modules: frontend.mir_modules,
            entry_symbol: frontend.entry_symbol,
            exported_symbols: frontend.exported_symbols
        }
    }
    if !valkyrie_target_is_supported(target) {
        return ValkyrieCompileResult {
            success: false,
            stage: Target,
            error: compile_error(Target, "VAL_TARGET_UNSUPPORTED",
                "不支持的构建目标：" ++ target, "", ValkyrieSpan { start: 0, stop: 0 }, 1, 1),
            parsed_modules: frontend.parsed_modules,
            hir_modules: frontend.hir_modules,
            mir_modules: frontend.mir_modules,
            entry_symbol: frontend.entry_symbol,
            exported_symbols: frontend.exported_symbols
        }
    }
    return ValkyrieCompileResult {
        success: false,
        stage: Emit,
        error: compile_error(Emit, "VAL_EMIT_UNIMPLEMENTED",
            "Valkyrie 编译器尚未实现该目标的机器发射与制品提交：" ++ target,
            "", ValkyrieSpan { start: 0, stop: 0 }, 1, 1),
        parsed_modules: frontend.parsed_modules,
        hir_modules: frontend.hir_modules,
        mir_modules: frontend.mir_modules,
        entry_symbol: frontend.entry_symbol,
        exported_symbols: frontend.exported_symbols
    }
}
