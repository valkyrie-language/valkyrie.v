namespace legion;

using legion;

using nyar;
using nyar.language.valkyrie;
using nyar.language.native;
using std.io;
using std.types.{Result, Fine, Fail, Option, Some, None};
using std.text::{Utf8Builder};
using std.data.digest.{digest_hex_text, digest_sha256};
using std.data.text.von;
using std.data.text.valkyrie.{DiagnosticArgument, DiagnosticMessageEntry, ValkyrieSpan};
using std.collection::{ArrayList, sort};
using std.types::{Result, Option, Some, None};

structure LegionSourceClosurePlan {
    root_package_id: utf8
    package_names: [utf8]
    package_dirs: [utf8]
    files: [utf8]
    packages: [ValkyriePackageInput]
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
    packages: ArrayList<ValkyriePackageInput>
}

structure LegionCompilePlan {
    project_dir: utf8
    manifest_path: utf8
    project_name: utf8
    root_package_id: utf8
    product_name: utf8
    canonical_target: utf8
    host_abi: utf8
    resolved_target: CanonicalTarget
    output_dir: utf8
    dependency_names: [utf8]
    dependency_order: [utf8]
    arch_tag: LegionArchitecture
    abi: utf8
    backend_family: LegionBackendFamily
    preferred_logical_entry: utf8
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
    project_dir: utf8
    manifest_path: utf8
    project_name: utf8
    root_package_id: utf8
    product_name: utf8
    canonical_target: utf8
    host_abi: utf8
    packages: [ValkyriePackageInput]
    resolved_target: CanonicalTarget
    output_dir: utf8
    dependency_names: [utf8]
    dependency_order: [utf8]
    arch_tag: LegionArchitecture
    abi: utf8
    backend_family: LegionBackendFamily
    preferred_logical_entry: utf8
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
}

structure LegionBuildDiagnostic {
    diagnostic: ValkyrieCompileError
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
    let patterns: [utf8] = ["*.v", "*.ggs"]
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
                            DiagnosticArgument { name: "directory", value: directory },
                            DiagnosticArgument { name: "pattern", value: pattern }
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
# 嵌套工作区、清单名与目录名别名、同名首个命中、缺失缓存与循环防护。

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
    name: utf8
    sdk_kind: LegionSdkKind
    sdk_targets: [utf8]
}

# 工作区条目：成员依赖名（清单名与目录基名）到成员目录的索引，
# flat_dirs 为按成员顺序深度优先展开的成员目录，供 SDK 查找复用。
class LegionWorkspaceEntry {
    path: utf8
    members: [utf8]
    auto_link: WorkspaceAutoLinkResult
    name_table: LegionTextTable
    names: ArrayList<utf8>
    dirs: ArrayList<utf8>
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

micro legion_workspace_entry_bind_member(
    mut names_table: LegionTextTable,
    mut names: ArrayList<utf8>,
    mut dirs: ArrayList<utf8>,
    name: utf8,
    dir: utf8
) -> unit {
    if name.length() == 0 {
        return
    }
    if legion_text_table_find(names_table, name) >= 0 {
        return
    }
    dirs.push(dir)
    names.push(name)
    legion_text_table_put(names_table, name, dirs.length() as i64)
}

# 取得或建立工作区条目：一次遍历成员建立名称索引，嵌套工作区在成员位置展开。
micro legion_workspace_entry(
    mut index: LegionWorkspaceIndex,
    workspace_path: utf8,
    language: utf8
) -> i32 {
    let cached: i64 = legion_text_table_find(index.workspace_paths, workspace_path)
    if cached >= 0 {
        return (cached - 1) as i32
    }
    if index.building_workspaces.contains(workspace_path) {
        return -1
    }
    match legion_workspace_document_cached(index, workspace_path, language) {
        case Fail(_):
            return -1
        case Fine(document):
            index.building_workspaces.push(workspace_path)
            let workspace_dir: utf8 = workspace_root_dir(workspace_path)
            let mut names_table: LegionTextTable = legion_text_table_new(document.members.length())
            let mut names: ArrayList<utf8> = ArrayList::new(document.members.length())
            let mut dirs: ArrayList<utf8> = ArrayList::new(document.members.length())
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
                            # 清单名与目录基名都可作为依赖别名：`projects/core` 可能名为 `valkyrie-core`。
                            let member_name: utf8 = legion_project_name(member_dir, member_manifest)
                            let member_basename: utf8 = legion_last_path_segment(member_dir)
                            legion_workspace_entry_bind_member(names_table, names, dirs, member_name, member_dir)
                            if member_basename != member_name {
                                legion_workspace_entry_bind_member(names_table, names, dirs, member_basename, member_dir)
                            }
                            flat_dirs.push(member_dir)
                            sdk_members.push(LegionWorkspaceSdkMember {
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
                        let nested_index: i32 = legion_workspace_entry(index, nested_workspace, language)
                        if nested_index >= 0 {
                            let nested_entry: LegionWorkspaceEntry = index.workspace_entries⁅nested_index as usize⁆
                            let mut nested_name_index: usize = 0
                            while nested_name_index < nested_entry.names.length() {
                                legion_workspace_entry_bind_member(
                                    names_table,
                                    names,
                                    dirs,
                                    nested_entry.names⁅nested_name_index⁆,
                                    nested_entry.dirs⁅nested_name_index⁆)
                                nested_name_index = nested_name_index + 1
                            }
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
                name_table: names_table,
                names: names,
                dirs: dirs,
                flat_dirs: flat_dirs,
                sdk_members: sdk_members
            }
            index.workspace_entries.push(entry)
            let entry_slot: i64 = index.workspace_entries.length() as i64
            legion_text_table_put(index.workspace_paths, workspace_path, entry_slot)
            return (entry_slot - 1) as i32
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

# 依赖解析：按工程目录与依赖名缓存结果（含缺失），查询只访问已建好的工作区名称索引。
micro resolve_workspace_member_dir(
    mut index: LegionWorkspaceIndex,
    project_dir: utf8,
    dependency_name: utf8,
    language: utf8
) -> utf8 {
    let cache_key: utf8 = project_dir ++ "|" ++ dependency_name
    index.dependency_lookups = index.dependency_lookups + 1
    let cached: i64 = legion_text_table_find(index.resolve_keys, cache_key)
    if cached >= 0 {
        index.dependency_cache_hits = index.dependency_cache_hits + 1
        if cached == 0 {
            return ""
        }
        return index.resolve_values⁅(cached - 1) as usize⁆
    }
    let mut result: utf8 = ""
    let chain_index: i64 = legion_workspace_chain_cached(index, project_dir, language)
    if chain_index >= 0 {
        let chain: [utf8] = index.chains⁅chain_index as usize⁆
        let mut chain_cursor: usize = 0
        while chain_cursor < chain.length() && result.length() == 0 {
            let entry_index: i32 = legion_workspace_entry(index, chain⁅chain_cursor⁆, language)
            if entry_index >= 0 {
                let entry: LegionWorkspaceEntry = index.workspace_entries⁅entry_index as usize⁆
                let hit: i64 = legion_text_table_find(entry.name_table, dependency_name)
                if hit >= 0 {
                    result = entry.dirs⁅(hit - 1) as usize⁆
                }
            }
            chain_cursor = chain_cursor + 1
        }
    }
    if result.length() > 0 {
        index.resolve_values.push(result)
        legion_text_table_put(index.resolve_keys, cache_key, index.resolve_values.length() as i64)
    }
    else {
        legion_text_table_put(index.resolve_keys, cache_key, 0)
    }
    return result
}

micro collect_source_closure_recursive(
    mut index: LegionWorkspaceIndex,
    project_dir: utf8,
    manifest: LegionProjectManifest,
    include_test_sources: bool,
    state: SourceClosureState,
    active_dirs: [utf8],
    language: utf8
) -> VonParseResult<bool> {
    let project_name: utf8 = legion_project_name(project_dir, manifest)
    let directory: utf8 = normalize_path(project_dir)
    let instance_id: utf8 = legion_package_instance_id(project_dir, manifest)
    if text_list_contains(active_dirs, directory) {
        return Fail(new_von_diagnostic(legion_resource_message("legion.plan.dependency_cycle", [
            DiagnosticArgument { name: "directory", value: directory }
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
    let mut package_units: ArrayList<ValkyrieFrozenSource> = ArrayList::new(0)

    let project_files: [utf8] = match collect_project_source_files(project_dir, include_test_sources, language) {
        case Fine(entries):
            entries
        case Fail(error):
            return Fail(error)
    }
    let mut file_idx: usize = 0
    while file_idx < project_files.length() {
        let path: utf8 = project_files⁅file_idx⁆
        let prefix: utf8 = if directory.ends_with("/") { directory } else { directory ++ "/" }
        if !path.starts_with(prefix) || path.length() <= prefix.length() {
            return Fail(new_von_diagnostic(legion_resource_message("legion.plan.source_outside_package", [
                DiagnosticArgument { name: "path", value: path }
            ], language), 0, 0))
        }
        if legion_text_table_find(state.file_table, path) < 0 {
            state.files.push(path)
            legion_text_table_put(state.file_table, path, state.files.length() as i64)
        }
        match std.io.read_file_text(path) {
            case Fine(source):
                index.source_file_reads = index.source_file_reads + 1
                package_units.push(ValkyrieFrozenSource {
                    path: path,
                    relative_path: path.slice(prefix.length(), path.length() - prefix.length()),
                    sha256: digest_hex_text(digest_sha256(source.bytes())),
                    source: source
                })
            case Fail(error):
                return Fail(new_von_diagnostic(legion_resource_message("legion.plan.freeze_source_failed", [
                    DiagnosticArgument { name: "path", value: path }
                ], language), 0, 0))
        }
        file_idx = file_idx + 1
    }

    let mut dependency_names: [utf8] = legion_dependency_names(manifest, project_name)
    sort_texts(dependency_names)
    let active: [utf8] = push_unique_text(active_dirs, directory)
    let mut dependencies: ArrayList<ValkyriePackageDependency> = ArrayList::new(dependency_names.length())
    let mut dep_idx: usize = 0
    while dep_idx < dependency_names.length() {
        let dependency_name: utf8 = dependency_names⁅dep_idx⁆
        let dependency_dir: utf8 = resolve_workspace_member_dir(index, project_dir, dependency_name, language)
        if dependency_dir.length() == 0 {
            return Fail(new_von_diagnostic(legion_resource_message("legion.plan.dependency_dir_missing", [
                DiagnosticArgument { name: "dependency", value: dependency_name }
            ], language), 0, 0))
        }

        let dependency_manifest_path: utf8 = path_join(dependency_dir, "legion.von")
        let auto_link: WorkspaceAutoLinkResult = legion_workspace_auto_link_for_member(index, dependency_dir, language)
        let auto_core: bool = auto_link.core
        let auto_std: bool = auto_link.std
        let auto_has_default: bool = auto_link.has_default
        match legion_project_manifest_cached(index, dependency_manifest_path, auto_core, auto_std, auto_has_default, language) {
            case Fine(dependency_manifest):
                let dependency_instance_id: utf8 = legion_package_instance_id(dependency_dir, dependency_manifest)
                dependencies.push(ValkyriePackageDependency { local_name: dependency_name, target_id: dependency_instance_id })
                match collect_source_closure_recursive(
                    index,
                    dependency_dir,
                    dependency_manifest,
                    include_test_sources,
                    state,
                    active,
                    language) {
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

    state.packages.push(ValkyriePackageInput {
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
    canonical_target: utf8,
    language: utf8
) -> utf8 {
    let key: utf8 = workspace_manifest_path ++ "|" ++ canonical_target
    let cached: i64 = legion_text_table_find(index.sdk_keys, key)
    if cached >= 0 {
        if cached == 0 {
            return ""
        }
        return index.sdk_values⁅(cached - 1) as usize⁆
    }
    let mut result: utf8 = ""
    let entry_index: i32 = legion_workspace_entry(index, workspace_manifest_path, language)
    if entry_index >= 0 {
        let entry: LegionWorkspaceEntry = index.workspace_entries⁅entry_index as usize⁆
        let mut member_index: usize = 0
        while member_index < entry.sdk_members.length() && result.length() == 0 {
            let member: LegionWorkspaceSdkMember = entry.sdk_members⁅member_index⁆
            match member.sdk_kind {
                case DistributionDefault:
                    if member.sdk_targets.length() == 0 {
                        result = member.name
                    }
                    else {
                        let mut target_index: usize = 0
                        while target_index < member.sdk_targets.length() && result.length() == 0 {
                            if legion_canonical_target(member.sdk_targets⁅target_index⁆) == canonical_target {
                                result = member.name
                            }
                            target_index = target_index + 1
                        }
                    }
                else:
                    ()
            }
            member_index = member_index + 1
        }
    }
    if result.length() > 0 {
        index.sdk_values.push(result)
        legion_text_table_put(index.sdk_keys, key, index.sdk_values.length() as i64)
    }
    else {
        legion_text_table_put(index.sdk_keys, key, 0)
    }
    return result
}

micro legion_root_default_sdk(
    mut index: LegionWorkspaceIndex,
    project_dir: utf8,
    canonical_target: utf8,
    language: utf8
) -> utf8 {
    let chain_index: i64 = legion_workspace_chain_cached(index, project_dir, language)
    if chain_index < 0 {
        return ""
    }
    let chain: [utf8] = index.chains⁅chain_index as usize⁆
    let mut cursor: usize = 0
    while cursor < chain.length() {
        let hit: utf8 = legion_find_default_sdk_in_workspace_cached(index, chain⁅cursor⁆, canonical_target, language)
        if hit.length() > 0 {
            return hit
        }
        cursor = cursor + 1
    }
    return ""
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
    let default_sdk: utf8 = legion_root_default_sdk(index, context.project_dir, context.canonical_target, context.language)
    let effective_manifest: LegionProjectManifest = legion_manifest_with_dependency(manifest, default_sdk)

    match collect_source_closure_recursive(
        index,
        context.project_dir,
        effective_manifest,
        context.include_test_sources,
        state,
        [],
        context.language) {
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
    match collect_source_closure_with_index(context, manifest, index) {
        case Fine(source_closure):
            if source_closure.files.length() == 0 {
                return Fail(new_von_diagnostic(legion_resource_message("legion.plan.no_sources", [], context.language), 0, 0))
            }

            let product_name: utf8 = if manifest.product.length() > 0 { manifest.product } else { context.project_name }
            let frozen_locale_bundle: [u8] = legion_locale_bundle_for_packages(source_closure.packages)
            let plan: LegionCompilePlan = LegionCompilePlan {
                project_dir: context.project_dir,
                manifest_path: context.manifest_path,
                project_name: context.project_name,
                root_package_id: source_closure.root_package_id,
                product_name: product_name,
                canonical_target: context.canonical_target,
                host_abi: context.host_abi,
                resolved_target: context.resolved_target,
                output_dir: context.output_dir,
                dependency_names: context.dependency_names,
                dependency_order: context.dependency_order,
                arch_tag: context.arch_tag,
                abi: context.abi,
                backend_family: context.backend_family,
                preferred_logical_entry: context.preferred_logical_entry,
                include_test_sources: context.include_test_sources,
                build_options: context.build_options,
                language: context.language,
                source_closure: source_closure,
                locale_bundle: frozen_locale_bundle
            }
            return Fine(plan)
        case Fail(error):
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
        DiagnosticArgument { name: "count", value: "{values.length()}" }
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
    append_line(builder, "arch_tag: " ++ legion_architecture_tag(plan.arch_tag))
    append_line(builder, "abi: " ++ plan.abi)
    append_line(builder, "backend_family: " ++ legion_backend_family_text(plan.backend_family))
    append_line(builder, "preferred_logical_entry: " ++ plan.preferred_logical_entry)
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

micro backend_stats_path(output_dir: utf8) -> utf8 {
    return path_join(output_dir, "backend-stats.txt")
}

# 编译工作量计数：特化实例、复用次数、实际触及节点与稀疏映射槽，
# 单独落盘，不改变后端请求与结果快照格式。
micro write_backend_stats(output_dir: utf8, stats: ValkyrieCompileStats) -> Result<usize, IoError> {
    let mut builder: Utf8Builder = Utf8Builder::new(128)
    append_line(builder, "specialization_instances: {stats.specialization_instances}")
    append_line(builder, "specialization_reused: {stats.specialization_reused}")
    append_line(builder, "specialization_touched_nodes: {stats.specialization_touched_nodes}")
    append_line(builder, "specialization_map_slots: {stats.specialization_map_slots}")
    return std.io.write_file_text(backend_stats_path(output_dir), builder.build())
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
        output_dir: plan.output_dir,
        dependency_names: plan.dependency_names,
        dependency_order: plan.dependency_order,
        arch_tag: plan.arch_tag,
        abi: plan.abi,
        backend_family: plan.backend_family,
        preferred_logical_entry: plan.preferred_logical_entry,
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
    append_line(builder, "arch_tag: " ++ legion_architecture_tag(request.arch_tag))
    append_line(builder, "abi: " ++ request.abi)
    append_line(builder, "backend_family: " ++ legion_backend_family_text(request.backend_family))
    append_line(builder, "preferred_logical_entry: " ++ request.preferred_logical_entry)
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
        let package: ValkyriePackageInput = request.packages⁅package_index⁆
        append_line(builder, "package_id: " ++ package.id)
        append_line(builder, "package_name: " ++ package.name)
        append_line(builder, "package_dir: " ++ package.directory)
        let mut edge_index: usize = 0
        while edge_index < package.dependencies.length() {
            let edge: ValkyriePackageDependency = package.dependencies⁅edge_index⁆
            append_line(builder, "package_dependency." ++ edge.local_name ++ ": " ++ edge.target_id)
            edge_index = edge_index + 1
        }
        append_line(builder, "package_file_count: " ++ "{package.units.length()}")
        let mut source_index: usize = 0
        while source_index < package.units.length() {
            let source: ValkyrieFrozenSource = package.units⁅source_index⁆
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
    }
    let mut index: usize = 0
    while index < result.diagnostics.length() {
        let located: LegionBuildDiagnostic = result.diagnostics⁅index⁆
        let error: ValkyrieCompileError = located.diagnostic
        append_line(builder, "diagnostic.stage: " ++ compilation_stage_text(error.stage))
        append_line(builder, "diagnostic.owner: " ++ error.owner)
        append_line(builder, "diagnostic.code: " ++ error.code)
        append_line(builder, "diagnostic.package_id: " ++ located.package_id)
        append_line(builder, "diagnostic.path: " ++ error.path)
        append_line(builder, "diagnostic.relative_path: " ++ located.relative_path)
        append_line(builder, "diagnostic.source_sha256: " ++ located.source_sha256)
        append_line(builder, "diagnostic.line: " ++ "{error.line}")
        append_line(builder, "diagnostic.column: " ++ "{error.column}")
        append_line(builder, "diagnostic.span_start: " ++ "{error.span.start}")
        append_line(builder, "diagnostic.span_stop: " ++ "{error.span.stop}")
        let mut argument_index: usize = 0
        while argument_index < error.arguments.length() {
            let argument: DiagnosticArgument = error.arguments⁅argument_index⁆
            append_line(builder, "diagnostic.argument." ++ argument.name ++ ": " ++ argument.value)
            argument_index = argument_index + 1
        }
        index = index + 1
    }
    return std.io.write_file_text(backend_execution_result_snapshot_path(output_dir), builder.build())
}

# 会话输入版本哈希：把包、源路径与源文混入 32 位 FNV，确保不同冻结输入不会复用同一版本。
micro legion_session_revision_mix(hash: u64, text: utf8) -> u64 {
    let bytes: [u8] = text.bytes()
    let mut current: u64 = hash
    let mut index: usize = 0
    while index < bytes.length() {
        current = current ^ (bytes⁅index⁆ as u64)
        current = current * (16777619 as u64)
        index = index + 1
    }
    return current
}

# 十六进制编码：把二进制 locale 资源包冻结进 utf8 会话源文本。
micro legion_hex_encode(bytes: [u8]) -> utf8 {
    let digits: [utf8] = ["0", "1", "2", "3", "4", "5", "6", "7", "8", "9", "a", "b", "c", "d", "e", "f"]
    let mut builder: Utf8Builder = Utf8Builder::new(bytes.length() * 2 + 8)
    let mut index: usize = 0
    while index < bytes.length() {
        let value: u8 = bytes⁅index⁆
        builder.append(digits⁅(value >> 4) as usize⁆)
        builder.append(digits⁅(value & (15 as u8)) as usize⁆)
        index = index + 1
    }
    return builder.build()
}

micro legion_hex_nibble(text: utf8) -> i32 {
    if text == "0" { return 0 }
    if text == "1" { return 1 }
    if text == "2" { return 2 }
    if text == "3" { return 3 }
    if text == "4" { return 4 }
    if text == "5" { return 5 }
    if text == "6" { return 6 }
    if text == "7" { return 7 }
    if text == "8" { return 8 }
    if text == "9" { return 9 }
    if text == "a" || text == "A" { return 10 }
    if text == "b" || text == "B" { return 11 }
    if text == "c" || text == "C" { return 12 }
    if text == "d" || text == "D" { return 13 }
    if text == "e" || text == "E" { return 14 }
    if text == "f" || text == "F" { return 15 }
    return -1
}

micro legion_hex_decode(text: utf8) -> [u8] {
    let mut out: ArrayList<u8> = ArrayList::new(text.length() / 2)
    let mut index: usize = 0
    while index + 1 < text.length() {
        let high: i32 = legion_hex_nibble(text.slice(index, 1))
        let low: i32 = legion_hex_nibble(text.slice(index + 1, 1))
        if high < 0 || low < 0 {
            return out.to_array()
        }
        out.push(((high * 16 + low) as u8))
        index = index + 2
    }
    return out.to_array()
}

micro legion_session_input_from_request(request: LegionBackendExecutionRequest, frozen_bundle: [u8]) -> SessionInput {
    let mut packages: ArrayList<utf8> = ArrayList::new(request.packages.length())
    let mut sources: ArrayList<SessionSource> = ArrayList::new(0)
    let mut edges: ArrayList<SessionEdge> = ArrayList::new(0)
    let mut options: ArrayList<SessionOption> = ArrayList::new(0)
    let mut revision_hash: u64 = 2166136261 as u64
    let mut package_index: usize = 0
    while package_index < request.packages.length() {
        let package: ValkyriePackageInput = request.packages⁅package_index⁆
        packages.push(package.id)
        revision_hash = legion_session_revision_mix(revision_hash, package.id)
        revision_hash = legion_session_revision_mix(revision_hash, package.name)
        options.push(SessionOption { name: "package_name." ++ package.id, value: package.name })
        options.push(SessionOption { name: "package_dir." ++ package.id, value: package.directory })
        revision_hash = legion_session_revision_mix(revision_hash, package.directory)
        let mut dep_index: usize = 0
        while dep_index < package.dependencies.length() {
            let dep: ValkyriePackageDependency = package.dependencies⁅dep_index⁆
            revision_hash = legion_session_revision_mix(revision_hash, dep.local_name)
            revision_hash = legion_session_revision_mix(revision_hash, dep.target_id)
            edges.push(SessionEdge { from_package: package.id, local_name: dep.local_name, to_package: dep.target_id })
            dep_index = dep_index + 1
        }
        let mut unit_index: usize = 0
        while unit_index < package.units.length() {
            let unit: ValkyrieFrozenSource = package.units⁅unit_index⁆
            revision_hash = legion_session_revision_mix(revision_hash, unit.path)
            revision_hash = legion_session_revision_mix(revision_hash, unit.source)
            sources.push(SessionSource {
                file: SessionFileId { package_id: package.id, path: unit.path },
                version: 1,
                text: unit.source
            })
            unit_index = unit_index + 1
        }
        package_index = package_index + 1
    }
    revision_hash = legion_session_revision_mix(revision_hash, request.canonical_target)
    revision_hash = legion_session_revision_mix(revision_hash, request.host_abi)
    revision_hash = legion_session_revision_mix(revision_hash, request.product_name)
    revision_hash = legion_session_revision_mix(revision_hash, request.preferred_logical_entry)
    # 冻结资源：locale 资源包内容摘要进入会话快照，保证资源变更可区分输入版本。
    if frozen_bundle.length() > 0 {
        let bundle_sha: utf8 = digest_hex_text(digest_sha256(frozen_bundle))
        revision_hash = legion_session_revision_mix(revision_hash, bundle_sha)
        options.push(SessionOption { name: "locale_bundle_sha256", value: bundle_sha })
        sources.push(SessionSource {
            file: SessionFileId { package_id: request.root_package_id, path: "__nyar_locale_bundle__" },
            version: 1,
            text: legion_hex_encode(frozen_bundle)
        })
    }
    options.push(SessionOption { name: "language", value: request.language })
    options.push(SessionOption { name: "target", value: request.canonical_target })
    options.push(SessionOption { name: "host_abi", value: request.host_abi })
    options.push(SessionOption { name: "product_name", value: request.product_name })
    options.push(SessionOption { name: "preferred_entry", value: request.preferred_logical_entry })
    return SessionInput {
        revision: revision_hash,
        packages: packages.to_array(),
        sources: sources.to_array(),
        edges: edges.to_array(),
        options: options.to_array()
    }
}

micro legion_valkyrie_build_check(mut reads: SessionReads, request: SessionRequest) -> [SessionDiagnostic] {
    let root: utf8 = request.file.package_id
    let package_ids: [utf8] = nyar.session_project_packages(reads, root)
    # 会话快照已冻结源文与摘要；检查阶段只收集前端输入，不重复计算摘要或重建包描述。
    let mut units: ArrayList<ValkyrieSourceUnit> = ArrayList::new(0)
    let mut unit_packages: ArrayList<utf8> = ArrayList::new(0)
    let mut bundle_hex: utf8 = ""
    let mut package_index: usize = 0
    while package_index < package_ids.length() {
        let id: utf8 = package_ids⁅package_index⁆
        let name_opt: Option<utf8> = reads.option("package_name." ++ id)
        let name: utf8 = if name_opt.is_some() { name_opt.unwrap() } else { "" }
        let files: [SessionFileId] = reads.package_files(id)
        let mut file_index: usize = 0
        while file_index < files.length() {
            let file: SessionFileId = files⁅file_index⁆
            let source_opt: Option<SessionSource> = reads.source(file)
            if source_opt.is_some() {
                let source: SessionSource = source_opt.unwrap()
                if file.path == "__nyar_locale_bundle__" {
                    bundle_hex = source.text
                }
                else {
                    units.push(ValkyrieSourceUnit { package_name: name, path: file.path, source: source.text })
                    unit_packages.push(id)
                }
            }
            file_index = file_index + 1
        }
        package_index = package_index + 1
    }
    let language_opt: Option<utf8> = reads.option("language")
    let language: utf8 = if language_opt.is_some() && language_opt.unwrap().length() > 0 {
        language_opt.unwrap()
    }
    else {
        "en-US"
    }
    let result: ValkyrieCompileResult = if bundle_hex.length() > 0 {
        let bundle_bytes: [u8] = legion_hex_decode(bundle_hex)
        match valkyrie_locale_bundle_decode(bundle_bytes) {
            case Fine(resources):
                valkyrie_run_frontend_with_locale(units.to_array(), resources, language)
            case Fail(detail):
                return [SessionDiagnostic {
                    owner: "nyar.language.valkyrie",
                    code: "valkyrie.locale.bundle_invalid",
                    stage: "locale",
                    severity: Error,
                    arguments: [SessionOption { name: "detail", value: detail }],
                    location: None,
                    related: []
                }]
        }
    }
    else {
        valkyrie_run_frontend(units.to_array())
    }
    if result.success {
        return []
    }
    let error: ValkyrieCompileError = result.error
    let mut error_package_id: utf8 = root
    let mut owner_scan: usize = 0
    while owner_scan < units.length() {
        if units⁅owner_scan⁆.path == error.path && owner_scan < unit_packages.length() {
            error_package_id = unit_packages⁅owner_scan⁆
        }
        owner_scan = owner_scan + 1
    }
    let mut arguments: ArrayList<SessionOption> = ArrayList::new(error.arguments.length())
    let mut argument_index: usize = 0
    while argument_index < error.arguments.length() {
        arguments.push(SessionOption {
            name: error.arguments⁅argument_index⁆.name,
            value: error.arguments⁅argument_index⁆.value
        })
        argument_index = argument_index + 1
    }
    let location: SessionLocation = SessionLocation {
        file: SessionFileId { package_id: error_package_id, path: error.path },
        version: 1,
        start: error.span.start,
        end: error.span.stop,
        line: error.line,
        column: error.column
    }
    return [SessionDiagnostic {
        owner: error.owner,
        code: error.code,
        stage: compilation_stage_text(error.stage),
        severity: Error,
        arguments: arguments.to_array(),
        location: Some(location),
        related: []
    }]
}

micro execute_backend_request(request: LegionBackendExecutionRequest) -> LegionBackendExecutionResult {
    let language: utf8 = if request.language.length() > 0 { request.language } else { "en-US" }
    if !legion_valid_product_name(request.product_name) {
        return legion_backend_failure(legion_resource_message("legion.backend.invalid_product_name", [
            DiagnosticArgument { name: "product", value: request.product_name }
        ], language))
    }
    # 冻结输入快照只建立一次；语言检查与发射由同一编译请求单次完成，
    # 不再先跑一遍会话前端再重复编译。
    let locale_bundle: [u8] = request.locale_bundle
    let mut session_workspace: SessionWorkspace = SessionWorkspace::new()
    if !session_workspace.install(legion_session_input_from_request(request, locale_bundle)) {
        return legion_backend_failure(legion_resource_message("legion.backend.session_snapshot_failed", [], language))
    }
    let snapshot_opt: Option<SessionInput> = session_workspace.snapshot()
    if snapshot_opt.is_none() {
        return legion_backend_failure(legion_resource_message("legion.backend.session_check_failed", [], language))
    }
    let snapshot: SessionInput = snapshot_opt.unwrap()
    let mut root_in_snapshot: bool = false
    let mut snapshot_package_index: usize = 0
    while snapshot_package_index < snapshot.packages.length() {
        if snapshot.packages⁅snapshot_package_index⁆ == request.root_package_id {
            root_in_snapshot = true
        }
        snapshot_package_index = snapshot_package_index + 1
    }
    if !root_in_snapshot {
        return legion_backend_failure(legion_resource_message("legion.backend.session_check_failed", [], language))
    }
    let compiled: ValkyrieCompileResult = compile_valkyrie_request(ValkyrieCompileRequest {
        root_package_id: request.root_package_id,
        product_name: request.product_name,
        target: request.canonical_target,
        host_abi: request.host_abi,
        preferred_entry: request.preferred_logical_entry,
        packages: request.packages,
        stage_log: request.verbose,
        locale_bundle: locale_bundle
    })
    if !compiled.success {
        # 失败路径同样落盘工作量计数：特化诊断探针需要读取实例与映射统计。
        match write_backend_stats(request.output_dir, compiled.stats) {
            case Fine(written):
                ()
            case Fail(error):
                ()
        }
        return LegionBackendExecutionResult {
            executor_kind: "emitter",
            success: false,
            error: "",
            diagnostics: [legion_bind_build_diagnostic(request.packages, compiled.error)],
            artifact_path: "",
            artifact_sha256: ""
        }
    }
    if compiled.artifact.length() == 0 {
        return legion_backend_failure(legion_resource_message("legion.backend.artifact_missing", [], language))
    }
    match write_backend_stats(request.output_dir, compiled.stats) {
        case Fine(written):
            ()
        case Fail(error):
            return legion_backend_failure(legion_resource_message("legion.backend.artifact_write_failed", [
                DiagnosticArgument { name: "path", value: backend_stats_path(request.output_dir) }
            ], language))
    }
    if compiled.artifact.length() < 64 || compiled.artifact⁅0⁆ != 77 || compiled.artifact⁅1⁆ != 90 {
        return legion_backend_failure(legion_resource_message("legion.backend.artifact_invalid_dos", [], language))
    }
    let artifact_name: utf8 = legion_artifact_file_name(request.product_name, request.resolved_target, request.host_abi)
    if artifact_name.length() == 0 {
        return legion_backend_failure(legion_resource_message("legion.backend.artifact_name_unresolved", [
            DiagnosticArgument { name: "target", value: request.canonical_target }
        ], language))
    }
    let artifact_path: utf8 = path_join(request.output_dir, artifact_name)
    let bundle_path: utf8 = path_join(request.output_dir, "locale.bundle")
    let artifact_sha256: utf8 = digest_hex_text(digest_sha256(compiled.artifact))
    # 同代提交：扩展与 locale 资源一起发布，任一失败恢复上一完整代。
    match std.io.commit_verified_generation(
        artifact_path,
        compiled.artifact,
        bundle_path,
        locale_bundle) {
        case Fine(written):
            let expected: usize = compiled.artifact.length() + locale_bundle.length()
            if written != expected {
                return legion_backend_failure(legion_resource_message("legion.backend.artifact_incomplete", [
                    DiagnosticArgument { name: "path", value: artifact_path }
                ], language))
            }
            return LegionBackendExecutionResult {
                executor_kind: "emitter", success: true, error: "", diagnostics: [],
                artifact_path: artifact_path,
                artifact_sha256: artifact_sha256
            }
        case Fail(error):
            return legion_backend_failure(legion_resource_message("legion.backend.artifact_write_failed", [
                DiagnosticArgument { name: "path", value: artifact_path }
            ], language))
    }
}

micro legion_backend_failure(message: utf8) -> LegionBackendExecutionResult {
    return LegionBackendExecutionResult {
        executor_kind: "emitter", success: false, error: message, diagnostics: [],
        artifact_path: "", artifact_sha256: ""
    }
}

micro legion_bind_build_diagnostic(packages: [ValkyriePackageInput], error: ValkyrieCompileError) -> LegionBuildDiagnostic {
    let mut index: usize = 0
    while index < packages.length() {
        let package: ValkyriePackageInput = packages⁅index⁆
        let mut source_index: usize = 0
        while source_index < package.units.length() {
            let source: ValkyrieFrozenSource = package.units⁅source_index⁆
            if source.path == error.path {
                return LegionBuildDiagnostic {
                    diagnostic: error, package_id: package.id,
                    relative_path: source.relative_path, source_sha256: source.sha256
                }
            }
            source_index = source_index + 1
        }
        index = index + 1
    }
    return LegionBuildDiagnostic { diagnostic: error, package_id: "", relative_path: "", source_sha256: "" }
}

micro legion_render_build_diagnostic(result: LegionBuildDiagnostic, plan: LegionCompilePlan, session: LegionToolResourceSession) -> utf8 {
    let entries: [DiagnosticMessageEntry] = legion_session_plan_diagnostic_entries(session, plan)
    return format_compile_error_localized(result.diagnostic, entries, session.language)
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
