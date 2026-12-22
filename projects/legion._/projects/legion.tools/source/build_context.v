namespace legion;

using legion;

using nyar;
using std.collection;
using std.io.{IoError};
using std.types::{Result, Fine, Fail, Option, Some, None};
using std.data.text.von;
using std.data.text.valkyrie;

enums LegionArchitecture {
    X86_64
    Aarch64
    Wasm
    Clr
    Jvm
    Ovm
    Unknown
}

enums LegionBackendFamily {
    X86_64
    Aarch64
    Wasm
    Clr
    Jvm
    Ovm
    Unknown
}

structure LegionBuildContext {
    project_dir: utf8
    manifest_path: utf8
    project_name: utf8
    canonical_target: utf8
    host_abi: utf8
    resolved_target: CanonicalTarget
    output_dir: utf8
    dependency_names: [utf8]
    dependency_order: [utf8]
    arch_tag: LegionArchitecture
    abi: utf8
    backend_family: LegionBackendFamily
    verbose: bool
    preferred_logical_entry: utf8
    include_test_sources: bool
    build_options: LegionBuildTargetOptions
    language: utf8
}

# 当前宿主平台三元组：`node` 是原生 Node-API 宿主请求，展开到构建宿主的机器平台。
micro legion_host_target() -> utf8 {
    let cwd: Result<utf8, IoError> = std.io.get_current_directory()
    match cwd {
        case Fine(path):
            let bytes: [u8] = path.bytes()
            if bytes.length() >= 2 && bytes⁅1⁆ == 58 as u8 {
                return "x86_64-pc-windows-msvc"
            }
            return "x86_64-unknown-linux-gnu"
        case Fail(error):
            return ""
    }
}

# 简写、字段词汇与目标族规则统一在 nyar 目标解析（01 §2.4）；Legion 不再维护平行目标知识。
# `legion_canonical_target` 是解析结果的规范渲染；解析失败返回空串，由调用方结构化失败。
micro legion_canonical_target(input: utf8) -> utf8 {
    let outcome: TargetResolution = resolve_target(input, legion_host_target())
    match outcome {
        case Resolved { target }:
            return canonical_target_text(target)
        else:
            return ""
    }
}

# 分类解析入口：语法错误、未知字段与组合冲突分别可判（账本 P0-2）。
micro legion_resolve_target(target: utf8) -> TargetResolution {
    return resolve_target(target, legion_host_target())
}

# 解析层诊断枚举 → 工具 locale 键；文案只在 locale 三件套维护（01 §6.1.2）。
micro legion_target_syntax_key(issue: TargetSyntaxIssue) -> utf8 {
    match issue {
        case EmptyInput:
            return "legion.build.target_empty_input"
        case SegmentCount:
            return "legion.build.target_segment_count"
        case EmptySegment:
            return "legion.build.target_empty_segment"
        case EmptyAbi:
            return "legion.build.target_empty_abi"
    }
}

micro legion_target_conflict_key(conflict: TargetConflict) -> utf8 {
    match conflict {
        case AbiIncompatible:
            return "legion.build.target_abi_incompatible"
        case AbiRequired:
            return "legion.build.target_abi_required"
    }
}

# 产物名称消费已解析的结构化目标（01 §2.4）：平台标签按架构、系统、ABI 字段渲染，
# 扩展名按目标族与宿主合同决定；不再解析字符串，也不手写组合白名单。
micro legion_artifact_file_name(product: utf8, target: CanonicalTarget, host_abi: utf8) -> utf8 {
    if target.family == TargetFamily.Wasm {
        return product ++ ".wasm"
    }
    if target.family == TargetFamily.Wasi {
        return product ++ ".wasi"
    }
    if !(target.family == TargetFamily.Native) {
        return ""
    }
    let system_tag: utf8 = if target.system == "windows" {
        "win32"
    }
    else if target.system == "linux" {
        "linux"
    }
    else if target.system == "darwin" {
        "macos"
    }
    else {
        ""
    }
    let arch_tag: utf8 = if target.architecture == "x86_64" {
        "x64"
    }
    else if target.architecture == "aarch64" {
        "arm64"
    }
    else {
        ""
    }
    if system_tag.length() == 0 || arch_tag.length() == 0 {
        return ""
    }
    if host_abi == "node-api" {
        match target.abi {
            case Some(value):
                return product ++ "." ++ system_tag ++ "-" ++ arch_tag ++ "-" ++ value ++ ".node"
            case None:
                return ""
        }
    }
    if host_abi.length() > 0 {
        return ""
    }
    if target.system == "windows" {
        return product ++ ".dll"
    }
    if target.system == "linux" {
        return product ++ ".so"
    }
    return ""
}

# Explicit loops — CLR anon-micro→Delegate still InvalidProgram (uninit int32 locals).
micro legion_requested_targets(value: utf8) -> [utf8] {
    if value.trim().length() == 0 {
        return []
    }
    if value.trim().to_lower() == "all" {
        return ["clr", "jvm", "wasm", "ovm"]
    }

    let pieces: [utf8] = value.split(",")
    let mut result: ArrayList<utf8> = ArrayList::new(pieces.length())
    let mut i: usize = 0
    while i < pieces.length() {
        let target: utf8 = pieces⁅i⁆.trim()
        if target.length() > 0 {
            result.push(target)
        }
        i = i + 1
    }
    return result.to_array()
}

micro legion_manifest_targets(manifest: LegionProjectManifest, requested_target: utf8) -> [utf8] {
    let explicit_targets: [utf8] = legion_requested_targets(requested_target)
    if explicit_targets.length() > 0 {
        return explicit_targets
    }

    let mut result: ArrayList<utf8> = ArrayList::new(manifest.build_targets.length())
    let mut i: usize = 0
    while i < manifest.build_targets.length() {
        result.push(manifest.build_targets⁅i⁆.name)
        i = i + 1
    }
    return result.to_array()
}

micro legion_last_path_segment(path: utf8) -> utf8 {
    let parts: [utf8] = normalize_path(path).split("/")
    let mut last: utf8 = ""
    let mut i: usize = 0
    while i < parts.length() {
        let part: utf8 = parts⁅i⁆
        if part.length() > 0 {
            last = part
        }
        i = i + 1
    }
    return last
}

micro legion_project_name(project_dir: utf8, manifest: LegionProjectManifest) -> utf8 {
    if manifest.name.trim().length() > 0 {
        return manifest.name.trim()
    }
    return legion_last_path_segment(project_dir)
}

micro legion_output_root(project_dir: utf8, output: utf8, language: utf8) -> Result<utf8, utf8> {
    if output.trim().length() == 0 {
        return Fine(path_join(project_dir, "dist"))
    }
    return resolve_project_dir(output, language)
}

# target → arch 只映射 nyar.CanonicalTarget.architecture，不再对 canonical 字符串
# 做 prefix/suffix/contains 反推；ABI 直接读 CanonicalTarget.abi，不再按后缀猜。
micro legion_parse_architecture(architecture: utf8) -> LegionArchitecture {
    if architecture == "x86_64" {
        return X86_64
    }
    if architecture == "aarch64" {
        return Aarch64
    }
    if architecture == "wasm32" || architecture == "wasm64" {
        return Wasm
    }
    if architecture == "clr" {
        return Clr
    }
    if architecture == "jvm" {
        return Jvm
    }
    if architecture == "ovm" {
        return Ovm
    }
    return Unknown
}

micro legion_architecture_tag(arch: LegionArchitecture) -> utf8 {
    match arch {
        case X86_64:
            return "x86_64"
        case Aarch64:
            return "aarch64"
        case Wasm:
            return "wasm"
        case Clr:
            return "clr"
        case Jvm:
            return "jvm"
        case Ovm:
            return "ovm"
        case Unknown:
            return ""
    }
}

# backend family 只由已解析架构派生，唯一所有者，不再维护第二套别名表。
micro legion_backend_family(arch: LegionArchitecture) -> LegionBackendFamily {
    match arch {
        case X86_64:
            return X86_64
        case Aarch64:
            return Aarch64
        case Wasm:
            return Wasm
        case Clr:
            return Clr
        case Jvm:
            return Jvm
        case Ovm:
            return Ovm
        case Unknown:
            return Unknown
    }
}

micro legion_backend_family_text(family: LegionBackendFamily) -> utf8 {
    match family {
        case X86_64:
            return "x86_64"
        case Aarch64:
            return "aarch64"
        case Wasm:
            return "wasm"
        case Clr:
            return "clr"
        case Jvm:
            return "jvm"
        case Ovm:
            return "ovm"
        case Unknown:
            return ""
    }
}

# 已删除 `legion_find_build_target` 的「未声明即合成空 options」回落：
# manifest 未声明 requested target 时不得伪造一个成功用的 LegionBuildTarget。
# 调用方 `legion_build_contexts` 在扫描后按声明与否结构化失败。

# 构建依赖图：使用 std.collection 的泛型有向图存储依赖关系
# 边方向为 A → B 表示 A 依赖 B
micro legion_build_dependency_graph(manifest: LegionProjectManifest, project_name: utf8) -> DirectedGraph<utf8> {
    let mut graph: DirectedGraph<utf8> = DirectedGraph::new()

    # 添加项目自身节点
    graph.add_node(project_name)

    # 根据 auto_link 添加隐式 core/std 依赖
    if manifest.auto_link_core {
        graph.add_edge(project_name, "core")
    }
    if manifest.auto_link_std {
        graph.add_edge(project_name, "std")
    }

    # 添加显式声明的依赖
    let mut di: usize = 0
    while di < manifest.dependencies.length() {
        graph.add_edge(project_name, manifest.dependencies⁅di⁆.name)
        di = di + 1
    }

    return graph
}

micro legion_dependency_names_has(names: [utf8], value: utf8) -> bool {
    let mut index: usize = 0
    while index < names.length() {
        if names⁅index⁆ == value {
            return true
        }
        index = index + 1
    }
    return false
}

# 获取项目的依赖包名称列表（不含自身）；同一局部名只保留一次，避免重复依赖边。
micro legion_dependency_names(manifest: LegionProjectManifest, project_name: utf8) -> [utf8] {
    let mut result: ArrayList<utf8> = ArrayList::new(manifest.dependencies.length() + 2)

    if manifest.auto_link_core && !legion_dependency_names_has(result.to_array(), "core") {
        result.push("core")
    }
    if manifest.auto_link_std && !legion_dependency_names_has(result.to_array(), "std") {
        result.push("std")
    }

    let mut di: usize = 0
    while di < manifest.dependencies.length() {
        let dependency_name: utf8 = manifest.dependencies⁅di⁆.name
        if dependency_name.length() > 0 && !legion_dependency_names_has(result.to_array(), dependency_name) {
            result.push(dependency_name)
        }
        di = di + 1
    }

    return result.to_array()
}

micro legion_build_contexts(
    project_dir: utf8,
    manifest_path: utf8,
    manifest: LegionProjectManifest,
    request: BuildRequest)
    -> VonParseResult<[LegionBuildContext]> {
    let targets: [utf8] = legion_manifest_targets(manifest, request.target)
    if targets.length() == 0 {
        return Fail(new_von_diagnostic(legion_resource_message("legion.build.target_missing", [], request.language), 0, 0))
    }

    let mut contexts: ArrayList<LegionBuildContext> = ArrayList::new(targets.length())
    let output_root: utf8 = match legion_output_root(project_dir, request.output, request.language) {
        case Fine(path):
            path
        case Fail(error):
            return Fail(new_von_diagnostic(error, 0, 0))
    }
    let project_name: utf8 = legion_project_name(project_dir, manifest)

    # 构建依赖图
    let dep_graph: DirectedGraph<utf8> = legion_build_dependency_graph(manifest, project_name)

    # 循环依赖检测
    if dep_graph.has_cycle() {
        return Fail(new_von_diagnostic(legion_resource_message("legion.build.dependency_cycle", [], request.language), 0, 0))
    }

    # 拓扑排序确定编译顺序（`dependency_order` 字段口径为数组，在此转换）
    let mut build_order: ArrayList<utf8> = ArrayList::new(manifest.dependencies.length() + 3)
    loop node in dep_graph.topological_sort() {
        build_order.push(node)
    }
    let dep_names: [utf8] = legion_dependency_names(manifest, project_name)

    let mut i: usize = 0
    while i < targets.length() {
        let requested: utf8 = targets⁅i⁆
        # 解析一次（01 §2.4）：语法错误、未知字段与组合冲突分类报告；
        # 规范渲染统一供输出目录、清单匹配与缓存键使用。
        let resolution: TargetResolution = legion_resolve_target(requested)
        let parsed: CanonicalTarget = match resolution {
            case Resolved { target }:
                target
            case UnknownField { field, value }:
                return Fail(new_von_diagnostic(legion_resource_message("legion.build.target_field_unknown", [
                    DiagnosticArgument { name: "field", value: field },
                    DiagnosticArgument { name: "value", value: value }
                ], request.language), 0, 0))
            case Incompatible { conflict, value }:
                return Fail(new_von_diagnostic(legion_resource_message(legion_target_conflict_key(conflict), [
                    DiagnosticArgument { name: "target", value: requested },
                    DiagnosticArgument { name: "value", value: value }
                ], request.language), 0, 0))
            case SyntaxError { issue }:
                return Fail(new_von_diagnostic(legion_resource_message(legion_target_syntax_key(issue), [
                    DiagnosticArgument { name: "target", value: requested }
                ], request.language), 0, 0))
        }
        let canonical: utf8 = canonical_target_text(parsed)
        # 简写隐含宿主合同与清单显式宿主合一（01 §2.4）：显式宿主设置与请求冲突时
        # 在计划形成前失败，不产生后端请求；平台不推出宿主，宿主也不推出平台。
        let alias_host: utf8 = target_alias_host(requested)
        let manifest_host: utf8 = manifest.host_abi.trim().to_lower()
        if alias_host.length() > 0 && manifest_host.length() > 0 && manifest_host != alias_host {
            return Fail(new_von_diagnostic(legion_resource_message("legion.build.host_abi_conflict", [
                DiagnosticArgument { name: "target", value: requested },
                DiagnosticArgument { name: "host_abi", value: manifest_host }
            ], request.language), 0, 0))
        }
        let host_abi: utf8 = if manifest_host.length() > 0 { manifest_host } else { alias_host }
        # declared options 只在 manifest 声明确实存在该 target 时赋值；
        # 未声明即失败，不得使用合成的空 options 继续构建。
        let mut declared: bool = false
        let mut declared_options: LegionBuildTargetOptions = legion_empty_build_target_options()
        let mut ti: usize = 0
        while ti < manifest.build_targets.length() {
            let candidate: LegionBuildTarget = manifest.build_targets⁅ti⁆
            if candidate.name == requested || legion_canonical_target(candidate.name) == canonical {
                declared_options = candidate.options
                declared = true
            }
            ti = ti + 1
        }
        if !declared {
            return Fail(new_von_diagnostic(legion_resource_message("legion.build.target_undeclared", [
                DiagnosticArgument { name: "target", value: requested }
            ], request.language), 0, 0))
        }
        let arch: LegionArchitecture = legion_parse_architecture(parsed.architecture)

        contexts.push(LegionBuildContext {
            project_dir: project_dir,
            manifest_path: manifest_path,
            project_name: project_name,
            canonical_target: canonical,
            host_abi: host_abi,
            resolved_target: parsed,
            output_dir: path_join(output_root, canonical),
            dependency_names: dep_names,
            dependency_order: build_order.to_array(),
            arch_tag: arch,
            abi: canonical_abi_text(parsed.abi),
            backend_family: legion_backend_family(arch),
            verbose: request.verbose,
            preferred_logical_entry: "",
            include_test_sources: false,
            build_options: declared_options,
            language: request.language
        })
        i = i + 1
    }

    return Fine(contexts.to_array())
}
