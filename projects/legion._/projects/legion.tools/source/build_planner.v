namespace legion;

using legion;

using nyar;
using std.io;
using std.types.{Result, Fine, Fail, Option, Some, None};
using std.text::{Utf8Builder};
using std.data.digest.{digest_hex_text, digest_sha256};
using std.data.text.von;
using std.collection::{ArrayList, sort};

structure LegionFrozenSource {
    path: utf8
    relative_path: utf8
    sha256: utf8
    source: utf8
}

structure LegionPackageDependency {
    local_name: utf8
    target_id: utf8
}

structure LegionPackageInput {
    id: utf8
    name: utf8
    directory: utf8
    dependencies: [LegionPackageDependency]
    units: [LegionFrozenSource]
}

structure LegionSourceClosurePlan {
    root_package_id: utf8
    package_names: [utf8]
    package_dirs: [utf8]
    files: [utf8]
    packages: [LegionPackageInput]
    stats: LegionPlanStats
}

# 单次构建规划的工作量计数：确定性数字，可跨构建与候选对照，
# 不进入后端请求，避免影响制品与请求快照的逐字节比较。
structure LegionPlanStats {
    workspace_entries: usize
    workspace_manifest_reads: usize
    project_manifest_reads: usize
    project_manifest_cache_hits: usize
    member_visits: usize
    dependency_lookups: usize
    dependency_cache_hits: usize
    source_file_reads: usize
}

# 源闭包累积状态：一次构建内原地追加并在结尾统一冻结，
# 避免每个包都复制已收集的数组（O(P²)/O(F²) 前缀重建）。
class SourceClosureState {
    visited_package_ids: ArrayList<utf8>
    visited_table: LegionTextTable
    package_names: ArrayList<utf8>
    name_table: LegionTextTable
    package_dirs: ArrayList<utf8>
    dir_table: LegionTextTable
    files: ArrayList<utf8>
    file_table: LegionTextTable
    packages: ArrayList<LegionPackageInput>
}

structure LegionCompilePlan {
    language_options: [SessionOption]
    project_dir: utf8
    manifest_path: utf8
    project_name: utf8
    root_package_id: utf8
    product_name: utf8
    canonical_target: utf8
    host_abi: utf8
    resolved_target: CanonicalTarget
    target_plan: TargetPlan
    output_dir: utf8
    dependency_names: [utf8]
    dependency_order: [utf8]
    abi: utf8
    demand: SessionDemand
    include_test_sources: bool
    build_options: LegionBuildTargetOptions
    language: utf8
    source_closure: LegionSourceClosurePlan
    # 冻结的 locale 资源包：会话、诊断渲染与制品交付消费同一份字节。
    locale_bundle: [u8]
}

enums LegionExecutorMode {
    Emitter
}

micro legion_executor_mode_text(mode: LegionExecutorMode) -> utf8 {
    match mode {
        case Emitter:
            return "emitter"
    }
}

structure LegionBackendExecutionRequest {
    language_options: [SessionOption]
    project_dir: utf8
    manifest_path: utf8
    project_name: utf8
    root_package_id: utf8
    product_name: utf8
    canonical_target: utf8
    host_abi: utf8
    packages: [LegionPackageInput]
    resolved_target: CanonicalTarget
    target_plan: TargetPlan
    output_dir: utf8
    dependency_names: [utf8]
    dependency_order: [utf8]
    abi: utf8
    demand: SessionDemand
    include_test_sources: bool
    build_options: LegionBuildTargetOptions
    package_count: usize
    file_count: usize
    executor_mode: LegionExecutorMode
    verbose: bool
    language: utf8
    locale_bundle: [u8]
}

structure LegionBackendExecutionResult {
    executor_kind: utf8
    success: bool
    error: utf8
    diagnostics: [LegionBuildDiagnostic]
    artifact_path: utf8
    artifact_sha256: utf8
    metadata: [SessionOption]
}

structure LegionBuildDiagnostic {
    diagnostic: SessionDiagnostic
    package_id: utf8
    relative_path: utf8
    source_sha256: utf8
}

micro text_list_contains(items: [utf8], value: utf8) -> bool {
    # 0-based cursor → cardinal/offset subscript `⁅ ⁆` (not ordinal `[]`).
    let mut index: usize = 0
    while index < items.length() {
        if items⁅index⁆ == value {
            return true
        }
        index = index + 1
    }
    return false
}

micro push_unique_text(items: [utf8], value: utf8) -> [utf8] {
    if text_list_contains(items, value) {
        return items
    }
    let mut result: ArrayList<utf8> = ArrayList::new(items.length() + 1)
    let mut index: usize = 0
    while index < items.length() {
        result.push(items⁅index⁆)
        index = index + 1
    }
    result.push(value)
    return result.to_array()
}

micro sort_texts(mut values: [utf8]) -> unit {
    sort(values)
}

micro parent_path(path: utf8) -> utf8 {
    let normalized: utf8 = normalize_path(path)
    let parts: [utf8] = normalized.split("/")
    let mut last_index: i32 = parts.length() as i32 - 1
    while last_index >= 0 {
        if parts⁅last_index as usize⁆.length() > 0 {
            break
        }
        last_index = last_index - 1
    }

    if last_index <= 0 {
        return ""
    }

    let mut result: utf8 = ""
    let mut i: usize = 0
    while i < last_index as usize {
        let part: utf8 = parts⁅i⁆
        if part.length() > 0 {
            if result.length() == 0 {
                result = part
            }
            else {
                result = path_join(result, part)
            }
        }
        i = i + 1
    }
    return result
}

micro find_workspace_manifest_path(project_dir: utf8) -> utf8 {
    let mut current: utf8 = normalize_path(project_dir)
    while current.length() > 0 {
        let candidate: utf8 = path_join(current, "legions.von")
        if std.io.file_exists(candidate) {
            return candidate
        }

        let parent: utf8 = parent_path(current)
        if parent.length() == 0 || parent == current {
            return ""
        }
        current = parent
    }
    return ""
}

micro workspace_root_dir(workspace_manifest_path: utf8) -> utf8 {
    return parent_path(workspace_manifest_path)
}

micro collect_project_source_files(project_dir: utf8, include_test_sources: bool, language: utf8) -> VonParseResult<[utf8]> {
    let mut result: ArrayList<utf8> = ArrayList::new(64)
    let roots: [utf8] = if include_test_sources { ["source", "script", "test"] } else { ["source", "script"] }
    let patterns: [utf8] = ["*.v", "*.ggs", "*.s"]
    let mut root_idx: usize = 0
    while root_idx < roots.length() {
        let directory: utf8 = path_join(project_dir, roots⁅root_idx⁆)
        if std.io.directory_exists(directory) {
            let mut pattern_idx: usize = 0
            while pattern_idx < patterns.length() {
                let pattern: utf8 = patterns⁅pattern_idx⁆
                match std.io.get_files(directory, pattern, true) {
                    case Fine(files):
                        let mut file_idx: usize = 0
                        while file_idx < files.length() {
                            let normalized: utf8 = normalize_path(files⁅file_idx⁆)
                            if !result.contains(normalized) {
                                result.push(normalized)
                            }
                            file_idx = file_idx + 1
                        }
                    case Fail(error):
                        return Fail(new_von_diagnostic(legion_resource_message("legion.plan.source_enumerate_failed", [
                            SessionOption { name: "directory", value: directory },
                            SessionOption { name: "pattern", value: pattern }
                        ], language), 0, 0))
                }
                pattern_idx = pattern_idx + 1
            }
        }
        root_idx = root_idx + 1
    }
    let mut sorted: [utf8] = result.to_array()
    sort_texts(sorted)
    return Fine(sorted)
}

# ── 单次构建会话的工程索引 ─────────────────────────────────────────────
# 同一次构建中，工作区清单、成员名、包清单与自动关联默认值只读取解析一次。
# 依赖解析查询索引而不是逐边重扫工作区；索引不跨构建复用，语义上保留
# 嵌套工作区、声明名和版本约束、歧义诊断、缺失缓存与循环防护。

# 开放寻址文本表：键为 utf8，值为 i64（通常为存储列表下标 + 1，0 可作缺失标记）。
class LegionTextTable {
    keys: ArrayList<utf8>
    values: ArrayList<i64>
}

micro legion_text_hash(text: utf8) -> usize {
    let bytes: [u8] = text.bytes()
    let mut hash: usize = 2166136261
    let mut index: usize = 0
    while index < bytes.length() {
        hash = hash ^ (bytes⁅index⁆ as usize)
        hash = hash * 16777619
        index = index + 1
    }
    return hash
}

micro legion_text_table_new(hint: usize) -> LegionTextTable {
    let mut capacity: usize = 16
    while capacity < hint * 2 + 8 {
        capacity = capacity * 2
    }
    let mut keys: ArrayList<utf8> = ArrayList::new(capacity)
    let mut values: ArrayList<i64> = ArrayList::new(capacity)
    let mut index: usize = 0
    while index < capacity {
        keys.push("")
        values.push(-1)
        index = index + 1
    }
    return LegionTextTable { keys: keys, values: values }
}

micro legion_text_table_find(table: LegionTextTable, key: utf8) -> i64 {
    if key.length() == 0 {
        return -1
    }
    let capacity: usize = table.keys.length()
    let mut slot: usize = legion_text_hash(key) % capacity
    let mut probes: usize = 0
    while probes < capacity {
        let current: utf8 = table.keys⁅slot⁆
        if current.length() == 0 {
            return -1
        }
        if current == key {
            return table.values⁅slot⁆
        }
        slot = (slot + 1) % capacity
        probes = probes + 1
    }
    return -1
}

micro legion_text_table_insert_raw(
    mut keys: ArrayList<utf8>,
    mut values: ArrayList<i64>,
    key: utf8,
    value: i64
) -> unit {
    let capacity: usize = keys.length()
    let mut slot: usize = legion_text_hash(key) % capacity
    let mut probes: usize = 0
    while probes < capacity {
        let current: utf8 = keys⁅slot⁆
        if current.length() == 0 || current == key {
            keys⁅slot⁆ = key
            values⁅slot⁆ = value
            return
        }
        slot = (slot + 1) % capacity
        probes = probes + 1
    }
}

micro legion_text_table_put(mut table: LegionTextTable, key: utf8, value: i64) -> unit {
    if key.length() == 0 {
        return
    }
    let capacity: usize = table.keys.length()
    let mut count: usize = 0
    let mut index: usize = 0
    while index < capacity {
        if table.keys⁅index⁆.length() > 0 {
            count = count + 1
        }
        index = index + 1
    }
    if (count + 1) * 2 >= capacity {
        let mut old_keys: ArrayList<utf8> = ArrayList::new(count)
        let mut old_values: ArrayList<i64> = ArrayList::new(count)
        index = 0
        while index < capacity {
            let current: utf8 = table.keys⁅index⁆
            if current.length() > 0 {
                old_keys.push(current)
                old_values.push(table.values⁅index⁆)
            }
            index = index + 1
        }
        let grown: usize = capacity * 2
        while table.keys.length() < grown {
            table.keys.push("")
            table.values.push(-1)
        }
        index = 0
        while index < grown {
            table.keys⁅index⁆ = ""
            table.values⁅index⁆ = -1
            index = index + 1
        }
        index = 0
        while index < old_keys.length() {
            legion_text_table_insert_raw(table.keys, table.values, old_keys⁅index⁆, old_values⁅index⁆)
            index = index + 1
        }
    }
    legion_text_table_insert_raw(table.keys, table.values, key, value)
}

# 工作区成员 SDK 事实：建条目时从已解析成员清单捕获，供 SDK 查找直接扫描，
# 不再为每个成员以另一组 auto_link 标志回读并重解析清单。
structure LegionWorkspaceSdkMember {
    origin: utf8
    name: utf8
    sdk_kind: LegionSdkKind
    sdk_targets: [utf8]
}

# Workspace discovery records all named candidates, including nested packages.
# flat_dirs 为按成员顺序深度优先展开的成员目录，供 SDK 查找复用。
class LegionWorkspaceEntry {
    path: utf8
    members: [utf8]
    auto_link: WorkspaceAutoLinkResult
    candidates: PackageCandidates
    flat_dirs: ArrayList<utf8>
    sdk_members: ArrayList<LegionWorkspaceSdkMember>
}

# 工程会话索引：所有缓存的键都是本次构建内的确定性输入。
class LegionWorkspaceIndex {
    workspace_paths: LegionTextTable
    workspace_entries: ArrayList<LegionWorkspaceEntry>
    workspace_documents: ArrayList<LegionWorkspaceDocument>
    document_keys: LegionTextTable
    auto_link_keys: LegionTextTable
    auto_link_values: ArrayList<WorkspaceAutoLinkResult>
    building_workspaces: ArrayList<utf8>
    project_keys: LegionTextTable
    project_manifests: ArrayList<LegionProjectManifest>
    chain_keys: LegionTextTable
    chains: ArrayList<[utf8]>
    resolve_keys: LegionTextTable
    resolve_values: ArrayList<utf8>
    sdk_keys: LegionTextTable
    sdk_values: ArrayList<utf8>
    workspace_manifest_reads: usize
    project_manifest_reads: usize
    project_manifest_cache_hits: usize
    member_visits: usize
    dependency_lookups: usize
    dependency_cache_hits: usize
    source_file_reads: usize
}

micro legion_workspace_index_new() -> LegionWorkspaceIndex {
    return LegionWorkspaceIndex {
        workspace_paths: legion_text_table_new(4),
        workspace_entries: ArrayList::new(4),
        workspace_documents: ArrayList::new(4),
        document_keys: legion_text_table_new(4),
        auto_link_keys: legion_text_table_new(8),
        auto_link_values: ArrayList::new(8),
        building_workspaces: ArrayList::new(0),
        project_keys: legion_text_table_new(16),
        project_manifests: ArrayList::new(16),
        chain_keys: legion_text_table_new(4),
        chains: ArrayList::new(4),
        resolve_keys: legion_text_table_new(16),
        resolve_values: ArrayList::new(16),
        sdk_keys: legion_text_table_new(2),
        sdk_values: ArrayList::new(2),
        workspace_manifest_reads: 0,
        project_manifest_reads: 0,
        project_manifest_cache_hits: 0,
        member_visits: 0,
        dependency_lookups: 0,
        dependency_cache_hits: 0,
        source_file_reads: 0
    }
}

micro legion_plan_stats_from_index(index: LegionWorkspaceIndex) -> LegionPlanStats {
    return LegionPlanStats {
        workspace_entries: index.workspace_entries.length(),
        workspace_manifest_reads: index.workspace_manifest_reads,
        project_manifest_reads: index.project_manifest_reads,
        project_manifest_cache_hits: index.project_manifest_cache_hits,
        member_visits: index.member_visits,
        dependency_lookups: index.dependency_lookups,
        dependency_cache_hits: index.dependency_cache_hits,
        source_file_reads: index.source_file_reads
    }
}

micro legion_workspace_document_cached(
    mut index: LegionWorkspaceIndex,
    path: utf8,
    language: utf8
) -> VonParseResult<LegionWorkspaceDocument> {
    let found: i64 = legion_text_table_find(index.document_keys, path)
    if found >= 0 {
        return Fine(index.workspace_documents⁅(found - 1) as usize⁆)
    }
    index.workspace_manifest_reads = index.workspace_manifest_reads + 1
    match legion_read_workspace_document(path, language) {
        case Fine(document):
            index.workspace_documents.push(document)
            legion_text_table_put(index.document_keys, path, index.workspace_documents.length() as i64)
            return Fine(document)
        case Fail(error):
            return Fail(error)
    }
}

micro legion_workspace_document_auto_link(
    mut index: LegionWorkspaceIndex,
    path: utf8,
    language: utf8
) -> WorkspaceAutoLinkResult {
    match legion_workspace_document_cached(index, path, language) {
        case Fine(document):
            return document.auto_link
        case Fail(_):
            return WorkspaceAutoLinkResult { core: false, std: false, has_default: false }
    }
}

# 成员目录所属工作区的 auto_link 默认值：目录自身有 `legions.von` 时优先使用它。
# 结果按成员目录缓存，依赖边查询不重复做路径存在性检查与清单读取。
micro legion_workspace_auto_link_for_member(
    mut index: LegionWorkspaceIndex,
    member_dir: utf8,
    language: utf8
) -> WorkspaceAutoLinkResult {
    let cached: i64 = legion_text_table_find(index.auto_link_keys, member_dir)
    if cached >= 0 {
        return index.auto_link_values⁅(cached - 1) as usize⁆
    }
    let mut result: WorkspaceAutoLinkResult = WorkspaceAutoLinkResult { core: false, std: false, has_default: false }
    let own_workspace: utf8 = path_join(member_dir, "legions.von")
    if std.io.file_exists(own_workspace) {
        result = legion_workspace_document_auto_link(index, own_workspace, language)
    }
    else {
        let workspace_path: utf8 = find_workspace_manifest_path(member_dir)
        if workspace_path.length() > 0 {
            result = legion_workspace_document_auto_link(index, workspace_path, language)
        }
    }
    index.auto_link_values.push(result)
    legion_text_table_put(index.auto_link_keys, member_dir, index.auto_link_values.length() as i64)
    return result
}

micro legion_project_manifest_cached(
    mut index: LegionWorkspaceIndex,
    path: utf8,
    auto_core: bool,
    auto_std: bool,
    auto_default: bool,
    language: utf8
) -> VonParseResult<LegionProjectManifest> {
    let mut key: utf8 = path
    if auto_core {
        key = key ++ "|c"
    }
    if auto_std {
        key = key ++ "|s"
    }
    if auto_default {
        key = key ++ "|d"
    }
    let found: i64 = legion_text_table_find(index.project_keys, key)
    if found >= 0 {
        index.project_manifest_cache_hits = index.project_manifest_cache_hits + 1
        return Fine(index.project_manifests⁅(found - 1) as usize⁆)
    }
    index.project_manifest_reads = index.project_manifest_reads + 1
    match legion_read_project_manifest(path, auto_core, auto_std, auto_default, language) {
        case Fine(manifest):
            index.project_manifests.push(manifest)
            legion_text_table_put(index.project_keys, key, index.project_manifests.length() as i64)
            return Fine(manifest)
        case Fail(error):
            return Fail(error)
    }
}


# 取得或建立工作区条目：一次遍历成员建立名称索引，嵌套工作区在成员位置展开。
micro legion_workspace_entry(
    mut index: LegionWorkspaceIndex,
    workspace_path: utf8,
    language: utf8
) -> Option<usize> {
    let cached: i64 = legion_text_table_find(index.workspace_paths, workspace_path)
    if cached >= 0 {
        return Some((cached - 1) as usize)
    }
    if index.building_workspaces.contains(workspace_path) {
        return None
    }
    match legion_workspace_document_cached(index, workspace_path, language) {
        case Fail(_):
            return None
        case Fine(document):
            index.building_workspaces.push(workspace_path)
            let workspace_dir: utf8 = workspace_root_dir(workspace_path)
            let mut candidates: PackageCandidates = PackageCandidates::new()
            let mut flat_dirs: ArrayList<utf8> = ArrayList::new(document.members.length())
            let mut sdk_members: ArrayList<LegionWorkspaceSdkMember> = ArrayList::new(document.members.length())
            let mut member_index: usize = 0
            while member_index < document.members.length() {
                let member_dir: utf8 = path_join(workspace_dir, document.members⁅member_index⁆)
                let member_manifest_path: utf8 = path_join(member_dir, "legion.von")
                index.member_visits = index.member_visits + 1
                if std.io.file_exists(member_manifest_path) {
                    let member_own_workspace: utf8 = path_join(member_dir, "legions.von")
                    let auto_link: WorkspaceAutoLinkResult = if std.io.file_exists(member_own_workspace) {
                        legion_workspace_document_auto_link(index, member_own_workspace, language)
                    }
                    else {
                        document.auto_link
                    }
                    match legion_project_manifest_cached(index, member_manifest_path, auto_link.core, auto_link.std, auto_link.has_default, language) {
                        case Fine(member_manifest):
                            candidates.add(PackageCandidate {
                                name: member_manifest.name, version: member_manifest.version,
                                abi: member_manifest.host_abi, origin: member_dir
                            })
                            flat_dirs.push(member_dir)
                            sdk_members.push(LegionWorkspaceSdkMember {
                                origin: member_dir,
                                name: member_manifest.name,
                                sdk_kind: member_manifest.sdk_kind,
                                sdk_targets: member_manifest.sdk_targets
                            })
                        case Fail(_):
                            ()
                    }
                }
                else {
                    let nested_workspace: utf8 = path_join(member_dir, "legions.von")
                    if std.io.file_exists(nested_workspace) {
                        let nested_index: Option<usize> = legion_workspace_entry(index, nested_workspace, language)
                        if nested_index.is_some() {
                            let nested_entry: LegionWorkspaceEntry = index.workspace_entries⁅nested_index.unwrap()⁆
                            candidates.extend(nested_entry.candidates)
                            let mut nested_flat_index: usize = 0
                            while nested_flat_index < nested_entry.flat_dirs.length() {
                                flat_dirs.push(nested_entry.flat_dirs⁅nested_flat_index⁆)
                                nested_flat_index = nested_flat_index + 1
                            }
                            let mut nested_sdk_index: usize = 0
                            while nested_sdk_index < nested_entry.sdk_members.length() {
                                sdk_members.push(nested_entry.sdk_members⁅nested_sdk_index⁆)
                                nested_sdk_index = nested_sdk_index + 1
                            }
                        }
                    }
                }
                member_index = member_index + 1
            }
            index.building_workspaces.pop()
            let entry: LegionWorkspaceEntry = LegionWorkspaceEntry {
                path: workspace_path,
                members: document.members,
                auto_link: document.auto_link,
                candidates: candidates,
                flat_dirs: flat_dirs,
                sdk_members: sdk_members
            }
            index.workspace_entries.push(entry)
            let entry_slot: i64 = index.workspace_entries.length() as i64
            legion_text_table_put(index.workspace_paths, workspace_path, entry_slot)
            return Some((entry_slot - 1) as usize)
    }
}

micro legion_package_instance_id(directory: utf8, manifest: LegionProjectManifest) -> utf8 {
    return normalize_path(directory) ++ "|" ++ manifest.name ++ "@" ++ manifest.version ++ "#" ++ manifest.source_sha256
}

# 工程目录向上可用的工作区清单链（最近者在前），每个目录在一次构建内只计算一次。
micro legion_workspace_chain_cached(
    mut index: LegionWorkspaceIndex,
    project_dir: utf8,
    language: utf8
) -> i64 {
    let found: i64 = legion_text_table_find(index.chain_keys, project_dir)
    if found >= 0 {
        return found - 1
    }
    let mut chain: ArrayList<utf8> = ArrayList::new(0)
    let mut workspace_manifest_path: utf8 = find_workspace_manifest_path(project_dir)
    while workspace_manifest_path.length() > 0 {
        chain.push(workspace_manifest_path)
        # 嵌套工作区（如 nyar._）不列出外层的 std/core，需要向上爬到下一个 legions.von。
        let workspace_dir: utf8 = workspace_root_dir(workspace_manifest_path)
        let mut climb: utf8 = parent_path(workspace_dir)
        let mut next_workspace: utf8 = ""
        while climb.length() > 0 {
            let candidate: utf8 = path_join(climb, "legions.von")
            if std.io.file_exists(candidate) && candidate != workspace_manifest_path {
                next_workspace = candidate
                break
            }
            let parent: utf8 = parent_path(climb)
            if parent.length() == 0 || parent == climb {
                break
            }
            climb = parent
        }
        workspace_manifest_path = next_workspace
    }
    index.chains.push(chain.to_array())
    legion_text_table_put(index.chain_keys, project_dir, index.chains.length() as i64)
    return (index.chains.length() as i64) - 1
}

# Local names are edge identities. Only the declared package name selects candidates.
micro legion_workspace_requirement(dep: LegionDependency) -> PackageRequirement {
    let mut version: Option<utf8> = None
    let mut spec: utf8 = dep.version.trim()
    if spec.starts_with("workspace:") { spec = spec.slice(10, spec.length() - 10) }
    if spec != "" && spec != "workspace" && spec != "*" { version = Some(spec) }
    let mut abi: Option<utf8> = None
    if dep.abi != "" { abi = Some(dep.abi) }
    return PackageRequirement { name: dep.package_name, version: version, abi: abi }
}

micro resolve_workspace_member_dir(
    mut index: LegionWorkspaceIndex, project_dir: utf8, dep: LegionDependency, language: utf8
) -> VonParseResult<utf8> {
    let requirement: PackageRequirement = legion_workspace_requirement(dep)
    let cache_key: utf8 = "{project_dir.length()}:{project_dir}{dep.package_name.length()}:{dep.package_name}{dep.version.length()}:{dep.version}{dep.abi.length()}:{dep.abi}"
    index.dependency_lookups = index.dependency_lookups + 1
    let cached: i64 = legion_text_table_find(index.resolve_keys, cache_key)
    if cached >= 0 {
        index.dependency_cache_hits = index.dependency_cache_hits + 1
        return Fine(index.resolve_values⁅cached as usize⁆)
    }
    let chain_index: i64 = legion_workspace_chain_cached(index, project_dir, language)
    if chain_index >= 0 {
        let chain: [utf8] = index.chains⁅chain_index as usize⁆
        let mut cursor: usize = 0
        while cursor < chain.length() {
            let slot: Option<usize> = legion_workspace_entry(index, chain⁅cursor⁆, language)
            if slot.is_some() {
                let entry: LegionWorkspaceEntry = index.workspace_entries⁅slot.unwrap()⁆
                match entry.candidates.resolve(requirement) {
                    case PackageSelected { candidate }:
                        legion_text_table_put(index.resolve_keys, cache_key, index.resolve_values.length() as i64)
                        index.resolve_values.push(candidate.origin)
                        return Fine(candidate.origin)
                    case PackageAmbiguous { first, second }:
                        return Fail(new_von_diagnostic(legion_resource_message("legion.plan.dependency_ambiguous", [
                            SessionOption { name: "dependency", value: dep.name },
                            SessionOption { name: "first", value: first },
                            SessionOption { name: "second", value: second }
                        ], language), 0, 0))
                    case PackageUnsatisfied:
                        return Fail(new_von_diagnostic(legion_resource_message("legion.plan.dependency_unsatisfied", [
                            SessionOption { name: "package", value: dep.package_name },
                            SessionOption { name: "version", value: dep.version },
                            SessionOption { name: "abi", value: dep.abi }
                        ], language), 0, 0))
                    case PackageAbsent: ()
                }
            }
            cursor = cursor + 1
        }
    }
    return Fail(new_von_diagnostic(legion_resource_message("legion.plan.dependency_dir_missing", [
        SessionOption { name: "dependency", value: dep.package_name }
    ], language), 0, 0))
}

micro collect_source_closure_recursive(
    mut index: LegionWorkspaceIndex,
    project_dir: utf8,
    manifest: LegionProjectManifest,
    include_test_sources: bool,
    state: SourceClosureState,
    active_dirs: [utf8],
    language: utf8,
    verbose: bool
) -> VonParseResult<bool> {
    let project_name: utf8 = manifest.name
    let directory: utf8 = normalize_path(project_dir)
    let instance_id: utf8 = legion_package_instance_id(project_dir, manifest)
    if text_list_contains(active_dirs, directory) {
        return Fail(new_von_diagnostic(legion_resource_message("legion.plan.dependency_cycle", [
            SessionOption { name: "directory", value: directory }
        ], language), 0, 0))
    }
    if legion_text_table_find(state.visited_table, instance_id) >= 0 {
        return Fine(true)
    }

    state.visited_package_ids.push(instance_id)
    legion_text_table_put(state.visited_table, instance_id, state.visited_package_ids.length() as i64)
    if legion_text_table_find(state.name_table, project_name) < 0 {
        state.package_names.push(project_name)
        legion_text_table_put(state.name_table, project_name, state.package_names.length() as i64)
    }
    if legion_text_table_find(state.dir_table, directory) < 0 {
        state.package_dirs.push(directory)
        legion_text_table_put(state.dir_table, directory, state.package_dirs.length() as i64)
    }
    let enumeration_started: i64 = if verbose { std.io.monotonic() } else { 0 }
    if verbose { std.io.print_line("legion.stage source_enumeration.begin package={project_name}") }
    let project_files: [utf8] = match collect_project_source_files(project_dir, include_test_sources, language) {
        case Fine(entries):
            entries
        case Fail(error):
            return Fail(error)
    }
    if verbose {
        std.io.print_line("legion.stage source_enumeration.end {std.io.monotonic() - enumeration_started}ms package={project_name} files={project_files.length()}")
        std.io.print_line("legion.stage source_files.begin package={project_name}")
    }
    let mut package_units: ArrayList<LegionFrozenSource> = ArrayList::new(project_files.length())
    let prefix: utf8 = if directory.ends_with("/") { directory } else { directory ++ "/" }
    let mut file_idx: usize = 0
    let mut source_bytes: usize = 0
    let mut read_text_ms: i64 = 0
    let mut digest_ms: i64 = 0
    let mut last_progress: i64 = if verbose { std.io.monotonic() } else { 0 }
    while file_idx < project_files.length() {
        let path: utf8 = project_files⁅file_idx⁆
        if !path.starts_with(prefix) || path.length() <= prefix.length() {
            return Fail(new_von_diagnostic(legion_resource_message("legion.plan.source_outside_package", [
                SessionOption { name: "path", value: path }
            ], language), 0, 0))
        }
        if legion_text_table_find(state.file_table, path) < 0 {
            state.files.push(path)
            legion_text_table_put(state.file_table, path, state.files.length() as i64)
        }
        let read_started: i64 = if verbose { std.io.monotonic() } else { 0 }
        match std.io.read_file_text(path) {
            case Fine(source):
                let digest_started: i64 = if verbose { std.io.monotonic() } else { 0 }
                let bytes: [u8] = source.bytes()
                let sha256: utf8 = digest_hex_text(digest_sha256(bytes))
                if verbose {
                    let now: i64 = std.io.monotonic()
                    read_text_ms = read_text_ms + (digest_started - read_started)
                    digest_ms = digest_ms + (now - digest_started)
                    source_bytes = source_bytes + bytes.length()
                    if now - last_progress >= 1000 {
                        std.io.print_line("legion.stage source_files.progress package={project_name} files={file_idx + 1} bytes={source_bytes} read_text_ms={read_text_ms} digest_ms={digest_ms} last_file={path}")
                        last_progress = now
                    }
                }
                index.source_file_reads = index.source_file_reads + 1
                package_units.push(LegionFrozenSource {
                    path: path,
                    relative_path: path.slice(prefix.length(), path.length() - prefix.length()),
                    sha256: sha256,
                    source: source
                })
            case Fail(error):
                return Fail(new_von_diagnostic(legion_resource_message("legion.plan.freeze_source_failed", [
                    SessionOption { name: "path", value: path }
                ], language), 0, 0))
        }
        file_idx = file_idx + 1
    }
    if verbose {
        std.io.print_line("legion.stage source_files.end package={project_name} files={file_idx} bytes={source_bytes} read_text_ms={read_text_ms} digest_ms={digest_ms}")
    }

    let mut dependency_names: [utf8] = legion_dependency_names(manifest)
    sort_texts(dependency_names)
    let active: [utf8] = push_unique_text(active_dirs, directory)
    let mut dependencies: ArrayList<LegionPackageDependency> = ArrayList::new(dependency_names.length())
    let mut dep_idx: usize = 0
    while dep_idx < dependency_names.length() {
        let dependency_name: utf8 = dependency_names⁅dep_idx⁆
        let dependency: LegionDependency = legion_dependency_requirement(manifest, dependency_name)
        let dependency_dir: utf8 = match resolve_workspace_member_dir(index, project_dir, dependency, language) {
            case Fine(path): path
            case Fail(error): return Fail(error)
        }

        let dependency_manifest_path: utf8 = path_join(dependency_dir, "legion.von")
        let auto_link: WorkspaceAutoLinkResult = legion_workspace_auto_link_for_member(index, dependency_dir, language)
        let auto_core: bool = auto_link.core
        let auto_std: bool = auto_link.std
        let auto_has_default: bool = auto_link.has_default
        match legion_project_manifest_cached(index, dependency_manifest_path, auto_core, auto_std, auto_has_default, language) {
            case Fine(dependency_manifest):
                let dependency_instance_id: utf8 = legion_package_instance_id(dependency_dir, dependency_manifest)
                dependencies.push(LegionPackageDependency { local_name: dependency_name, target_id: dependency_instance_id })
                match collect_source_closure_recursive(
                    index,
                    dependency_dir,
                    dependency_manifest,
                    false,
                    state,
                    active,
                    language,
                    verbose) {
                    case Fine(visited_dependency):
                        ()
                    case Fail(error):
                        return Fail(error)
                }
            case Fail(error):
                return Fail(error)
        }
        dep_idx = dep_idx + 1
    }

    state.packages.push(LegionPackageInput {
        id: instance_id,
        name: project_name,
        directory: directory,
        dependencies: dependencies.to_array(),
        units: package_units.to_array()
    })
    return Fine(true)
}

micro legion_find_default_sdk_in_workspace_cached(
    mut index: LegionWorkspaceIndex,
    workspace_manifest_path: utf8,
    requested_target: CanonicalTarget,
    build_host: utf8,
    language: utf8
) -> VonParseResult<utf8> {
    # 候选 SDK 目标可能是 native/node 简写，其解析消费 build_host 事实；缓存键必须带上
    # 构建机事实，避免同一索引内交叉构建把不同宿主解析出的简写目标结果混用。
    let requested_key: utf8 = workspace_manifest_path ++ "|" ++ canonical_target_text(requested_target) ++ "|" ++ build_host
    let cached: i64 = legion_text_table_find(index.sdk_keys, requested_key)
    if cached >= 0 {
        if cached == 0 {
            return Fine("")
        }
        return Fine(index.sdk_values⁅(cached - 1) as usize⁆)
    }
    let mut result: utf8 = ""
    let mut origin: utf8 = ""
    let entry_index: Option<usize> = legion_workspace_entry(index, workspace_manifest_path, language)
    if entry_index.is_some() {
        let entry: LegionWorkspaceEntry = index.workspace_entries⁅entry_index.unwrap()⁆
        let mut member_index: usize = 0
        while member_index < entry.sdk_members.length() {
            let member: LegionWorkspaceSdkMember = entry.sdk_members⁅member_index⁆
            match member.sdk_kind {
                case DistributionDefault:
                    let mut eligible: bool = member.sdk_targets.length() == 0
                    let mut target_index: usize = 0
                    while target_index < member.sdk_targets.length() && !eligible {
                        eligible = legion_manifest_target_matches(member.sdk_targets⁅target_index⁆, requested_target, build_host)
                        target_index = target_index + 1
                    }
                    if eligible {
                        if origin != "" && origin != member.origin {
                            return Fail(new_von_diagnostic(legion_resource_message("legion.plan.dependency_ambiguous", [
                                SessionOption { name: "dependency", value: "distribution-default" },
                                SessionOption { name: "first", value: origin },
                                SessionOption { name: "second", value: member.origin }
                            ], language), 0, 0))
                        }
                        origin = member.origin
                        result = member.name
                    }
                else:
                    ()
            }
            member_index = member_index + 1
        }
    }
    if result.length() > 0 {
        index.sdk_values.push(result)
        legion_text_table_put(index.sdk_keys, requested_key, index.sdk_values.length() as i64)
    }
    else {
        legion_text_table_put(index.sdk_keys, requested_key, 0)
    }
    return Fine(result)
}

micro legion_root_default_sdk(
    mut index: LegionWorkspaceIndex,
    project_dir: utf8,
    requested_target: CanonicalTarget,
    build_host: utf8,
    language: utf8
) -> VonParseResult<utf8> {
    let chain_index: i64 = legion_workspace_chain_cached(index, project_dir, language)
    if chain_index < 0 {
        return Fine("")
    }
    let chain: [utf8] = index.chains⁅chain_index as usize⁆
    let mut cursor: usize = 0
    while cursor < chain.length() {
        match legion_find_default_sdk_in_workspace_cached(index, chain⁅cursor⁆, requested_target, build_host, language) {
            case Fine(hit):
                if hit.length() > 0 { return Fine(hit) }
            case Fail(error): return Fail(error)
        }
        cursor = cursor + 1
    }
    return Fine("")
}

micro collect_source_closure(context: LegionBuildContext, manifest: LegionProjectManifest) -> VonParseResult<LegionSourceClosurePlan> {
    let index: LegionWorkspaceIndex = legion_workspace_index_new()
    return collect_source_closure_with_index(context, manifest, index)
}

# 复用构建会话内的工作区索引：同一命令内的多个编译计划共享清单与成员索引，
# 不再为每个计划重新遍历工作区、重读并重解析清单。
micro collect_source_closure_with_index(
    context: LegionBuildContext,
    manifest: LegionProjectManifest,
    index: LegionWorkspaceIndex
) -> VonParseResult<LegionSourceClosurePlan> {
    let state: SourceClosureState = SourceClosureState {
        visited_package_ids: ArrayList::new(0),
        visited_table: legion_text_table_new(16),
        package_names: ArrayList::new(16),
        name_table: legion_text_table_new(16),
        package_dirs: ArrayList::new(16),
        dir_table: legion_text_table_new(16),
        files: ArrayList::new(256),
        file_table: legion_text_table_new(256),
        packages: ArrayList::new(16)
    }
    let sdk_started: i64 = if context.verbose { std.io.monotonic() } else { 0 }
    if context.verbose { std.io.print_line("legion.stage sdk_resolution.begin") }
    let default_sdk: utf8 = match legion_root_default_sdk(index, context.project_dir, context.resolved_target, context.build_host, context.language) {
        case Fine(name): name
        case Fail(error): return Fail(error)
    }
    if context.verbose { std.io.print_line("legion.stage sdk_resolution.end {std.io.monotonic() - sdk_started}ms") }
    let effective_manifest: LegionProjectManifest = legion_manifest_with_dependency(manifest, default_sdk)

    match collect_source_closure_recursive(
        index,
        context.project_dir,
        effective_manifest,
        context.include_test_sources,
        state,
        [],
        context.language,
        context.verbose) {
        case Fail(error):
            return Fail(error)
        case Fine(ok):
            let mut files: [utf8] = state.files.to_array()
            sort_texts(files)
            return Fine(LegionSourceClosurePlan {
                root_package_id: legion_package_instance_id(context.project_dir, effective_manifest),
                package_names: state.package_names.to_array(),
                package_dirs: state.package_dirs.to_array(),
                files: files,
                packages: state.packages.to_array(),
                stats: legion_plan_stats_from_index(index)
            })
    }
}

micro build_compile_plan(context: LegionBuildContext, manifest: LegionProjectManifest) -> VonParseResult<LegionCompilePlan> {
    let index: LegionWorkspaceIndex = legion_workspace_index_new()
    return build_compile_plan_with_index(context, manifest, index)
}

micro build_compile_plan_with_index(
    context: LegionBuildContext,
    manifest: LegionProjectManifest,
    index: LegionWorkspaceIndex
) -> VonParseResult<LegionCompilePlan> {
    let closure_started: i64 = if context.verbose { std.io.monotonic() } else { 0 }
    if context.verbose { std.io.print_line("legion.stage source_closure.begin") }
    match collect_source_closure_with_index(context, manifest, index) {
        case Fine(source_closure):
            if context.verbose {
                std.io.print_line("legion.stage source_closure.end {std.io.monotonic() - closure_started}ms packages={source_closure.packages.length()} files={source_closure.files.length()}")
            }
            if source_closure.files.length() == 0 {
                return Fail(new_von_diagnostic(legion_resource_message("legion.plan.no_sources", [], context.language), 0, 0))
            }

            let product_name: utf8 = if manifest.product.length() > 0 { manifest.product } else { context.project_name }
            let locale_started: i64 = if context.verbose { std.io.monotonic() } else { 0 }
            if context.verbose { std.io.print_line("legion.stage locale_bundle.begin") }
            let frozen_locale_bundle: [u8] = legion_locale_bundle_for_packages(source_closure.packages)
            if context.verbose {
                std.io.print_line("legion.stage locale_bundle.end {std.io.monotonic() - locale_started}ms bytes={frozen_locale_bundle.length()}")
            }
            let plan: LegionCompilePlan = LegionCompilePlan {
                project_dir: context.project_dir,
                manifest_path: context.manifest_path,
                project_name: context.project_name,
                root_package_id: source_closure.root_package_id,
                product_name: product_name,
                canonical_target: context.canonical_target,
                host_abi: context.host_abi,
                resolved_target: context.resolved_target,
                target_plan: context.target_plan,
                output_dir: context.output_dir,
                dependency_names: context.dependency_names,
                dependency_order: legion_package_order(source_closure.packages),
                abi: context.abi,
                demand: context.demand,
                language_options: context.language_options,
                include_test_sources: context.include_test_sources,
                build_options: context.build_options,
                language: context.language,
                source_closure: source_closure,
                locale_bundle: frozen_locale_bundle
            }
            return Fine(plan)
        case Fail(error):
            if context.verbose { std.io.print_line("legion.stage source_closure.fail") }
            return Fail(error)
    }
}

micro compile_plan_snapshot_path(output_dir: utf8) -> utf8 {
    return path_join(output_dir, "compile-plan.txt")
}

micro backend_execution_snapshot_path(output_dir: utf8) -> utf8 {
    return path_join(output_dir, "backend-request.txt")
}

micro backend_execution_result_snapshot_path(output_dir: utf8) -> utf8 {
    return path_join(output_dir, "backend-result.txt")
}

micro append_line(mut builder: Utf8Builder, line: utf8) -> unit {
    builder.append(line)
    let newline: char = '\n'
    builder.append(newline)
}

micro append_prefixed_lines(mut builder: Utf8Builder, title: utf8, values: [utf8], session: LegionToolResourceSession) -> unit {
    append_line(builder, title ++ ": " ++ legion_session_message(session, "legion.plan.snapshot.items", [
        SessionOption { name: "count", value: "{values.length()}" }
    ]))
    let mut i: usize = 0
    while i < values.length() {
        append_line(builder, "  " ++ values⁅i⁆)
        i = i + 1
    }
}

micro write_compile_plan_snapshot(plan: LegionCompilePlan, session: LegionToolResourceSession) -> Result<usize, IoError> {
    let mut builder: Utf8Builder = Utf8Builder::new(256)
    append_line(builder, "project_dir: " ++ plan.project_dir)
    append_line(builder, "manifest_path: " ++ plan.manifest_path)
    append_line(builder, "project_name: " ++ plan.project_name)
    append_line(builder, "canonical_target: " ++ plan.canonical_target)
    append_line(builder, "output_dir: " ++ plan.output_dir)
    append_line(builder, "arch_tag: " ++ plan.resolved_target.architecture)
    append_line(builder, "abi: " ++ plan.abi)
    append_line(builder, "backend_family: " ++ plan.resolved_target.family)
    append_line(builder, "demand: " ++ legion_demand_text(plan.demand))
    append_language_options(builder, plan.language_options)
    append_line(builder, "include_test_sources: " ++ if plan.include_test_sources { "true" } else { "false" })
    append_line(builder, "build_options.source_map: " ++ if plan.build_options.source_map { "true" } else { "false" })
    append_line(builder, "build_options.type_script: " ++ if plan.build_options.type_script { "true" } else { "false" })
    append_line(builder, "build_options.wat: " ++ if plan.build_options.wat { "true" } else { "false" })
    append_line(builder, "build_options.msil: " ++ if plan.build_options.msil { "true" } else { "false" })
    append_prefixed_lines(builder, "dependency_names", plan.dependency_names, session)
    append_prefixed_lines(builder, "dependency_order", plan.dependency_order, session)
    append_prefixed_lines(builder, "package_names", plan.source_closure.package_names, session)
    append_prefixed_lines(builder, "package_dirs", plan.source_closure.package_dirs, session)
    append_prefixed_lines(builder, "files", plan.source_closure.files, session)
    return std.io.write_file_text(compile_plan_snapshot_path(plan.output_dir), builder.build())
}

micro compile_plan_stats_path(output_dir: utf8) -> utf8 {
    return path_join(output_dir, "compile-plan-stats.txt")
}

# 规划计数单独落盘：不进入编译计划或后端请求快照，制品与请求比较保持逐字节稳定。
micro write_compile_plan_stats(plan: LegionCompilePlan) -> Result<usize, IoError> {
    let stats: LegionPlanStats = plan.source_closure.stats
    let mut builder: Utf8Builder = Utf8Builder::new(256)
    append_line(builder, "workspace_entries: {stats.workspace_entries}")
    append_line(builder, "workspace_manifest_reads: {stats.workspace_manifest_reads}")
    append_line(builder, "project_manifest_reads: {stats.project_manifest_reads}")
    append_line(builder, "project_manifest_cache_hits: {stats.project_manifest_cache_hits}")
    append_line(builder, "member_visits: {stats.member_visits}")
    append_line(builder, "dependency_lookups: {stats.dependency_lookups}")
    append_line(builder, "dependency_cache_hits: {stats.dependency_cache_hits}")
    append_line(builder, "source_file_reads: {stats.source_file_reads}")
    return std.io.write_file_text(compile_plan_stats_path(plan.output_dir), builder.build())
}

private micro append_language_options(mut builder: Utf8Builder, options: [SessionOption]) -> unit {
    let mut i: usize = 0
    while i < options.length() {
        let item: SessionOption = options⁅i⁆
        append_line(builder, "language_option." ++ item.name ++ ": " ++ item.value)
        i = i + 1
    }
}

micro build_backend_execution_request(plan: LegionCompilePlan, verbose: bool) -> LegionBackendExecutionRequest {
    return LegionBackendExecutionRequest {
        project_dir: plan.project_dir,
        manifest_path: plan.manifest_path,
        project_name: plan.project_name,
        root_package_id: plan.root_package_id,
        product_name: plan.product_name,
        canonical_target: plan.canonical_target,
        host_abi: plan.host_abi,
        packages: plan.source_closure.packages,
        resolved_target: plan.resolved_target,
        target_plan: plan.target_plan,
        output_dir: plan.output_dir,
        dependency_names: plan.dependency_names,
        dependency_order: plan.dependency_order,
        abi: plan.abi,
        demand: plan.demand,
        language_options: plan.language_options,
        include_test_sources: plan.include_test_sources,
        build_options: plan.build_options,
        package_count: plan.source_closure.package_names.length(),
        file_count: plan.source_closure.files.length(),
        executor_mode: Emitter,
        verbose: verbose,
        language: plan.language,
        locale_bundle: plan.locale_bundle
    }
}

micro write_backend_execution_request_snapshot(request: LegionBackendExecutionRequest, session: LegionToolResourceSession) -> Result<usize, IoError> {
    let mut builder: Utf8Builder = Utf8Builder::new(256)
    append_line(builder, "project_dir: " ++ request.project_dir)
    append_line(builder, "manifest_path: " ++ request.manifest_path)
    append_line(builder, "project_name: " ++ request.project_name)
    append_line(builder, "root_package_id: " ++ request.root_package_id)
    append_line(builder, "product_name: " ++ request.product_name)
    append_line(builder, "canonical_target: " ++ request.canonical_target)
    append_line(builder, "host_abi: " ++ request.host_abi)
    append_line(builder, "output_dir: " ++ request.output_dir)
    append_line(builder, "arch_tag: " ++ request.resolved_target.architecture)
    append_line(builder, "abi: " ++ request.abi)
    append_line(builder, "backend_family: " ++ request.resolved_target.family)
    append_line(builder, "demand: " ++ legion_demand_text(request.demand))
    append_language_options(builder, request.language_options)
    append_line(builder, "include_test_sources: " ++ if request.include_test_sources { "true" } else { "false" })
    append_line(builder, "build_options.source_map: " ++ if request.build_options.source_map { "true" } else { "false" })
    append_line(builder, "build_options.type_script: " ++ if request.build_options.type_script { "true" } else { "false" })
    append_line(builder, "build_options.wat: " ++ if request.build_options.wat { "true" } else { "false" })
    append_line(builder, "build_options.msil: " ++ if request.build_options.msil { "true" } else { "false" })
    append_prefixed_lines(builder, "dependency_names", request.dependency_names, session)
    append_prefixed_lines(builder, "dependency_order", request.dependency_order, session)
    append_line(builder, "package_count: " ++ "{request.package_count}")
    let mut package_index: usize = 0
    while package_index < request.packages.length() {
        let package: LegionPackageInput = request.packages⁅package_index⁆
        append_line(builder, "package_id: " ++ package.id)
        append_line(builder, "package_name: " ++ package.name)
        append_line(builder, "package_dir: " ++ package.directory)
        let mut edge_index: usize = 0
        while edge_index < package.dependencies.length() {
            let edge: LegionPackageDependency = package.dependencies⁅edge_index⁆
            append_line(builder, "package_dependency." ++ edge.local_name ++ ": " ++ edge.target_id)
            edge_index = edge_index + 1
        }
        append_line(builder, "package_file_count: " ++ "{package.units.length()}")
        let mut source_index: usize = 0
        while source_index < package.units.length() {
            let source: LegionFrozenSource = package.units⁅source_index⁆
            append_line(builder, "source: " ++ source.sha256 ++ " " ++ source.relative_path)
            source_index = source_index + 1
        }
        package_index = package_index + 1
    }
    append_line(builder, "file_count: " ++ "{request.file_count}")
    append_line(builder, "executor_mode: " ++ legion_executor_mode_text(request.executor_mode))
    append_line(builder, "verbose: " ++ if request.verbose { "true" } else { "false" })
    append_line(builder, "compile_plan_snapshot: " ++ compile_plan_snapshot_path(request.output_dir))
    return std.io.write_file_text(backend_execution_snapshot_path(request.output_dir), builder.build())
}

micro write_backend_execution_result_snapshot(output_dir: utf8, result: LegionBackendExecutionResult) -> Result<usize, IoError> {
    let mut builder: Utf8Builder = Utf8Builder::new(256)
    append_line(builder, "executor_kind: " ++ result.executor_kind)
    append_line(builder, "success: " ++ if result.success { "true" } else { "false" })
    append_line(builder, "error: " ++ result.error)
    if result.success {
        append_line(builder, "artifact_path: " ++ result.artifact_path)
        append_line(builder, "artifact_sha256: " ++ result.artifact_sha256)
        # Opaque provider metadata travels with its artifact, never as paths.
        let mut item: usize = 0
        while item < result.metadata.length() {
            let entry: SessionOption = result.metadata⁅item⁆
            append_line(builder, "artifact_metadata: " ++ digest_hex_text(entry.name.bytes()) ++ " " ++ digest_hex_text(entry.value.bytes()))
            item = item + 1
        }
    }
    let mut index: usize = 0
    while index < result.diagnostics.length() {
        let located: LegionBuildDiagnostic = result.diagnostics⁅index⁆
        let diagnostic: SessionDiagnostic = located.diagnostic
        append_line(builder, "diagnostic.stage: " ++ diagnostic.stage)
        append_line(builder, "diagnostic.owner: " ++ diagnostic.owner)
        append_line(builder, "diagnostic.code: " ++ diagnostic.code)
        append_line(builder, "diagnostic.package_id: " ++ located.package_id)
        let mut diagnostic_path: utf8 = ""
        let mut line: usize = 0
        let mut column: usize = 0
        let mut start: usize = 0
        let mut stop: usize = 0
        if diagnostic.location.is_some() {
            let location: SessionLocation = diagnostic.location.unwrap()
            diagnostic_path = location.file.path
            line = location.line
            column = location.column
            start = location.start
            stop = location.end
        }
        append_line(builder, "diagnostic.path: " ++ diagnostic_path)
        append_line(builder, "diagnostic.relative_path: " ++ located.relative_path)
        append_line(builder, "diagnostic.source_sha256: " ++ located.source_sha256)
        append_line(builder, "diagnostic.line: " ++ "{line}")
        append_line(builder, "diagnostic.column: " ++ "{column}")
        append_line(builder, "diagnostic.span_start: " ++ "{start}")
        append_line(builder, "diagnostic.span_stop: " ++ "{stop}")
        let mut argument_index: usize = 0
        while argument_index < diagnostic.arguments.length() {
            let argument: SessionOption = diagnostic.arguments⁅argument_index⁆
            append_line(builder, "diagnostic.argument." ++ argument.name ++ ": " ++ argument.value)
            argument_index = argument_index + 1
        }
        index = index + 1
    }
    return std.io.write_file_text(backend_execution_result_snapshot_path(output_dir), builder.build())
}

micro legion_session_input_from_request(request: LegionBackendExecutionRequest, service: NyarSession) -> SessionInput {
    let revision: u64 = service.next_revision()
    let mut packages: ArrayList<utf8> = ArrayList::new(request.packages.length())
    # Most source units are language input; the link inputs keep their own span.
    let mut sources: ArrayList<SessionSource> = ArrayList::new(request.file_count)
    let mut inputs: ArrayList<SessionLinkSource> = ArrayList::new(0)
    let mut edges: ArrayList<SessionEdge> = ArrayList::new(0)
    let mut options: ArrayList<SessionOption> = ArrayList::new(request.packages.length() * 2 + request.language_options.length() + 5)
    let mut package_index: usize = 0
    let mut last_progress: i64 = if request.verbose { std.io.monotonic() } else { 0 }
    while package_index < request.packages.length() {
        let package: LegionPackageInput = request.packages⁅package_index⁆
        if request.verbose {
            std.io.print_line("legion.stage session_input.package.begin package={package.name} units={package.units.length()} edges={package.dependencies.length()}")
        }
        packages.push(package.id)
        options.push(SessionOption { name: "package_name." ++ package.id, value: package.name })
        options.push(SessionOption { name: "package_dir." ++ package.id, value: package.directory })
        let mut dep_index: usize = 0
        while dep_index < package.dependencies.length() {
            let dep: LegionPackageDependency = package.dependencies⁅dep_index⁆
            edges.push(SessionEdge { from_package: package.id, local_name: dep.local_name, to_package: dep.target_id })
            dep_index = dep_index + 1
        }
        let mut unit_index: usize = 0
        let mut source_ms: i64 = 0
        while unit_index < package.units.length() {
            let unit: LegionFrozenSource = package.units⁅unit_index⁆
            if legion_link_source(unit.relative_path) {
                inputs.push(SessionLinkSource {
                    file: SessionFileId { package_id: package.id, path: unit.relative_path },
                    digest: unit.sha256, text: unit.source
                })
            } else {
                let file: SessionFileId = SessionFileId { package_id: package.id, path: unit.path }
                let started: i64 = if request.verbose { std.io.monotonic() } else { 0 }
                let source: SessionSource = service.frozen_source(file, unit.source, revision)
                if request.verbose { source_ms = source_ms + (std.io.monotonic() - started) }
                sources.push(source)
            }
            unit_index = unit_index + 1
            if request.verbose {
                let now: i64 = std.io.monotonic()
                if now - last_progress >= 1000 {
                    std.io.print_line("legion.stage session_input.package.progress package={package.name} units={unit_index} frozen_source_ms={source_ms} last_file={unit.relative_path}")
                    last_progress = now
                }
            }
        }
        package_index = package_index + 1
        if request.verbose {
            std.io.print_line("legion.stage session_input.package.end package={package.name} units={unit_index} frozen_source_ms={source_ms} sources={sources.length()} link_sources={inputs.length()}")
        }
    }
    if request.verbose { std.io.print_line("legion.stage session_input.options") }
    # Locale bytes are consumed by delivery through SessionBuildOptions. The
    # language check does not read them, so they are not a semantic input.
    let prefix: utf8 = legion_session_package_request(request).language ++ "."
    let mut option_index: usize = 0
    while option_index < request.language_options.length() {
        let item: SessionOption = request.language_options⁅option_index⁆
        options.push(SessionOption { name: prefix ++ item.name, value: item.value })
        option_index = option_index + 1
    }
    options.push(SessionOption { name: "language", value: request.language })
    options.push(SessionOption { name: "target", value: request.canonical_target })
    options.push(SessionOption { name: "arch_tag", value: request.resolved_target.architecture })
    options.push(SessionOption { name: "host_abi", value: request.host_abi })
    options.push(SessionOption { name: "product_name", value: request.product_name })
    if request.verbose { std.io.print_line("legion.stage session_input.freeze") }
    return SessionInput {
        link_sources: inputs.to_array(),
        demand: request.demand,
        revision: revision,
        packages: packages.to_array(),
        sources: sources.to_array(),
        edges: edges.to_array(),
        options: options.to_array()
    }
}

micro legion_check_snapshot(mut service: NyarSession, request: LegionBackendExecutionRequest) -> SessionBuildGate {
    let input_started: i64 = if request.verbose { std.io.monotonic() } else { 0 }
    if request.verbose { std.io.print_line("legion.stage session_input.begin") }
    let input: SessionInput = legion_session_input_from_request(request, service)
    if request.verbose {
        std.io.print_line("legion.stage session_input.end {std.io.monotonic() - input_started}ms sources={input.sources.length()} link_sources={input.link_sources.length()}")
        std.io.print_line("legion.stage session_install.begin")
    }
    let install_started: i64 = if request.verbose { std.io.monotonic() } else { 0 }
    if !service.install(input) {
        if request.verbose { std.io.print_line("legion.stage session_install.fail") }
        return SessionBuildGate {
            check: SessionQueryResult { status: InvalidOutput, revision: None, value: None, reused: false },
            input: None
        }
    }
    if request.verbose {
        std.io.print_line("legion.stage session_install.end {std.io.monotonic() - install_started}ms")
        std.io.print_line("legion.stage session_check.begin")
    }
    let check_started: i64 = if request.verbose { std.io.monotonic() } else { 0 }
    let gate: SessionBuildGate = service.check_for_build(legion_session_package_request(request))
    if request.verbose {
        std.io.print_line("legion.stage session_check.end {std.io.monotonic() - check_started}ms ready={gate.input.is_some()}")
    }
    return gate
}

micro legion_session_package_request(request: LegionBackendExecutionRequest) -> SessionPackageRequest {
    return SessionPackageRequest {
        language: "valkyrie",
        dialect: "",
        root_package_id: request.root_package_id
    }
}

private micro legion_link_source(path: utf8) -> bool {
    return path.ends_with(".s") || path.ends_with(".S")
}

micro legion_session_build_options(request: LegionBackendExecutionRequest) -> SessionBuildOptions {
    return SessionBuildOptions {
        language: "valkyrie",
        dialect: "",
        product_name: request.product_name,
        target: request.canonical_target,
        host_abi: request.host_abi,
        stage_log: request.verbose,
        locale_bundle: request.locale_bundle
    }
}

micro legion_map_session_diagnostics(diagnostics: [SessionDiagnostic], packages: [LegionPackageInput]) -> [LegionBuildDiagnostic] {
    let mut mapped: ArrayList<LegionBuildDiagnostic> = ArrayList::new(diagnostics.length())
    let mut index: usize = 0
    while index < diagnostics.length() {
        let diagnostic: SessionDiagnostic = diagnostics⁅index⁆
        let mut package_id: utf8 = ""
        let mut relative_path: utf8 = ""
        let mut digest: utf8 = ""
        if diagnostic.location.is_some() {
            let location: SessionLocation = diagnostic.location.unwrap()
            package_id = location.file.package_id
            relative_path = location.file.path
            let mut p: usize = 0
            while p < packages.length() {
                let package: LegionPackageInput = packages⁅p⁆
                if package.id == package_id {
                    let mut u: usize = 0
                    while u < package.units.length() {
                        let source: LegionFrozenSource = package.units⁅u⁆
                        if source.path == location.file.path {
                            relative_path = source.relative_path
                            digest = source.sha256
                            break
                        }
                        u = u + 1
                    }
                    break
                }
                p = p + 1
            }
        }
        mapped.push(LegionBuildDiagnostic {
            diagnostic: diagnostic,
            package_id: package_id,
            relative_path: relative_path,
            source_sha256: digest
        })
        index = index + 1
    }
    return mapped.to_array()
}

micro execute_backend_request(request: LegionBackendExecutionRequest, mut service: NyarSession) -> LegionBackendExecutionResult {
    let language: utf8 = if request.language.length() > 0 { request.language } else { "en-US" }
    if !legion_valid_product_name(request.product_name) {
        return legion_backend_failure(legion_resource_message("legion.backend.invalid_product_name", [
            SessionOption { name: "product", value: request.product_name }
        ], language))
    }
    let gate: SessionBuildGate = legion_check_snapshot(service, request)
    if gate.input.is_none() {
        let gate_diagnostics: [SessionDiagnostic] = session_gate_diagnostics(gate)
        return LegionBackendExecutionResult {
            executor_kind: "emitter", success: false, error: "",
            diagnostics: legion_map_session_diagnostics(gate_diagnostics, request.packages),
            artifact_path: "", artifact_sha256: "", metadata: []
        }
    }
    let options: SessionBuildOptions = legion_session_build_options(request)
    let built: BuildResult = service.build(gate, options)
    if nyar.session_has_errors(built.diagnostics) {
        return LegionBackendExecutionResult {
            executor_kind: "emitter", success: false, error: "",
            diagnostics: legion_map_session_diagnostics(built.diagnostics, request.packages),
            artifact_path: "", artifact_sha256: "", metadata: []
        }
    }
    if built.artifacts.length() != 1 {
        return legion_backend_failure(legion_resource_message("legion.backend.artifact_missing", [], language))
    }
    let artifact: SessionBuildArtifact = built.artifacts⁅0⁆
    let artifact_bytes: [u8] = artifact.bytes
    let artifact_name: utf8 = artifact.file_name
    if !legion_valid_product_name(artifact_name) || artifact_name == "locale.bundle" || artifact_bytes.length() == 0 {
        return legion_backend_failure(legion_resource_message("legion.backend.artifact_name_unresolved", [
            SessionOption { name: "target", value: request.canonical_target }
        ], language))
    }
    let artifact_path: utf8 = path_join(request.output_dir, artifact_name)
    let bundle_path: utf8 = path_join(request.output_dir, "locale.bundle")
    let artifact_sha256: utf8 = digest_hex_text(digest_sha256(artifact_bytes))
    let receipt: ArtifactReceipt = ArtifactReceipt {
        revision: built.revision,
        entries: [ArtifactEntry { owner: artifact.owner, handle: artifact_sha256, format: artifact.format, metadata: artifact.metadata }]
    }
    let manifest: ArtifactManifest = service.nyar_artifact_commit(receipt)
    if !manifest.committed {
        return legion_backend_failure(legion_resource_message("legion.backend.artifact_missing", [], language))
    }
    # 同代提交：制品与 locale 资源一起发布，任一失败恢复上一完整代。
    match std.io.commit_verified_generation(
        artifact_path,
        artifact_bytes,
        bundle_path,
        request.locale_bundle) {
        case Fine(written):
            let expected: usize = artifact_bytes.length() + request.locale_bundle.length()
            if written != expected {
                return legion_backend_failure(legion_resource_message("legion.backend.artifact_incomplete", [
                    SessionOption { name: "path", value: artifact_path }
                ], language))
            }
            return LegionBackendExecutionResult {
                executor_kind: "emitter", success: true, error: "", diagnostics: [],
                artifact_path: artifact_path,
                artifact_sha256: artifact_sha256, metadata: artifact.metadata
            }
        case Fail(error):
            return legion_backend_failure(legion_resource_message("legion.backend.artifact_write_failed", [
                SessionOption { name: "path", value: artifact_path }
            ], language))
    }
}

micro legion_backend_failure(message: utf8) -> LegionBackendExecutionResult {
    return LegionBackendExecutionResult {
        executor_kind: "emitter", success: false, error: message, diagnostics: [],
        artifact_path: "", artifact_sha256: "", metadata: []
    }
}

micro legion_render_build_diagnostic(result: LegionBuildDiagnostic, plan: LegionCompilePlan, session: LegionToolResourceSession) -> utf8 {
    let entries: [LocaleResource] = legion_session_plan_diagnostic_entries(session, plan)
    let diagnostic: SessionDiagnostic = result.diagnostic
    let template: utf8 = locale_owned_template(entries, diagnostic.owner, diagnostic.code, session.language)
    let message: utf8 = if template.length() > 0 { locale_render_template(template, diagnostic.arguments) } else { legion_format_arguments(diagnostic.arguments) }
    let location: utf8 = if result.relative_path.length() > 0 { result.relative_path ++ ": " } else { "" }
    return location ++ "[" ++ diagnostic.owner ++ "." ++ diagnostic.code ++ "] " ++ message
}

micro legion_valid_product_name(name: utf8) -> bool {
    if name.byte_length() == 0 || name.byte_at(0) == 46 || name.byte_at(name.byte_length() - 1) == 46 {
        return false
    }
    let mut index: usize = 0
    while index < name.byte_length() {
        let byte: u8 = name.byte_at(index)
        let digit: bool = byte >= 48 && byte <= 57
        let latin: bool = (byte >= 65 && byte <= 90) || (byte >= 97 && byte <= 122)
        if !digit && !latin && byte != 45 && byte != 46 && byte != 95 {
            return false
        }
        index = index + 1
    }
    return true
}
