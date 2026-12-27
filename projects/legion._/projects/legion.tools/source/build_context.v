namespace legion;

using legion;

using nyar;
using std.collection;
using std.io.{IoError};
using std.types::{Result, Fine, Fail, Option, Some, None};
using std.data.text.von;

structure LegionBuildContext {
    project_dir: utf8
    manifest_path: utf8
    project_name: utf8
    canonical_target: utf8
    host_abi: utf8
    resolved_target: CanonicalTarget
    target_plan: TargetPlan
    build_host: utf8
    output_dir: utf8
    dependency_names: [utf8]
    abi: utf8
    verbose: bool
    demand: SessionDemand
    language_options: [SessionOption]
    include_test_sources: bool
    build_options: LegionBuildTargetOptions
    language: utf8
}

# 构建机事实由调用方通过可信来源（如 --build-host）提供；禁止从当前目录路径猜测平台。
micro legion_host_facts(build_host: utf8) -> HostBuildFacts {
    return host_build_facts_from_text(build_host)
}

# 简写、字段词汇与目标族规则统一在 nyar 目标解析（01 §2.4）；Legion 不再维护平行目标知识。
# `legion_canonical_target` 仅用于固定平台或已知宿主事实的规范渲染；解析失败返回空串。
micro legion_canonical_target_with_host(input: utf8, build_host: utf8) -> utf8 {
    match resolve_target_plan(input, legion_host_facts(build_host)) {
        case Plan { plan }:
            return canonical_target_text(plan.target)
        else:
            return ""
    }
}

micro legion_canonical_target(input: utf8) -> utf8 {
    return legion_canonical_target_with_host(input, "")
}

# 分类解析入口：返回完整目标计划，保留交付形式与宿主合同独立维度。
micro legion_resolve_target_plan(target: utf8, build_host: utf8) -> TargetPlanResolution {
    return resolve_target_plan(target, legion_host_facts(build_host))
}

# 清单项匹配已解析目标：两侧都走结构化目标计划，比较字段身份而非规范字符串。
micro legion_manifest_target_matches(candidate: utf8, requested: CanonicalTarget, build_host: utf8) -> bool {
    match resolve_target_plan(candidate, legion_host_facts(build_host)) {
        case Plan { plan }:
            return canonical_target_equals(plan.target, requested)
        case _:
            return false
    }
}

micro legion_requested_targets(value: utf8) -> [utf8] {
    let requested: utf8 = value.trim()
    if requested.length() == 0 || requested.to_ascii_lowercase() == "all" {
        return []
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


micro legion_output_root(project_dir: utf8, output: utf8, language: utf8) -> Result<utf8, utf8> {
    if output.trim().length() == 0 {
        return Fine(path_join(project_dir, "dist"))
    }
    return resolve_project_dir(output, language)
}

micro legion_package_order(packages: [LegionPackageInput]) -> [utf8] {
    let mut result: ArrayList<utf8> = ArrayList::new(packages.length())
    let mut index: usize = 0
    while index < packages.length() {
        result.push(packages⁅index⁆.id)
        index = index + 1
    }
    return result.to_array()
}

micro legion_dependency_requirement(manifest: LegionProjectManifest, local_name: utf8) -> LegionDependency {
    let mut index: usize = 0
    while index < manifest.dependencies.length() {
        let dep: LegionDependency = manifest.dependencies⁅index⁆
        if dep.name == local_name { return dep }
        index = index + 1
    }
    return LegionDependency { name: local_name, package_name: local_name, version: "workspace", abi: "" }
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
micro legion_dependency_names(manifest: LegionProjectManifest) -> [utf8] {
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

micro legion_demand_text(demand: SessionDemand) -> utf8 {
    match demand {
        case UnspecifiedDemand: return "unspecified"
        case NoEntries: return "empty"
        case FullCheck: return "check"
        case LibraryExports: return "exports"
        case ProgramEntry: return "main"
        case AllTests: return "tests"
        case NamedEntry { name }: return "entry:" ++ name
        case NamedTest { name }: return "test:" ++ name
    }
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
    let demand: SessionDemand = match request.demand {
        case UnspecifiedDemand: manifest.demand
        else: request.demand
    }
    let tests: bool = match demand {
        case AllTests: true
        case NamedTest { name }: true
        else: false
    }
    let project_name: utf8 = manifest.name
    let dep_names: [utf8] = legion_dependency_names(manifest)

    let mut i: usize = 0
    while i < targets.length() {
        let requested: utf8 = targets⁅i⁆
        # 解析一次（01 §2.4）：平台约束、交付形式与宿主合同分别保留；
        # 简写只解析一次，下游不再回查原始目标串猜平台。
        let plan_resolution: TargetPlanResolution = legion_resolve_target_plan(requested, request.build_host)
        let base_plan: TargetPlan = match plan_resolution {
            case Plan { plan }:
                plan
            case MissingHostFacts { requested }:
                return Fail(new_von_diagnostic(legion_resource_message("legion.build.target_incompatible", [
                    SessionOption { name: "target", value: requested },
                    SessionOption { name: "detail", value: "缺少可信构建机事实，请通过 --build-host 提供完整宿主三元组" }
                ], request.language), 0, 0))
            case InvalidHostFacts { text }:
                return Fail(new_von_diagnostic(legion_resource_message("legion.build.target_incompatible", [
                    SessionOption { name: "target", value: requested },
                    SessionOption { name: "detail", value: "构建机事实不是合法目标: " ++ text }
                ], request.language), 0, 0))
            case UnknownField { field, value }:
                return Fail(new_von_diagnostic(legion_resource_message("legion.build.target_field_unknown", [
                    SessionOption { name: "field", value: field },
                    SessionOption { name: "value", value: value }
                ], request.language), 0, 0))
            case Incompatible { detail }:
                return Fail(new_von_diagnostic(legion_resource_message("legion.build.target_incompatible", [
                    SessionOption { name: "target", value: requested },
                    SessionOption { name: "detail", value: detail }
                ], request.language), 0, 0))
            case SyntaxError { detail }:
                return Fail(new_von_diagnostic(legion_resource_message("legion.build.target_unsupported", [
                    SessionOption { name: "target", value: requested }
                ], request.language), 0, 0))
        }
        let with_contract: TargetPlanResolution = target_plan_with_host_contract(base_plan, manifest.host_abi)
        let resolved_plan: TargetPlan = match with_contract {
            case Plan { plan }:
                plan
            case Incompatible { detail }:
                return Fail(new_von_diagnostic(legion_resource_message("legion.build.target_incompatible", [
                    SessionOption { name: "target", value: requested },
                    SessionOption { name: "detail", value: detail }
                ], request.language), 0, 0))
            case UnknownField { field, value }:
                return Fail(new_von_diagnostic(legion_resource_message("legion.build.target_field_unknown", [
                    SessionOption { name: "field", value: field },
                    SessionOption { name: "value", value: value }
                ], request.language), 0, 0))
            case InvalidHostFacts { text }:
                return Fail(new_von_diagnostic(legion_resource_message("legion.build.target_incompatible", [
                    SessionOption { name: "target", value: requested },
                    SessionOption { name: "detail", value: "构建机事实不是合法目标: " ++ text }
                ], request.language), 0, 0))
            case MissingHostFacts { requested }:
                return Fail(new_von_diagnostic(legion_resource_message("legion.build.target_unsupported", [
                    SessionOption { name: "target", value: requested }
                ], request.language), 0, 0))
            case SyntaxError { detail }:
                return Fail(new_von_diagnostic(legion_resource_message("legion.build.target_unsupported", [
                    SessionOption { name: "target", value: requested }
                ], request.language), 0, 0))
        }
        let parsed: CanonicalTarget = resolved_plan.target
        # 上下文只记录合法目标计划；实现能力在发射入口检查，前端检查不受后端能力影响。
        let canonical: utf8 = canonical_target_text(parsed)
        let host_abi: utf8 = target_host_contract_text(resolved_plan.host_contract)
        # declared options 只在 manifest 声明确实存在该 target 时赋值；
        # 未声明即失败，不得使用合成的空 options 继续构建。
        let mut declared: bool = false
        let mut declared_options: LegionBuildTargetOptions = legion_empty_build_target_options()
        let mut ti: usize = 0
        while ti < manifest.build_targets.length() {
            let candidate: LegionBuildTarget = manifest.build_targets⁅ti⁆
            if candidate.name == requested || legion_manifest_target_matches(candidate.name, parsed, request.build_host) {
                declared_options = candidate.options
                declared = true
            }
            ti = ti + 1
        }
        if !declared {
            return Fail(new_von_diagnostic(legion_resource_message("legion.build.target_undeclared", [
                SessionOption { name: "target", value: requested }
            ], request.language), 0, 0))
        }

        contexts.push(LegionBuildContext {
            project_dir: project_dir,
            manifest_path: manifest_path,
            project_name: project_name,
            canonical_target: canonical,
            host_abi: host_abi,
            resolved_target: parsed,
            target_plan: resolved_plan,
            build_host: request.build_host,
            output_dir: path_join(output_root, canonical),
            dependency_names: dep_names,
            abi: canonical_abi_text(parsed.abi),
            verbose: request.verbose,
            demand: demand,
            language_options: request.language_options,
            include_test_sources: tests,
            build_options: declared_options,
            language: request.language
        })
        i = i + 1
    }

    return Fine(contexts.to_array())
}
