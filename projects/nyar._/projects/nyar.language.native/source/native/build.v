namespace nyar.language.native;

using nyar.language.native;
using nyar.language.valkyrie;
using nyar.language.valkyrie.mir;

using std.collection.{ArrayList};
using std.types.{Result};
using std.io;
using std.data.digest.{digest_hex_text, digest_sha256};
using std.data.text.valkyrie.{ValkyrieSpan, DiagnosticArgument};
using nyar.optimizer.{OptimizationPipeline, optimizer_apply, optimizer_empty_pipeline};
using nyar.emitter.native.abi.{Win64};

# Valkyrie × native 构建驱动：在前端交出的已验证 MIR 之上校验目标、
# 投影导出、进入优化与机器发射，并把结果回填为语言侧编译结果。
# 前端与私有 MIR 的 check 不经过本层；目标选择与制品装配归本适配器。

# 完整编译入口：前端通过后依次校验目标、进入机器发射与制品提交。
# Windows x86-64 目标走 V 侧 MIR → x86-64 → PE32+ DLL 发射；其余目标保持明确未实现失败。
micro compile_valkyrie_request(request: ValkyrieCompileRequest) -> ValkyrieCompileResult {
    if request.host_abi.length() > 0 && request.host_abi != "node-api" {
        return failed_compile_result(compile_error_with_owner(
            Target, "nyar.language.valkyrie", "valkyrie.target.host_abi_unsupported", "",
            [DiagnosticArgument { name: "host_abi", value: request.host_abi }], "",
            ValkyrieSpan { start: 0, stop: 0 }, 1, 1))
    }
    if request.host_abi == "node-api" && request.target != "x86_64-pc-windows-msvc" {
        return failed_compile_result(compile_error_with_owner(
            Target, "nyar.language.valkyrie", "valkyrie.target.host_abi_mismatch", "",
            [DiagnosticArgument { name: "target", value: request.target }], "",
            ValkyrieSpan { start: 0, stop: 0 }, 1, 1))
    }
    # 01 §2.4：平台与宿主合同是独立结构化事实，内部不再拼接伪目标。
    let target: utf8 = request.target
    let mut root_found: bool = false
    let mut root_name: utf8 = ""
    let mut units: ArrayList<ValkyrieSourceUnit> = ArrayList::new(0)
    let mut unit_package_ids: ArrayList<utf8> = ArrayList::new(0)
    let mut package_edges: ArrayList<ValkyriePackageEdge> = ArrayList::new(0)
    let mut index: usize = 0
    while index < request.packages.length() {
        let entry: ValkyriePackageInput = request.packages⁅index⁆
        let mut previous: usize = 0
        while previous < index {
            let other: ValkyriePackageInput = request.packages⁅previous⁆
            if other.id == entry.id || other.name == entry.name {
                return failed_compile_result(compile_error_with_owner(
                    Parse, "nyar.language.valkyrie", "valkyrie.compile.package_collision", "",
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
                    Parse, "nyar.language.valkyrie", "valkyrie.compile.package_dependency_missing", "",
                    [DiagnosticArgument { name: "dependency_id", value: dependency_id }], "",
                    ValkyrieSpan { start: 0, stop: 0 }, 1, 1))
            }
            package_edges.push(ValkyriePackageEdge { from_id: entry.id, to_id: dependency_id })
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
                    Parse, "nyar.language.valkyrie", "valkyrie.compile.source_digest_mismatch", "",
                    [DiagnosticArgument { name: "path", value: source.relative_path }], source.path,
                    ValkyrieSpan { start: 0, stop: 0 }, 1, 1))
            }
            units.push(ValkyrieSourceUnit { package_name: entry.name, path: source.path, source: source.source })
            unit_package_ids.push(entry.id)
            source_index = source_index + 1
        }
        index = index + 1
    }
    if !root_found || root_name.length() == 0 {
        return failed_compile_result(compile_error_with_owner(
            Parse, "nyar.language.valkyrie", "valkyrie.compile.root_package_missing", "",
            [DiagnosticArgument { name: "root_package_id", value: request.root_package_id }], "",
            ValkyrieSpan { start: 0, stop: 0 }, 1, 1))
    }
    let compiled: ValkyrieCompileResult = compile_valkyrie_project_for_product(
        target,
        request.product_name,
        root_name,
        request.preferred_entry,
        units.to_array(),
        request.locale_bundle,
        unit_package_ids.to_array(),
        package_edges.to_array(),
        request.host_abi,
        request.stage_log)
    return compiled
}

micro compile_valkyrie_project(target: utf8, units: [ValkyrieSourceUnit]) -> ValkyrieCompileResult {
    return compile_valkyrie_project_with_host(target, "", units)
}

# 显式宿主合同快捷入口：与完整请求入口共用同一目标、宿主校验与发射路径（01 §2.4）。
micro compile_valkyrie_project_with_host(target: utf8, host_abi: utf8, units: [ValkyrieSourceUnit]) -> ValkyrieCompileResult {
    if host_abi.length() > 0 && host_abi != "node-api" {
        return failed_compile_result(compile_error_with_owner(
            Target, "nyar.language.valkyrie", "valkyrie.target.host_abi_unsupported", "",
            [DiagnosticArgument { name: "host_abi", value: host_abi }], "",
            ValkyrieSpan { start: 0, stop: 0 }, 1, 1))
    }
    if host_abi == "node-api" && target != "x86_64-pc-windows-msvc" {
        return failed_compile_result(compile_error_with_owner(
            Target, "nyar.language.valkyrie", "valkyrie.target.host_abi_mismatch", "",
            [DiagnosticArgument { name: "target", value: target }], "",
            ValkyrieSpan { start: 0, stop: 0 }, 1, 1))
    }
    let product_name: utf8 = if units.length() > 0 { units⁅0⁆.package_name } else { "module" }
    let no_ids: [utf8] = []
    let no_edges: [ValkyriePackageEdge] = []
    return compile_valkyrie_project_for_product(target, product_name, "", "", units, [], no_ids, no_edges, host_abi, false)
}

micro compile_valkyrie_project_for_product(
    target: utf8,
    product_name: utf8,
    root_package_name: utf8,
    preferred_entry: utf8,
    units: [ValkyrieSourceUnit],
    locale_bundle: [u8],
    unit_package_ids: [utf8],
    package_edges: [ValkyriePackageEdge],
    host_abi: utf8,
    stage_log: bool
) -> ValkyrieCompileResult {
    let frontend: ValkyrieCompileResult = valkyrie_run_frontend_with_graph(units, unit_package_ids, package_edges, stage_log)
    if !frontend.success {
        return frontend
    }
    if !valkyrie_target_is_supported(target) {
        return ValkyrieCompileResult {
            success: false,
            stage: Target,
            error: compile_error_with_owner(
                Target,
                "nyar.language.valkyrie",
                "valkyrie.target.unsupported",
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
            artifact: [],
            stats: frontend.stats
        }
    }
    if target == "x86_64-pc-windows-msvc" {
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
            return failed_compile_result_with_stats(compile_error_with_owner(
                Emit,
                "nyar.language.valkyrie",
                "valkyrie.emit.no_entry",
                "",
                [DiagnosticArgument { name: "target", value: target }],
                "",
                ValkyrieSpan { start: 0, stop: 0 },
                1,
                1), frontend.stats)
        }
        let optimize_started: i64 = std.io.monotonic()
        if stage_log {
            std.io.print_line("valkyrie.stage optimize.begin functions={all_functions.length()}")
        }
        let pipeline: OptimizationPipeline = optimizer_empty_pipeline()
        let optimized_module: MirModule = optimizer_apply(pipeline, MirModule {
            package_name: product_name,
            name: product_name,
            namespace_name: "",
            imports: [],
            functions: projected.to_array(),
            types: valkyrie_merge_mir_types(frontend.mir_modules)
        })
        let functions: [MirFunction] = optimized_module.functions
        let package_name: utf8 = product_name
        let node_addon: bool = host_abi == "node-api"
        let module_name: utf8 = if node_addon {
            if package_name.length() > 0 { package_name ++ ".node" } else { "module.node" }
        }
        else {
            if package_name.length() > 0 { package_name ++ ".dll" } else { "module.dll" }
        }
        let merged: MirModule = optimized_module
        if stage_log {
            std.io.print_line("valkyrie.stage optimize.end {std.io.monotonic() - optimize_started}ms functions={functions.length}")
        }
        let emit_started: i64 = std.io.monotonic()
        if stage_log {
            std.io.print_line("valkyrie.stage emit.begin")
        }
        let emitted: Result<ValkyrieEmittedImage, utf8> = if node_addon {
            valkyrie_emit_x64_node_addon(merged, Win64, module_name, locale_bundle)
        }
        else {
            valkyrie_emit_x64_dll(merged, Win64, module_name, locale_bundle)
        }
        if stage_log {
            std.io.print_line("valkyrie.stage emit.end {std.io.monotonic() - emit_started}ms")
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
                    artifact: image.bytes,
                    stats: frontend.stats
                }
            case Fail(detail):
                return failed_compile_result_with_stats(compile_error_with_owner(
                    Emit,
                    "nyar.language.valkyrie",
                    "valkyrie.emit.lowering",
                    "",
                    [DiagnosticArgument { name: "detail", value: detail }],
                    "",
                    ValkyrieSpan { start: 0, stop: 0 },
                    1,
                    1), frontend.stats)
        }
    }
    return ValkyrieCompileResult {
        success: false,
        stage: Emit,
        error: compile_error_with_owner(
            Emit,
            "nyar.language.valkyrie",
            "valkyrie.emit.unimplemented",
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
        artifact: [],
        stats: frontend.stats
    }
}
