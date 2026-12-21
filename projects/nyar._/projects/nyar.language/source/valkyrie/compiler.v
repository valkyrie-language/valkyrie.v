namespace nyar.language.valkyrie;

using std.types::{Result};
using std.data.digest.{digest_hex_text, digest_sha256};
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
    if target == "x86_64-pc-windows-msvc-node-api" {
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
        return failed_compile_result(compile_error_with_owner(
            Parse,
            "nyar.language.valkyrie",
            "VAL_PARSE_NO_SOURCES",
            "",
            [],
            "",
            ValkyrieSpan { start: 0, stop: 0 },
            1,
            1))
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
        exported_symbols: exported,
        artifact: []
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
        let mut code: utf8 = "VAL_LOCALE_INVALID"
        let mut arguments: [DiagnosticArgument] = [
            DiagnosticArgument { name: "language", value: language }
        ]
        if validation.conflicts.length() > 0 {
            code = "VAL_LOCALE_KEY_CONFLICT"
            arguments = [DiagnosticArgument { name: "key", value: validation.conflicts⁅0⁆.key }]
        }
        else if validation.missing_keys.length() > 0 {
            code = "VAL_LOCALE_MISSING_KEY"
            arguments = [DiagnosticArgument { name: "key", value: validation.missing_keys⁅0⁆ }]
        }
        else if validation.argument_errors.length() > 0 {
            code = "VAL_LOCALE_ARGUMENT_ERROR"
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
    let mut functions: [MirFunction] = []
    let mut module_index: usize = 0
    while module_index < modules.length() {
        let module: MirModule = modules⁅module_index⁆
        let mut function_index: usize = 0
        while function_index < module.functions.length() {
            functions = valkyrie_push_item(functions, module.functions⁅function_index⁆)
            function_index = function_index + 1
        }
        module_index = module_index + 1
    }
    return functions
}

# 合并各模块的类型声明，供机器发射按结构名解析字段布局。
micro valkyrie_merge_mir_types(modules: [MirModule]) -> [MirTypeDecl] {
    let mut types: [MirTypeDecl] = []
    let mut module_index: usize = 0
    while module_index < modules.length() {
        let module: MirModule = modules⁅module_index⁆
        let mut type_index: usize = 0
        while type_index < module.types.length() {
            types = valkyrie_push_item(types, module.types⁅type_index⁆)
            type_index = type_index + 1
        }
        module_index = module_index + 1
    }
    return types
}

# 完整编译入口：前端通过后依次校验目标、进入机器发射与制品提交。
# Windows x86-64 目标走 V 侧 MIR → x86-64 → PE32+ DLL 发射；其余目标保持明确未实现失败。
micro compile_valkyrie_request(request: ValkyrieCompileRequest) -> ValkyrieCompileResult {
    if request.host_abi.length() > 0 && request.host_abi != "node-api" {
        return failed_compile_result(compile_error_with_owner(
            Target, "nyar.language.valkyrie", "VAL_TARGET_HOST_ABI_UNSUPPORTED", "",
            [DiagnosticArgument { name: "host_abi", value: request.host_abi }], "",
            ValkyrieSpan { start: 0, stop: 0 }, 1, 1))
    }
    if request.host_abi == "node-api" && request.target != "x86_64-pc-windows-msvc" {
        return failed_compile_result(compile_error_with_owner(
            Target, "nyar.language.valkyrie", "VAL_TARGET_HOST_ABI_MISMATCH", "",
            [DiagnosticArgument { name: "target", value: request.target }], "",
            ValkyrieSpan { start: 0, stop: 0 }, 1, 1))
    }
    let target: utf8 = if request.target == "x86_64-pc-windows-msvc" && request.host_abi == "node-api" {
        "x86_64-pc-windows-msvc-node-api"
    }
    else if request.host_abi.length() > 0 || request.target == "x86_64-pc-windows-msvc-node-api" {
        ""
    }
    else {
        request.target
    }
    if target.length() == 0 {
        return failed_compile_result(compile_error_with_owner(
            Target, "nyar.language.valkyrie", "VAL_TARGET_HOST_ABI_MISMATCH", "",
            [DiagnosticArgument { name: "host_abi", value: request.host_abi }], "",
            ValkyrieSpan { start: 0, stop: 0 }, 1, 1))
    }
    let mut root_found: bool = false
    let mut root_name: utf8 = ""
    let mut units: ArrayList<ValkyrieSourceUnit> = ArrayList::new(0)
    let mut index: usize = 0
    while index < request.packages.length() {
        let entry: ValkyriePackageInput = request.packages⁅index⁆
        let mut previous: usize = 0
        while previous < index {
            let other: ValkyriePackageInput = request.packages⁅previous⁆
            if other.id == entry.id || other.name == entry.name {
                return failed_compile_result(compile_error_with_owner(
                    Parse, "nyar.language.valkyrie", "VAL_COMPILE_PACKAGE_COLLISION", "",
                    [DiagnosticArgument { name: "package", value: entry.name }], "",
                    ValkyrieSpan { start: 0, stop: 0 }, 1, 1))
            }
            previous = previous + 1
        }
        let mut dependency: usize = 0
        while dependency < entry.dependencies.length() {
            let dependency_id: utf8 = entry.dependencies⁅dependency⁆.target_id
            let mut candidate: usize = 0
            while candidate < request.packages.length() && request.packages⁅candidate⁆.id != dependency_id {
                candidate = candidate + 1
            }
            if candidate == request.packages.length() {
                return failed_compile_result(compile_error_with_owner(
                    Parse, "nyar.language.valkyrie", "VAL_COMPILE_PACKAGE_DEPENDENCY_MISSING", "",
                    [DiagnosticArgument { name: "dependency_id", value: dependency_id }], "",
                    ValkyrieSpan { start: 0, stop: 0 }, 1, 1))
            }
            dependency = dependency + 1
        }
        if entry.id == request.root_package_id {
            root_found = true
            root_name = entry.name
        }
        let mut source_index: usize = 0
        while source_index < entry.units.length() {
            let source: ValkyrieFrozenSource = entry.units⁅source_index⁆
            if digest_hex_text(digest_sha256(source.source.bytes())) != source.sha256 {
                return failed_compile_result(compile_error_with_owner(
                    Parse, "nyar.language.valkyrie", "VAL_COMPILE_SOURCE_DIGEST_MISMATCH", "",
                    [DiagnosticArgument { name: "path", value: source.relative_path }], source.path,
                    ValkyrieSpan { start: 0, stop: 0 }, 1, 1))
            }
            units.push(ValkyrieSourceUnit { package_name: entry.name, path: source.path, source: source.source })
            source_index = source_index + 1
        }
        index = index + 1
    }
    if !root_found || root_name.length() == 0 {
        return failed_compile_result(compile_error_with_owner(
            Parse, "nyar.language.valkyrie", "VAL_COMPILE_ROOT_PACKAGE_MISSING", "",
            [DiagnosticArgument { name: "root_package_id", value: request.root_package_id }], "",
            ValkyrieSpan { start: 0, stop: 0 }, 1, 1))
    }
    let compiled: ValkyrieCompileResult = compile_valkyrie_project_for_product(
        target, request.product_name, root_name, request.preferred_entry, units.to_array())
    return compiled
}

micro compile_valkyrie_project(target: utf8, units: [ValkyrieSourceUnit]) -> ValkyrieCompileResult {
    let product_name: utf8 = if units.length() > 0 { units⁅0⁆.package_name } else { "module" }
    return compile_valkyrie_project_for_product(target, product_name, "", "", units)
}

micro compile_valkyrie_project_for_product(
    target: utf8, product_name: utf8, root_package_name: utf8, preferred_entry: utf8, units: [ValkyrieSourceUnit]
) -> ValkyrieCompileResult {
    let frontend: ValkyrieCompileResult = valkyrie_run_frontend(units)
    if !frontend.success {
        return frontend
    }
    if valkyrie_target_is_retired(target) {
        return ValkyrieCompileResult {
            success: false,
            stage: Target,
            error: compile_error_with_owner(
                Target,
                "nyar.language.valkyrie",
                "VAL_TARGET_RETIRED",
                "",
                [],
                "",
                ValkyrieSpan { start: 0, stop: 0 },
                1,
                1),
            parsed_modules: frontend.parsed_modules,
            hir_modules: frontend.hir_modules,
            mir_modules: frontend.mir_modules,
            entry_symbol: frontend.entry_symbol,
            exported_symbols: frontend.exported_symbols,
            artifact: []
        }
    }
    if !valkyrie_target_is_supported(target) {
        return ValkyrieCompileResult {
            success: false,
            stage: Target,
            error: compile_error_with_owner(
                Target,
                "nyar.language.valkyrie",
                "VAL_TARGET_UNSUPPORTED",
                "",
                [DiagnosticArgument { name: "target", value: target }],
                "",
                ValkyrieSpan { start: 0, stop: 0 },
                1,
                1),
            parsed_modules: frontend.parsed_modules,
            hir_modules: frontend.hir_modules,
            mir_modules: frontend.mir_modules,
            entry_symbol: frontend.entry_symbol,
            exported_symbols: frontend.exported_symbols,
            artifact: []
        }
    }
    if target == "x86_64-pc-windows-msvc" || target == "x86_64-pc-windows-msvc-node-api" {
        let all_functions: [MirFunction] = valkyrie_merge_mir_functions(frontend.mir_modules)
        let mut projected: ArrayList<MirFunction> = ArrayList::new(all_functions.length())
        let mut exports: ArrayList<utf8> = ArrayList::new(0)
        let mut index: usize = 0
        while index < all_functions.length() {
            let mut function: MirFunction = all_functions⁅index⁆
            if root_package_name.length() > 0 && function.package_name != root_package_name {
                function.is_exported = false
            }
            if preferred_entry.length() > 0 && function.name != preferred_entry {
                function.is_exported = false
            }
            if function.is_exported {
                exports.push(function.symbol)
            }
            projected.push(function)
            index = index + 1
        }
        if exports.length() == 0 {
            return failed_compile_result(compile_error_with_owner(
                Emit,
                "nyar.language.valkyrie",
                "VAL_EMIT_NO_ENTRY",
                "",
                [DiagnosticArgument { name: "target", value: target }],
                "",
                ValkyrieSpan { start: 0, stop: 0 },
                1,
                1))
        }
        let functions: [MirFunction] = projected.to_array()
        let package_name: utf8 = product_name
        let node_addon: bool = target == "x86_64-pc-windows-msvc-node-api"
        let module_name: utf8 = if node_addon {
            if package_name.length() > 0 { package_name ++ ".node" } else { "module.node" }
        }
        else {
            if package_name.length() > 0 { package_name ++ ".dll" } else { "module.dll" }
        }
        let merged: MirModule = MirModule {
            package_name: package_name,
            name: package_name,
            namespace_name: "",
            imports: [],
            functions: functions,
            types: valkyrie_merge_mir_types(frontend.mir_modules)
        }
        let emitted: Result<ValkyrieEmittedImage, utf8> = if node_addon {
            valkyrie_emit_x64_node_addon(merged, Win64, module_name)
        }
        else {
            valkyrie_emit_x64_dll(merged, Win64, module_name)
        }
        match emitted {
            case Fine(image):
                return ValkyrieCompileResult {
                    success: true,
                    stage: Complete,
                    error: empty_compile_error(),
                    parsed_modules: frontend.parsed_modules,
                    hir_modules: frontend.hir_modules,
                    mir_modules: frontend.mir_modules,
                    entry_symbol: frontend.entry_symbol,
                    exported_symbols: exports.to_array(),
                    artifact: image.bytes
                }
            case Fail(detail):
                return failed_compile_result(compile_error_with_owner(
                    Emit,
                    "nyar.language.valkyrie",
                    "VAL_EMIT_LOWERING",
                    "",
                    [DiagnosticArgument { name: "detail", value: detail }],
                    "",
                    ValkyrieSpan { start: 0, stop: 0 },
                    1,
                    1))
        }
    }
    return ValkyrieCompileResult {
        success: false,
        stage: Emit,
        error: compile_error_with_owner(
            Emit,
            "nyar.language.valkyrie",
            "VAL_EMIT_UNIMPLEMENTED",
            "",
            [DiagnosticArgument { name: "target", value: target }],
            "",
            ValkyrieSpan { start: 0, stop: 0 },
            1,
            1),
        parsed_modules: frontend.parsed_modules,
        hir_modules: frontend.hir_modules,
        mir_modules: frontend.mir_modules,
        entry_symbol: frontend.entry_symbol,
        exported_symbols: frontend.exported_symbols,
        artifact: []
    }
}
