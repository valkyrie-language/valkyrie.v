namespace legion;

using legion;
using nyar;

using std.data.text.{TextSource, text_source_for_label};
using std.data.text.von;
using std.io;
using std.collection;
using std.types.{Result, Fine, Fail, Option, Some, None};
using std.data.digest.{digest_hex_text, digest_sha256};

structure LegionBuildTargetOptions {
    source_map: bool
    type_script: bool
    wat: bool
    msil: bool
}

structure LegionBuildTarget {
    name: utf8
    options: LegionBuildTargetOptions
}

structure LegionDependency {
    name: utf8
    package_name: utf8
    version: utf8
    abi: utf8
}

enums LegionSdkKind {
    Absent
    DistributionDefault
    Unknown
}

structure LegionProjectManifest {
    demand: SessionDemand
    name: utf8
    source_sha256: utf8
    product: utf8
    host_abi: utf8
    version: utf8
    description: utf8
    build_targets: [LegionBuildTarget]
    publish_targets: [LegionPublishTarget]
    auto_link_core: bool
    auto_link_std: bool
    dependencies: [LegionDependency]
    sdk_kind: LegionSdkKind
    sdk_targets: [utf8]
}

enums LegionPublishFormat {
    Nuget
    Npm
    Jsr
    Unknown
}

micro legion_parse_publish_format(text: utf8) -> LegionPublishFormat {
    if text == "nuget" {
        return Nuget
    }
    if text == "npm" {
        return Npm
    }
    if text == "jsr" {
        return Jsr
    }
    return Unknown
}

micro legion_publish_format_rank(format: LegionPublishFormat) -> i32 {
    match format {
        case Nuget:
            return 0
        case Npm:
            return 1
        case Jsr:
            return 2
        case Unknown:
            return 3
    }
}

structure LegionPublishTarget {
    target: utf8
    format_type: LegionPublishFormat
    package_id: utf8
    version: utf8
}

structure LegionWorkspaceManifest {
    members: [utf8]
}

# 工作区清单的完整解析结果：成员列表与工作区级 auto_link 默认值来自同一次读取。
structure LegionWorkspaceDocument {
    members: [utf8]
    auto_link: WorkspaceAutoLinkResult
}

⍝ auto_link 解析结果（core + std）
structure AutoLinkResult {
    core: bool
    std: bool
}

⍝ workspace auto_link 解析结果（core + std + has_default）
structure WorkspaceAutoLinkResult {
    core: bool
    std: bool
    has_default: bool
}

micro legion_read_manifest_text(path: utf8, language: utf8) -> VonParseResult<utf8> {
    let source: Result<utf8, IoError> = std.io.read_file_text(path)
    match source {
        case Fine(text):
            return Fine(text)
        case Fail(error):
            match std.io.io_error_kind(error) {
                case InvalidEncoding:
                    return Fail(new_von_diagnostic(legion_resource_message("legion.manifest.invalid_utf8", [
                        SessionOption { name: "path", value: path }
                    ], language), 0, 0))
                else:
                    return Fail(new_von_diagnostic(legion_resource_message("legion.manifest.read_failed", [
                        SessionOption { name: "path", value: path }
                    ], language), 0, 0))
            }
    }
}

micro legion_read_von_document(path: utf8, language: utf8) -> VonParseResult<VonValue> {
    match legion_read_manifest_text(path, language) {
        case Fine(text):
            return parse_von(text_source_for_label("legion.manifest:" ++ path, 0, text))
        case Fail(error):
            return Fail(error)
    }
}

micro legion_empty_build_target_options() -> LegionBuildTargetOptions {
    return LegionBuildTargetOptions {
        source_map: false,
        type_script: false,
        wat: false,
        msil: false
    }
}

# Explicit while + cardinal index — CLR anon-micro→Delegate lowering still emits
# uninitialized int32 locals into Option_map/Iterator_filter (InvalidProgram).
micro legion_collect_build_targets(value: VonValue) -> [LegionBuildTarget] {
    let items: [VonValue] = von_as_array(value)
    let mut result: ArrayList<LegionBuildTarget> = ArrayList::new(items.length())
    let mut i: usize = 0
    while i < items.length() {
        let item: VonValue = items⁅i⁆
        let target_name: utf8 = von_as_text(von_find_field(item, "target"))
        if target_name.length() > 0 {
            let options: LegionBuildTargetOptions = LegionBuildTargetOptions {
                source_map: von_as_bool(von_find_field(item, "source_map")),
                type_script: von_as_bool(von_find_field(item, "type_script")),
                wat: von_as_bool(von_find_field(item, "wat")),
                msil: von_as_bool(von_find_field(item, "msil"))
            }
            result.push(LegionBuildTarget {
                name: target_name,
                options: options
            })
        }
        i = i + 1
    }
    return result.to_array()
}

micro legion_collect_publish_targets(value: VonValue, default_version: utf8) -> [LegionPublishTarget] {
    let items: [VonValue] = von_as_array(value)
    let mut result: ArrayList<LegionPublishTarget> = ArrayList::new(items.length())
    let mut i: usize = 0
    while i < items.length() {
        let item: VonValue = items⁅i⁆
        let target_name: utf8 = von_as_text(von_find_field(item, "target"))
        let publish_type: utf8 = von_as_text(von_find_field(item, "type"))
        let package_id: utf8 = von_as_text(von_find_field(item, "package_id"))
        let publish_version_raw: utf8 = von_as_text(von_find_field(item, "version"))
        let publish_version: utf8 = if publish_version_raw.length() > 0 { publish_version_raw } else { default_version }
        if target_name.length() > 0 && publish_type.length() > 0 {
            result.push(LegionPublishTarget {
                target: target_name,
                format_type: legion_parse_publish_format(publish_type),
                package_id: package_id,
                version: publish_version
            })
        }
        i = i + 1
    }
    return result.to_array()
}

# A local name has exactly one requirement. Invalid qualifiers must not
# silently become wildcard versions, implicit package names or missing edges.
micro legion_read_dependency(field: VonField) -> Option<LegionDependency> {
    let local_name: utf8 = field.name.trim()
    if local_name == "" || local_name != field.name { return None }
    let mut package_name: utf8 = local_name
    let mut version: utf8 = ""
    let mut abi: utf8 = ""
    match field.value {
        case Object(fields):
            let mut has_package: bool = false
            let mut index: usize = 0
            while index < fields.length() {
                let part: VonField = fields⁅index⁆
                let text: utf8 = von_as_text(part.value).trim()
                if part.name == "package" {
                    if has_package || text == "" { return None }
                    has_package = true
                    package_name = text
                }
                else if part.name == "version" {
                    if version != "" || text == "" { return None }
                    version = text
                }
                else if part.name == "abi" {
                    if abi != "" || text == "" { return None }
                    abi = text
                }
                index = index + 1
            }
        else:
            version = von_as_text(field.value).trim()
            if version == "" { return None }
    }
    return Some(LegionDependency { name: local_name, package_name: package_name, version: version, abi: abi })
}

micro legion_collect_dependencies(deps_value: VonValue, language: utf8) -> VonParseResult<[LegionDependency]> {
    match deps_value {
        case Empty: return Fine([])
        case Object(_): ()
        else: return Fail(new_von_diagnostic(legion_resource_message("legion.manifest.invalid_dependency", [
            SessionOption { name: "dependency", value: "dependencies" }
        ], language), 0, 0))
    }
    let fields: [VonField] = von_as_object(deps_value)
    let mut result: ArrayList<LegionDependency> = ArrayList::new(fields.length())
    let mut names: HashMap<utf8, usize> = HashMap::new(fields.length())
    let mut i: usize = 0
    while i < fields.length() {
        let field: VonField = fields⁅i⁆
        let dependency: Option<LegionDependency> = legion_read_dependency(field)
        if dependency.is_none() || names.contains_key(field.name) {
            return Fail(new_von_diagnostic(legion_resource_message("legion.manifest.invalid_dependency", [
                SessionOption { name: "dependency", value: field.name }
            ], language), 0, 0))
        }
        names.insert(field.name, i)
        result.push(dependency.unwrap())
        i = i + 1
    }
    return Fine(result.to_array())
}

micro legion_manifest_with_dependency(manifest: LegionProjectManifest, dependency_name: utf8) -> LegionProjectManifest {
    if dependency_name.length() == 0 || manifest.name == dependency_name {
        return manifest
    }
    let mut deps: ArrayList<LegionDependency> = ArrayList::new(manifest.dependencies.length() + 1)
    let mut found: bool = false
    let mut i: usize = 0
    while i < manifest.dependencies.length() {
        let dep: LegionDependency = manifest.dependencies⁅i⁆
        if dep.name == dependency_name {
            found = true
        }
        deps.push(dep)
        i = i + 1
    }
    if !found {
        deps.push(LegionDependency { name: dependency_name, package_name: dependency_name, version: "workspace", abi: "" })
    }
    return LegionProjectManifest {
        demand: manifest.demand,
        name: manifest.name,
        source_sha256: manifest.source_sha256,
        product: manifest.product,
        host_abi: manifest.host_abi,
        version: manifest.version,
        description: manifest.description,
        build_targets: manifest.build_targets,
        publish_targets: manifest.publish_targets,
        auto_link_core: manifest.auto_link_core,
        auto_link_std: manifest.auto_link_std,
        dependencies: deps.to_array(),
        sdk_kind: manifest.sdk_kind,
        sdk_targets: manifest.sdk_targets
    }
}

# 从 VON 对象中解析 auto_link 配置
# 清单合同已移除隐式 auto_link：依赖必须显式声明，默认不注入 core/std。
micro legion_parse_auto_link(value: VonValue, workspace_auto_core: bool, workspace_auto_std: bool, has_workspace_default: bool) -> AutoLinkResult {
    let auto_link: VonValue = von_find_field(value, "auto_link")
    match auto_link {
        case Object(fields):
            let core_val: VonValue = von_find_field(auto_link, "core")
            let std_val: VonValue = von_find_field(auto_link, "std")
            let core: bool = von_as_bool(core_val)
            let std: bool = von_as_bool(std_val)
            return AutoLinkResult { core: core, std: std }
        default:
            if has_workspace_default {
                return AutoLinkResult { core: workspace_auto_core, std: workspace_auto_std }
            }
            return AutoLinkResult { core: false, std: false }
    }
}

# 从 workspace legions.von 解析 auto_link 默认值
micro legion_parse_workspace_auto_link(document: VonValue) -> WorkspaceAutoLinkResult {
    let ws_field: VonValue = von_find_field(document, "workspace")
    match ws_field {
        case Object(fields):
            let auto_link: VonValue = von_find_field(ws_field, "auto_link")
            match auto_link {
                case Object(fields):
                    let core_val: VonValue = von_find_field(auto_link, "core")
                    let std_val: VonValue = von_find_field(auto_link, "std")
                    return WorkspaceAutoLinkResult { core: von_as_bool(core_val), std: von_as_bool(std_val), has_default: true }
                default:
                    return WorkspaceAutoLinkResult { core: false, std: false, has_default: false }
            }
        default:
            return WorkspaceAutoLinkResult { core: false, std: false, has_default: false }
    }
}

micro legion_collect_manifest_sdk_targets(value: VonValue) -> [utf8] {
    let items: [VonValue] = von_as_array(value)
    let mut result: ArrayList<utf8> = ArrayList::new(items.length())
    let mut i: usize = 0
    while i < items.length() {
        let target: utf8 = von_as_text(items⁅i⁆)
        if target.length() > 0 {
            result.push(target)
        }
        i = i + 1
    }
    return result.to_array()
}

micro legion_parse_sdk_kind(value: utf8) -> LegionSdkKind {
    if value.length() == 0 {
        return Absent
    }
    if value == "distribution-default" {
        return DistributionDefault
    }
    return Unknown
}

micro legion_project_manifest_from_von(document: VonValue, source_sha256: utf8, workspace_auto_core: bool, workspace_auto_std: bool, has_workspace_default: bool, language: utf8) -> VonParseResult<LegionProjectManifest> {
    match document {
        case Object(fields):
            let package_name: utf8 = von_as_text(von_find_field(document, "name")).trim()
            if package_name == "" {
                return Fail(new_von_diagnostic(legion_resource_message("legion.manifest.name_required", [], language), 0, 0))
            }
            let auto_link_result: AutoLinkResult = legion_parse_auto_link(document, workspace_auto_core, workspace_auto_std, has_workspace_default)
            let dependencies: [LegionDependency] = match legion_collect_dependencies(von_find_field(document, "dependencies"), language) {
                case Fine(values): values
                case Fail(error): return Fail(error)
            }
            let project_version: utf8 = von_as_text(von_find_field(document, "version"))
            let sdk_vendor: VonValue = von_find_field(document, "sdk_vendor")
            let sdk_kind: LegionSdkKind = legion_parse_sdk_kind(von_as_text(von_find_field(sdk_vendor, "kind")))
            let sdk_targets: [utf8] = legion_collect_manifest_sdk_targets(von_find_field(sdk_vendor, "targets"))

            let artifact: utf8 = von_as_text(von_find_field(document, "artifact"))
            let project_type: utf8 = von_as_text(von_find_field(document, "type"))
            let entry: utf8 = von_as_text(von_find_field(document, "entry")).trim()
            let mut demand: SessionDemand = ProgramEntry
            if artifact == "test" {
                if entry == "" { demand = AllTests }
                else { demand = NamedTest { name: entry } }
            }
            else if entry != "" { demand = NamedEntry { name: entry } }
            else if artifact == "library" || (artifact == "" && project_type == "library") { demand = LibraryExports }
            return Fine(LegionProjectManifest {
                demand: demand,
                name: package_name,
                source_sha256: source_sha256,
                product: von_as_text(von_find_field(document, "product")),
                host_abi: von_as_text(von_find_field(document, "host_abi")),
                version: project_version,
                description: von_as_text(von_find_field(document, "description")),
                build_targets: legion_collect_build_targets(von_find_field(document, "build")),
                publish_targets: legion_collect_publish_targets(von_find_field(document, "publish"), project_version),
                auto_link_core: auto_link_result.core,
                auto_link_std: auto_link_result.std,
                dependencies: dependencies,
                sdk_kind: sdk_kind,
                sdk_targets: sdk_targets
            })
        else:
            return Fail(new_von_diagnostic(legion_resource_message("legion.manifest.project_root_object", [], language), 0, 0))
    }
}

micro legion_workspace_manifest_from_von(document: VonValue, language: utf8) -> VonParseResult<LegionWorkspaceManifest> {
    match document {
        case Object(fields):
            let items: [VonValue] = von_as_array(von_find_field(document, "members"))
            let mut members: ArrayList<utf8> = ArrayList::new(items.length())
            let mut i: usize = 0
            while i < items.length() {
                let member: utf8 = von_as_text(items⁅i⁆)
                if member.length() > 0 {
                    members.push(member)
                }
                i = i + 1
            }

            return Fine(LegionWorkspaceManifest {
                members: members.to_array()
            })
        else:
            return Fail(new_von_diagnostic(legion_resource_message("legion.manifest.workspace_root_object", [], language), 0, 0))
    }
}

micro legion_read_project_manifest(path: utf8, workspace_auto_core: bool, workspace_auto_std: bool, has_workspace_default: bool, language: utf8) -> VonParseResult<LegionProjectManifest> {
    match legion_read_manifest_text(path, language) {
        case Fine(text):
            match parse_von(text_source_for_label("legion.project-manifest:" ++ path, 0, text)) {
                case Fine(document):
                    return legion_project_manifest_from_von(document, digest_hex_text(digest_sha256(text.bytes())), workspace_auto_core, workspace_auto_std, has_workspace_default, language)
                case Fail(error):
                    return Fail(error)
            }
        case Fail(error):
            return Fail(error)
    }
}

micro legion_read_workspace_manifest(path: utf8, language: utf8) -> VonParseResult<LegionWorkspaceManifest> {
    match legion_read_von_document(path, language) {
        case Fine(document):
            return legion_workspace_manifest_from_von(document, language)
        case Fail(error):
            return Fail(error)
    }
}

# 一次读取同时得到成员列表与 auto_link 默认值，避免同一工作区清单被解析两次。
micro legion_read_workspace_document(path: utf8, language: utf8) -> VonParseResult<LegionWorkspaceDocument> {
    match legion_read_von_document(path, language) {
        case Fine(document):
            match legion_workspace_manifest_from_von(document, language) {
                case Fine(manifest):
                    return Fine(LegionWorkspaceDocument {
                        members: manifest.members,
                        auto_link: legion_parse_workspace_auto_link(document)
                    })
                case Fail(error):
                    return Fail(error)
            }
        case Fail(error):
            return Fail(error)
    }
}
