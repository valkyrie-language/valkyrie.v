namespace legion;

using legion;

using std.io;
using std.collection::{ArrayList};
using std.types::{Result};
using legion.resources;
using std.data.text.{TextSource, text_source_for_label};
using std.data.text.von;
using nyar.package_registry;
using nyar;
using nyar.package_manager;

structure PackageCommandRequest {
    project: utf8
    package_name: utf8
    version: utf8
    registry: utf8
    token: utf8
    tag: utf8
    access: utf8
    bump: utf8
    query: utf8
    dry_run: bool
    frozen_lockfile: bool
    skip_git_check: bool
    verbose: bool
    language: utf8
}

micro empty_package_command_request() -> PackageCommandRequest {
    return PackageCommandRequest {
        project: "",
        package_name: "",
        version: "latest",
        registry: "local",
        token: "",
        tag: "latest",
        access: "public",
        bump: "",
        query: "",
        dry_run: false,
        frozen_lockfile: false,
        skip_git_check: false,
        verbose: false,
        language: "en-US"
    }
}

micro parse_package_command_request(args: [utf8]) -> PackageCommandRequest {
    let mut request: PackageCommandRequest = empty_package_command_request()
    let mut i: usize = 0
    while i < args.length() {
        let arg: utf8 = args⁅i⁆
        if arg == "--registry" {
            if i + 1 < args.length() {
                request.registry = args⁅i + 1⁆
            }
            i = i + 2
            continue
        }
        if arg.starts_with("--registry=") {
            request.registry = arg.slice(11, arg.length() - 11)
            i = i + 1
            continue
        }
        if arg == "--version" {
            if i + 1 < args.length() {
                request.version = args⁅i + 1⁆
            }
            i = i + 2
            continue
        }
        if arg.starts_with("--version=") {
            request.version = arg.slice(10, arg.length() - 10)
            i = i + 1
            continue
        }
        if arg == "--token" {
            if i + 1 < args.length() {
                request.token = args⁅i + 1⁆
            }
            i = i + 2
            continue
        }
        if arg == "--tag" {
            if i + 1 < args.length() {
                request.tag = args⁅i + 1⁆
            }
            i = i + 2
            continue
        }
        if arg == "--access" {
            if i + 1 < args.length() {
                request.access = args⁅i + 1⁆
            }
            i = i + 2
            continue
        }
        if arg == "--bump" {
            if i + 1 < args.length() {
                request.bump = args⁅i + 1⁆
            }
            i = i + 2
            continue
        }
        if arg == "--dry-run" {
            request.dry_run = true
            i = i + 1
            continue
        }
        if arg == "--frozen-lockfile" {
            request.frozen_lockfile = true
            i = i + 1
            continue
        }
        if arg == "--skip-git-check" {
            request.skip_git_check = true
            i = i + 1
            continue
        }
        if arg == "-v" || arg == "--verbose" {
            request.verbose = true
            i = i + 1
            continue
        }
        if arg == "-l" || arg == "--language" {
            if i + 1 < args.length() {
                request.language = args⁅i + 1⁆
            }
            i = i + 2
            continue
        }
        if arg.starts_with("--language=") {
            request.language = arg.slice(11, arg.length() - 11)
            i = i + 1
            continue
        }
        if !arg.starts_with("-") {
            if request.package_name.length() == 0 && (arg.contains("@") || arg.contains(".") || arg.contains("-") || arg.contains("_")) {
                # package name or project path: prefer package when looks like identifier, else project
            }
            if request.project.length() == 0 && (arg.contains("/") || arg.contains("\u005c") || arg == "." || arg == "..") {
                request.project = arg
            } else if request.package_name.length() == 0 {
                request.package_name = arg
                request.query = arg
            } else if request.project.length() == 0 {
                request.project = arg
            }
        }
        i = i + 1
    }
    return request
}

micro open_default_manager(request: PackageCommandRequest) -> Result<PackageManager, utf8> {
    let project_dir: utf8 = match resolve_project_dir(request.project, request.language) {
        case Fine(path):
            path
        case Fail(error):
            return Fail(error)
    }
    let cwd: utf8 = match resolve_project_dir("", request.language) {
        case Fine(path):
            path
        case Fail(error):
            return Fail(error)
    }
    let registry_root: utf8 = path_join(path_join(cwd, ".valkyrie"), "registry")
    let registry_name: utf8 = request.registry
    let registry: Registry = if registry_name == "npm" {
        default_npm_registry(path_join(registry_root, "npm"))
    } else if registry_name == "mock" {
        new_mock_registry("mock", path_join(registry_root, "mock"))
    } else {
        new_local_registry("local", path_join(registry_root, "local"))
    }
    return Fine(open_package_manager(project_dir, registry))
}

structure LegionLintOptions {
    enabled: bool
    semantic_enabled: bool
    warn_lines: usize
    error_lines: usize
}

micro empty_lint_options() -> LegionLintOptions {
    return LegionLintOptions {
        enabled: true,
        semantic_enabled: true,
        warn_lines: 1024,
        error_lines: 4096
    }
}

micro parse_lint_limit(text: utf8) -> i64 {
    if text.length() == 0 {
        return -1
    }
    let mut value: i64 = 0
    let mut index: usize = 0
    while index < text.length() {
        let digit_text: utf8 = text.slice(index, 1)
        let mut digit: i64 = -1
        if digit_text == "0" { digit = 0 }
        if digit_text == "1" { digit = 1 }
        if digit_text == "2" { digit = 2 }
        if digit_text == "3" { digit = 3 }
        if digit_text == "4" { digit = 4 }
        if digit_text == "5" { digit = 5 }
        if digit_text == "6" { digit = 6 }
        if digit_text == "7" { digit = 7 }
        if digit_text == "8" { digit = 8 }
        if digit_text == "9" { digit = 9 }
        if digit < 0 {
            return -1
        }
        value = value * 10 + digit
        index = index + 1
    }
    return value
}

micro parse_lint_options(args: [utf8]) -> LegionLintOptions {
    let mut options: LegionLintOptions = empty_lint_options()
    let mut index: usize = 0
    while index < args.length() {
        let arg: utf8 = args⁅index⁆
        if arg == "--no-lint" || arg == "--lint=off" {
            options.enabled = false
        }
        if arg == "--no-semantic-lint" || arg == "--semantic-lint=off" {
            options.semantic_enabled = false
        }
        if arg == "--semantic-lint=on" {
            options.semantic_enabled = true
        }
        if arg.starts_with("--warn-lines=") {
            let parsed: i64 = parse_lint_limit(arg.slice(13, arg.length() - 13))
            if parsed > 0 {
                options.warn_lines = parsed as usize
            }
        }
        if arg.starts_with("--error-lines=") {
            let parsed: i64 = parse_lint_limit(arg.slice(14, arg.length() - 14))
            if parsed > 0 {
                options.error_lines = parsed as usize
            }
        }
        index = index + 1
    }
    return options
}

# 源码行数：按字节统计换行，避免逐行切分带来的平方成本。
micro count_source_lines(source: utf8) -> usize {
    let bytes: usize = source.byte_length()
    if bytes == 0 {
        return 0
    }
    let mut count: usize = 0
    let mut index: usize = 0
    while index < bytes {
        if source.byte_at(index) == 10 as u8 {
            count = count + 1
        }
        index = index + 1
    }
    if source.byte_at(bytes - 1) != 10 as u8 {
        count = count + 1
    }
    return count
}

# Locale 资源包归属声明：包名来自包清单身份，目录只用于定位 locale 文件。
structure LegionLocalePackage {
    name: utf8
    directory: utf8
}

# 从所有拥有 locale 资源的包加载指定语言的整句诊断模板；无源码目录时从交付资源包
# `locale.bundle` 读取；缺资源返回空表，由呈现端保留错误码与参数。
micro legion_diagnostic_entries_for_language(packages: [LegionLocalePackage], language: utf8) -> [LocaleResource] {
    let direct: [LocaleResource] = legion_locale_resources_for_languages(packages, [language])
    let mut entries: ArrayList<LocaleResource> = ArrayList::new(direct.length())
    let mut index: usize = 0
    while index < direct.length() {
        entries.push(direct⁅index⁆)
        index = index + 1
    }
    # Source resources take precedence over bundled translations.
    index = 0
    while index < packages.length() {
        let candidate: utf8 = path_join(packages⁅index⁆.directory, "locale.bundle")
        if std.io.file_exists(candidate) {
            match std.io.read_file(candidate) {
                case Fine(bytes):
                    let bundle_entries: [LocaleResource] = legion_locale_bundle_diagnostic_entries(bytes, language)
                    let mut bundle_index: usize = 0
                    while bundle_index < bundle_entries.length() {
                        entries.push(bundle_entries⁅bundle_index⁆)
                        bundle_index = bundle_index + 1
                    }
                case Fail(_):
                    ()
            }
        }
        index = index + 1
    }
    if entries.length() == 0 {
        let cwd: Result<utf8, IoError> = std.io.get_current_directory()
        match cwd {
            case Fine(directory):
                let candidate: utf8 = path_join(normalize_path(directory), "locale.bundle")
                if std.io.file_exists(candidate) {
                    match std.io.read_file(candidate) {
                        case Fine(bytes):
                            let bundle_entries: [LocaleResource] = legion_locale_bundle_diagnostic_entries(bytes, language)
                            let mut bundle_index: usize = 0
                            while bundle_index < bundle_entries.length() {
                                entries.push(bundle_entries⁅bundle_index⁆)
                                bundle_index = bundle_index + 1
                            }
                        case Fail(_):
                            ()
                    }
                }
            case Fail(_):
                ()
        }
    }
    return entries.to_array()
}

# 从语言包 locale/<language>.von 文本构造资源记录，供原生交付资源包编码。
micro locale_resources_from_text(source: utf8, language: utf8, path: utf8, owner: utf8) -> [LocaleResource] {
    let source_label: utf8 = "legion.locale-resource:" ++ owner ++ ":" ++ language ++ ":" ++ path
    match parse_von(text_source_for_label(source_label, 0, source)) {
        case Fine(value):
            let fields: [VonField] = von_as_object(value)
            let mut collected: ArrayList<LocaleResource> = ArrayList::new(fields.length())
            let mut index: usize = 0
            while index < fields.length() {
                let field: VonField = fields⁅index⁆
                if field.name.length() > 0 {
                    collected.push(LocaleResource {
                        package_name: owner,
                        language: language,
                        key: field.name,
                        template: von_as_text(field.value),
                        path: path
                    })
                }
                index = index + 1
            }
            return collected.to_array()
        case Fail(_):
            return []
    }
}

# 发现并读取指定语言的 locale 资源；缺失语言目录或文件时返回已有资源。
micro legion_locale_resources_for_languages(packages: [LegionLocalePackage], languages: [utf8]) -> [LocaleResource] {
    let mut resources: ArrayList<LocaleResource> = ArrayList::new(0)
    let mut directory_index: usize = 0
    while directory_index < packages.length() {
        let package: LegionLocalePackage = packages⁅directory_index⁆
        let directory: utf8 = package.directory
        let owner: utf8 = package.name
        let mut index: usize = 0
        while index < languages.length() {
            let language: utf8 = languages⁅index⁆
            if language.length() > 0 {
                let locale_path: utf8 = path_join(path_join(directory, "locale"), language ++ ".von")
                match std.io.read_file_text(locale_path) {
                    case Fine(source):
                        let parsed: [LocaleResource] = locale_resources_from_text(source, language, locale_path, owner)
                        let mut parsed_index: usize = 0
                        while parsed_index < parsed.length() {
                            resources.push(parsed⁅parsed_index⁆)
                            parsed_index = parsed_index + 1
                        }
                    case Fail(_):
                        ()
                }
            }
            index = index + 1
        }
        directory_index = directory_index + 1
    }
    return resources.to_array()
}

# 把各语言包 locale 资源转换为资源模块条目并编码为确定性资源包。
micro legion_locale_bundle_encode_resources(resources: [LocaleResource]) -> [u8] {
    let mut entries: ArrayList<LocaleBundleEntry> = ArrayList::new(resources.length())
    let mut index: usize = 0
    while index < resources.length() {
        let resource: LocaleResource = resources⁅index⁆
        entries.push(LocaleBundleEntry {
            package_name: resource.package_name,
            language: resource.language,
            key: resource.key,
            template: resource.template
        })
        index = index + 1
    }
    return locale_bundle_encode(entries.to_array())
}

micro legion_locale_resources_from_bundle(bundle: [u8]) -> Result<[LocaleResource], utf8> {
    match locale_bundle_decode(bundle) {
        case Fine(entries):
            let mut resources: ArrayList<LocaleResource> = ArrayList::new(entries.length())
            let mut index: usize = 0
            while index < entries.length() {
                let entry: LocaleBundleEntry = entries⁅index⁆
                resources.push(LocaleResource {
                    package_name: entry.package_name,
                    language: entry.language,
                    key: entry.key,
                    template: entry.template,
                    path: "locale-bundle"
                })
                index = index + 1
            }
            return Fine(resources.to_array())
        case Fail(detail):
            return Fail(detail)
    }
}

micro legion_locale_bundle_diagnostic_entries(bundle: [u8], language: utf8) -> [LocaleResource] {
    match legion_locale_resources_from_bundle(bundle) {
        case Fine(entries):
            let mut out: ArrayList<LocaleResource> = ArrayList::new(entries.length())
            let mut index: usize = 0
            while index < entries.length() {
                let entry: LocaleResource = entries⁅index⁆
                if entry.language == language {
                    out.push(entry)
                }
                index = index + 1
            }
            return out.to_array()
        case Fail(_):
            return []
    }
}

# 原生单文件/安装包交付入口：把语言包 locale 资源编码为确定性资源包。
micro legion_locale_bundle_for_languages(packages: [LegionLocalePackage], languages: [utf8]) -> [u8] {
    let resources: [LocaleResource] = legion_locale_resources_for_languages(packages, languages)
    return legion_locale_bundle_encode_resources(resources)
}

# 发现单个包目录实际提供的 locale 语言：以 locale/*.von 文件名去扩展名为准，
# 不维护固定语言清单，避免漏装或误装。
micro legion_locale_languages_in_dir(package_dir: utf8) -> [utf8] {
    let locale_dir: utf8 = path_join(package_dir, "locale")
    if !std.io.directory_exists(locale_dir) {
        return []
    }
    match std.io.get_files(locale_dir, "*.von", false) {
        case Fine(files):
            let mut languages: ArrayList<utf8> = ArrayList::new(files.length())
            let mut index: usize = 0
            while index < files.length() {
                let name: utf8 = legion_last_path_segment(normalize_path(files⁅index⁆))
                if name.ends_with(".von") && name.length() > 4 {
                    let language: utf8 = name.slice(0, name.length() - 4)
                    let mut exists: bool = false
                    let mut scan: usize = 0
                    while scan < languages.length() {
                        if languages⁅scan⁆ == language {
                            exists = true
                        }
                        scan = scan + 1
                    }
                    if !exists {
                        languages.push(language)
                    }
                }
                index = index + 1
            }
            let mut ordered: [utf8] = languages.to_array()
            sort_texts(ordered)
            return ordered
        case Fail(_):
            return []
    }
}

# 由编译计划中的包目录收集资源包；语言从实际资源文件发现，目录为空时返回空包（不装配资源节）。
micro legion_locale_bundle_for_packages(packages: [LegionPackageInput]) -> [u8] {
    let mut locale_packages: [LegionLocalePackage] = []
    let mut languages: [utf8] = []
    let mut index: usize = 0
    while index < packages.length() {
        let package: LegionPackageInput = packages⁅index⁆
        let directory: utf8 = normalize_path(package.directory)
        if directory.length() > 0 && package.name.length() > 0 {
            let discovered: [utf8] = legion_locale_languages_in_dir(directory)
            if discovered.length() > 0 {
                let mut exists: bool = false
                let mut scan: usize = 0
                while scan < locale_packages.length() {
                    let seen: LegionLocalePackage = locale_packages⁅scan⁆
                    if seen.name == package.name && seen.directory == directory {
                        exists = true
                    }
                    scan = scan + 1
                }
                if !exists {
                    locale_packages = locale_packages ++ [LegionLocalePackage { name: package.name, directory: directory }]
                }
                let mut language_index: usize = 0
                while language_index < discovered.length() {
                    languages = push_unique_text(languages, discovered⁅language_index⁆)
                    language_index = language_index + 1
                }
            }
        }
        index = index + 1
    }
    if locale_packages.length() == 0 || languages.length() == 0 {
        return []
    }
    return legion_locale_bundle_for_languages(locale_packages, languages)
}

micro legion_localized_message(entries: [LocaleResource], code: utf8, arguments: [SessionOption], language: utf8) -> utf8 {
    let template: utf8 = locale_owned_template(entries, "legion.tools", code, language)
    if template.length() > 0 {
        return locale_render_template(template, arguments)
    }
    return ""
}

# 包资源身份来自包清单 name 字段，目录只负责定位 locale 文件。
micro legion_locale_package_name(directory: utf8, language: utf8) -> utf8 {
    let manifest_path: utf8 = path_join(directory, "legion.von")
    match legion_read_von_document(manifest_path, language) {
        case Fine(value):
            let fields: [VonField] = von_as_object(value)
            let mut index: usize = 0
            while index < fields.length() {
                let field: VonField = fields⁅index⁆
                if field.name == "name" {
                    return von_as_text(field.value)
                }
                index = index + 1
            }
            return ""
        case Fail(_):
            return ""
    }
}

# 工作区成员扫描：收集所有拥有 locale 资源的包身份与目录，供工具自身消息与语言诊断加载。
micro legion_collect_locale_packages(directory: utf8, collected: [LegionLocalePackage], language: utf8) -> [LegionLocalePackage] {
    let mut packages: [LegionLocalePackage] = collected
    let workspace_manifest: utf8 = path_join(directory, "legions.von")
    let project_manifest: utf8 = path_join(directory, "legion.von")
    if std.io.file_exists(workspace_manifest) {
        match legion_read_workspace_manifest(workspace_manifest, language) {
            case Fine(manifest):
                let mut index: usize = 0
                while index < manifest.members.length() {
                    packages = legion_collect_locale_packages(path_join(directory, manifest.members⁅index⁆), packages, language)
                    index = index + 1
                }
            case Fail(_):
                ()
        }
        return packages
    }
    if std.io.file_exists(project_manifest) && std.io.directory_exists(path_join(directory, "locale")) {
        let name: utf8 = legion_locale_package_name(directory, language)
        if name.length() > 0 {
            let normalized: utf8 = normalize_path(directory)
            let mut exists: bool = false
            let mut index: usize = 0
            while index < packages.length() {
                let seen: LegionLocalePackage = packages⁅index⁆
                if seen.name == name && seen.directory == normalized {
                    exists = true
                }
                index = index + 1
            }
            if !exists {
                packages = packages ++ [LegionLocalePackage { name: name, directory: normalized }]
            }
        }
    }
    return packages
}

micro legion_locale_packages(language: utf8) -> [LegionLocalePackage] {
    let cwd: Result<utf8, IoError> = std.io.get_current_directory()
    match cwd {
        case Fine(directory):
            let manifest_path: utf8 = find_workspace_manifest_path(directory)
            if manifest_path.length() > 0 {
                return legion_collect_locale_packages(workspace_root_dir(manifest_path), [], language)
            }
            return legion_collect_locale_packages(directory, [], language)
        case Fail(_):
            return []
    }
}

# 工具自身消息同样只来自 locale 资源；缺资源时保留机器码与结构化参数。
# 单条消息便捷入口：按需建立一次资源会话；
# 一次调用内输出多条消息的路径必须复用会话对象 `legion_session_message`。
micro legion_resource_message(code: utf8, arguments: [SessionOption], language: utf8) -> utf8 {
    let session: LegionToolResourceSession = legion_tool_resource_session(language)
    return legion_session_message(session, code, arguments)
}

micro check_plan_sources(plan: LegionCompilePlan, lint: LegionLintOptions, session: LegionToolResourceSession, mut service: NyarSession) -> bool {
    let language: utf8 = session.language
    let entries: [LocaleResource] = legion_session_plan_diagnostic_entries(session, plan)
    let mut lint_failed: bool = false
    let mut file_count: usize = 0
    let mut package_index: usize = 0
    while package_index < plan.source_closure.packages.length() {
        let package: LegionPackageInput = plan.source_closure.packages⁅package_index⁆
        let mut source_index: usize = 0
        while source_index < package.units.length() {
            let frozen: LegionFrozenSource = package.units⁅source_index⁆
            if lint.enabled {
                let line_count: usize = count_source_lines(frozen.source)
                if line_count > lint.error_lines {
                    let message: utf8 = legion_localized_message(entries, "legion.lint.file_lines_error", [
                        SessionOption { name: "threshold", value: "{lint.error_lines}" }
                    ], language)
                    std.io.error(frozen.path ++ ":" ++ "{line_count}" ++ ": " ++ message ++ " [valkyrie.lint.file_lines]")
                    lint_failed = true
                }
                else if line_count > lint.warn_lines {
                    let message: utf8 = legion_localized_message(entries, "legion.lint.file_lines_warning", [
                        SessionOption { name: "threshold", value: "{lint.warn_lines}" }
                    ], language)
                    std.io.print_line(frozen.path ++ ":" ++ "{line_count}" ++ ": " ++ message ++ " [valkyrie.lint.file_lines]")
                }
            }
            file_count = file_count + 1
            source_index = source_index + 1
        }
        package_index = package_index + 1
    }
    let request: LegionBackendExecutionRequest = build_backend_execution_request(plan, false)
    let gate: SessionBuildGate = legion_check_snapshot(service, request)
    if gate.input.is_none() {
        let gate_diagnostics: [SessionDiagnostic] = session_gate_diagnostics(gate)
        let mapped: [LegionBuildDiagnostic] = legion_map_session_diagnostics(gate_diagnostics, request.packages)
        let mut diagnostic_index: usize = 0
        while diagnostic_index < mapped.length() {
            std.io.error(legion_render_build_diagnostic(mapped⁅diagnostic_index⁆, plan, session))
            diagnostic_index = diagnostic_index + 1
        }
        return false
    }
    if lint_failed {
        std.io.error(legion_localized_message(entries, "legion.check.failed", [], language))
        return false
    }
    let passed: utf8 = legion_localized_message(entries, "legion.check.passed", [
        SessionOption { name: "project", value: plan.project_name },
        SessionOption { name: "count", value: "{file_count}" }
    ], language)
    std.io.print_line(passed)
    return true
}

micro check_single_project(
    project_dir: utf8,
    requested_target: utf8,
    verbose: bool,
    language: utf8,
    build_host: utf8,
    lint: LegionLintOptions,
    session: LegionToolResourceSession,
    mut build_index: LegionWorkspaceIndex,
    mut service: NyarSession
) -> bool {
    let manifest_path: utf8 = path_join(project_dir, "legion.von")
    let auto_link: WorkspaceAutoLinkResult = try_load_workspace_auto_link(project_dir, language)
    match legion_read_project_manifest(manifest_path, auto_link.core, auto_link.std, auto_link.has_default, language) {
        case Fine(manifest):
            let request: BuildRequest = BuildRequest {
                demand: FullCheck, language_options: [],
                project: project_dir,
                target: requested_target,
                output: "",
                verbose: verbose,
                language: language,
                build_host: build_host
            }
            match legion_build_contexts(project_dir, manifest_path, manifest, request) {
                case Fine(contexts):
                    let mut ok: bool = true
                    let mut context_index: usize = 0
                    while context_index < contexts.length() {
                        match build_compile_plan_with_index(contexts⁅context_index⁆, manifest, build_index) {
                            case Fine(plan):
                                if !check_plan_sources(plan, lint, session, service) {
                                    ok = false
                                }
                            case Fail(error):
                                std.io.error(legion_session_message(session, "legion.check.plan_failed", [
                                    SessionOption { name: "detail", value: error.message }
                                ]))
                                ok = false
                        }
                        context_index = context_index + 1
                    }
                    return ok
                case Fail(error):
                    std.io.error(legion_session_message(session, "legion.check.context_failed", [
                        SessionOption { name: "detail", value: error.message }
                    ]))
                    return false
            }
        case Fail(error):
            std.io.error(legion_session_message(session, "legion.check.parse_project_manifest_failed", [
                SessionOption { name: "detail", value: error.message }
            ]))
            return false
    }
}

micro check_workspace(
    project_dir: utf8,
    requested_target: utf8,
    verbose: bool,
    language: utf8,
    build_host: utf8,
    lint: LegionLintOptions,
    session: LegionToolResourceSession,
    mut build_index: LegionWorkspaceIndex,
    mut service: NyarSession
) -> bool {
    let manifest_path: utf8 = find_workspace_manifest_path(project_dir)
    if manifest_path.length() == 0 {
        std.io.error(legion_session_message(session, "legion.check.missing_workspace_manifest", []))
        return false
    }
    let workspace_dir: utf8 = workspace_root_dir(manifest_path)
    match legion_read_workspace_manifest(manifest_path, language) {
        case Fine(manifest):
            let members: [utf8] = manifest.members
            if members.length() == 0 {
                std.io.error(legion_session_message(session, "legion.check.empty_workspace_members", []))
                return false
            }
            let mut ok: bool = true
            let mut member_index: usize = 0
            while member_index < members.length() {
                let member_dir: utf8 = path_join(workspace_dir, members⁅member_index⁆)
                if std.io.file_exists(path_join(member_dir, "legions.von")) {
                    if !check_workspace(member_dir, requested_target, verbose, language, build_host, lint, session, build_index, service) {
                        ok = false
                    }
                }
                else if std.io.file_exists(path_join(member_dir, "legion.von")) {
                    if !check_single_project(member_dir, requested_target, verbose, language, build_host, lint, session, build_index, service) {
                        ok = false
                    }
                }
                member_index = member_index + 1
            }
            return ok
        case Fail(error):
            std.io.error(legion_session_message(session, "legion.check.parse_workspace_manifest_failed", [
                SessionOption { name: "detail", value: error.message }
            ]))
            return false
    }
}

micro execute_check_from_request(request: BuildRequest, lint: LegionLintOptions, mut service: NyarSession) -> i32 {
    let project_dir: utf8 = match resolve_project_dir(request.project, request.language) {
        case Fine(path):
            path
        case Fail(error):
            std.io.error(error)
            return 1
    }
    let session: LegionToolResourceSession = legion_tool_resource_session(request.language)
    let mut build_index: LegionWorkspaceIndex = legion_workspace_index_new()
    let project_manifest: utf8 = path_join(project_dir, "legion.von")
    let workspace_manifest: utf8 = find_workspace_manifest_path(project_dir)
    let mut ok: bool = false
    if std.io.file_exists(project_manifest) {
        ok = check_single_project(project_dir, request.target, request.verbose, request.language, request.build_host, lint, session, build_index, service)
    }
    else if workspace_manifest.length() > 0 {
        ok = check_workspace(project_dir, request.target, request.verbose, request.language, request.build_host, lint, session, build_index, service)
    }
    else {
        std.io.error(legion_session_message(session, "legion.check.missing_manifest", []))
        return 1
    }
    if ok {
        std.io.print_line(legion_session_message(session, "legion.check.completed", []))
        return 0
    }
    return 1
}

micro execute_registry_publish(language: utf8) -> unit {
    std.io.error(legion_resource_message("legion.pkg.registry_publish_unsupported", [], language))
}

micro execute_install(args: [utf8]) -> unit {
    let request: PackageCommandRequest = parse_package_command_request(args)
    let mut manager: PackageManager = match open_default_manager(request) {
        case Fine(value):
            value
        case Fail(error):
            std.io.error(error)
            return
    }
    manager.frozen_lockfile = request.frozen_lockfile
    if request.package_name.length() > 0 {
        let install_attempt: PackageInstallAttempt = manager_install_one_attempt(manager, request.package_name, request.version)
        if !install_attempt.ok {
            std.io.error(legion_resource_message("legion.pkg.install_failed", [
                SessionOption { name: "detail", value: install_attempt.error }
            ], request.language))
        } else {
            let package: Package = install_attempt.package
            std.io.print_line(legion_resource_message("legion.pkg.installed", [
                SessionOption { name: "name", value: package.name },
                SessionOption { name: "version", value: package.version }
            ], request.language))
        }
        return
    }
    let deps_attempt: CountInstallAttempt = manager_install_dependencies_attempt(manager)
    if !deps_attempt.ok {
        std.io.error(legion_resource_message("legion.pkg.dependencies_install_failed", [
            SessionOption { name: "detail", value: deps_attempt.error }
        ], request.language))
        return
    }
    let count: usize = deps_attempt.count
    if count == 0 {
        std.io.print_line(legion_resource_message("legion.pkg.no_dependencies", [], request.language))
    } else {
        std.io.print_line(legion_resource_message("legion.pkg.dependencies_installed", [], request.language))
    }
}

micro execute_add(args: [utf8]) -> unit {
    execute_install(args)
}

micro execute_remove(args: [utf8]) -> unit {
    let request: PackageCommandRequest = parse_package_command_request(args)
    if request.package_name.length() == 0 {
        std.io.error(legion_resource_message("legion.pkg.remove_requires_name", [], request.language))
        return
    }
    let mut manager: PackageManager = match open_default_manager(request) {
        case Fine(value):
            value
        case Fail(error):
            std.io.error(error)
            return
    }
    lock_remove_package(manager.lock_file, request.package_name)
    save_lock_file(manager.lock_file)
    std.io.print_line(legion_resource_message("legion.pkg.removed", [
        SessionOption { name: "name", value: request.package_name }
    ], request.language))
}

micro execute_update(args: [utf8]) -> unit {
    let request: PackageCommandRequest = parse_package_command_request(args)
    let mut manager: PackageManager = match open_default_manager(request) {
        case Fine(value):
            value
        case Fail(error):
            std.io.error(error)
            return
    }
    let package_name: utf8 = request.package_name
    if package_name.length() == 0 {
        std.io.error(legion_resource_message("legion.pkg.update_requires_name", [], request.language))
        return
    }
    lock_remove_package(manager.lock_file, package_name)
    let update_attempt: PackageInstallAttempt = manager_install_one_attempt(manager, package_name, request.version)
    if !update_attempt.ok {
        std.io.error(legion_resource_message("legion.pkg.update_failed", [
            SessionOption { name: "detail", value: update_attempt.error }
        ], request.language))
        return
    }
    let package: Package = update_attempt.package
    std.io.print_line(legion_resource_message("legion.pkg.updated", [
        SessionOption { name: "name", value: package.name },
        SessionOption { name: "version", value: package.version }
    ], request.language))
}

micro execute_search(args: [utf8]) -> unit {
    let request: PackageCommandRequest = parse_package_command_request(args)
    let manager: PackageManager = match open_default_manager(request) {
        case Fine(value):
            value
        case Fail(error):
            std.io.error(error)
            return
    }
    let results: RegistryResult<[Package]> = manager_search(manager, request.query)
    match results {
        case Fine(packages):
            print_search_results(packages, request.language)
        case Fail(error):
            std.io.error(legion_resource_message("legion.pkg.search_failed", [
                SessionOption { name: "detail", value: error }
            ], request.language))
    }
}

private micro print_search_results(packages: [Package], language: utf8) -> unit {
    if packages.length() == 0 {
        std.io.print_line(legion_resource_message("legion.pkg.no_match", [], language))
        return
    }
    let mut i: usize = 0
    while i < packages.length() {
        let package: Package = packages⁅i⁆
        std.io.print_line(package.name ++ "@" ++ package.version ++ "  " ++ package.description)
        i = i + 1
    }
}

micro execute_info(args: [utf8]) -> unit {
    let request: PackageCommandRequest = parse_package_command_request(args)
    if request.package_name.length() == 0 {
        std.io.error(legion_resource_message("legion.pkg.info_requires_name", [], request.language))
        return
    }
    let manager: PackageManager = match open_default_manager(request) {
        case Fine(value):
            value
        case Fail(error):
            std.io.error(error)
            return
    }
    let info_attempt: RegistryPackageAttempt = manager_info_attempt(manager, request.package_name)
    if !info_attempt.ok {
        std.io.error(legion_resource_message("legion.pkg.query_failed", [
            SessionOption { name: "detail", value: info_attempt.error }
        ], request.language))
        return
    }
    let package: Package = info_attempt.package
    std.io.print_line("name:        " ++ package.name)
    std.io.print_line("version:     " ++ package.version)
    std.io.print_line("description: " ++ package.description)
}

micro execute_vendor(args: [utf8]) -> unit {
    if args.length() == 0 {
        std.io.error(legion_resource_message("legion.vendor.usage", [], "en-US"))
        return
    }
    let sub: utf8 = args⁅0⁆
    let rest: [utf8] = collect_tail_args(args, 1)
    let request: PackageCommandRequest = parse_package_command_request(rest)
    let manager: PackageManager = match open_default_manager(request) {
        case Fine(value):
            value
        case Fail(error):
            std.io.error(error)
            return
    }
    if sub == "login" {
        let result: TokenVerifyResult = manager_vendor_login(manager, request.token)
        if result.valid {
            std.io.print_line(legion_resource_message("legion.vendor.logged_in", [
                SessionOption { name: "registry", value: request.registry },
                SessionOption { name: "username", value: result.username }
            ], request.language))
        } else {
            std.io.error(legion_resource_message("legion.vendor.login_failed", [
                SessionOption { name: "detail", value: result.error_message }
            ], request.language))
        }
        return
    }
    if sub == "whoami" {
        let result: TokenVerifyResult = manager_vendor_login(manager, "local-token")
        if result.valid {
            std.io.print_line(result.username)
        } else {
            std.io.error(result.error_message)
        }
        return
    }
    if sub == "list" || sub == "logout" {
        std.io.print_line(legion_resource_message("legion.vendor.local_registry_no_credentials", [
            SessionOption { name: "subcommand", value: sub }
        ], request.language))
        return
    }
    std.io.error(legion_resource_message("legion.vendor.unknown_subcommand", [
        SessionOption { name: "subcommand", value: sub }
    ], request.language))
}
