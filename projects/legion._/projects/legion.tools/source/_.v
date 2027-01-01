namespace! legion;

using legion;
using nyar;

using std.data.text.von;
using std.io;
using std.collection;
using std.types.{Result, Fine, Fail, Option, Some, None};
using std.diagnostic.{Diagnostic};

structure BuildRequest {
    language_options: [SessionOption]
    demand: SessionDemand
    project: utf8
    target: utf8
    output: utf8
    verbose: bool
    language: utf8
    build_host: utf8
}

unite LegionCliRequest {
    [constructor]
    Build { request: BuildRequest }
    [constructor]
    Check { request: BuildRequest, lint: LegionLintOptions }
    [constructor]
    Publish { request: BuildRequest, registry_mode: bool }
    [constructor]
    Install { args: [utf8] }
    [constructor]
    Add { args: [utf8] }
    [constructor]
    Remove { args: [utf8] }
    [constructor]
    Update { args: [utf8] }
    [constructor]
    Search { args: [utf8] }
    [constructor]
    Info { args: [utf8] }
    [constructor]
    Vendor { args: [utf8] }
    Help
    Version
    [constructor]
    Unknown { name: utf8 }
}

structure PublishSelection {
    found: bool
    target: LegionPublishTarget
}

micro version_text(language: utf8) -> utf8 {
    return legion_resource_message("legion.cli.version", [], language)
}

micro empty_publish_target() -> LegionPublishTarget {
    return LegionPublishTarget {
        target: "",
        format_type: Unknown,
        package_id: "",
        version: ""
    }
}

micro normalize_path(path: utf8) -> utf8 {
    return path.replace("\\", "/")
}

micro path_has_drive_separator(path: utf8) -> bool {
    let limit: usize = path.length()
    if limit < 2 {
        return false
    }
    let mut i: usize = 0
    while i + 1 < limit {
        if path.slice(i, 1) == ":" && path.slice(i + 1, 1) == "/" {
            return true
        }
        i = i + 1
    }
    return false
}

micro path_join(base: utf8, child: utf8) -> utf8 {
    let left: utf8 = normalize_path(base)
    let right: utf8 = normalize_path(child)
    if left.length() == 0 {
        return right
    }
    if right.length() == 0 {
        return left
    }
    if right.starts_with("/") || path_has_drive_separator(right) {
        return right
    }
    if left.ends_with("/") {
        return left ++ right
    }
    return left ++ "/" ++ right
}

micro resolve_project_dir(project: utf8, language: utf8) -> Result<utf8, utf8> {
    let normalized: utf8 = normalize_path(project.trim())
    if normalized.starts_with("/") || path_has_drive_separator(normalized) {
        return Fine(normalized)
    }
    match std.io.get_current_directory() {
        case Fine(cwd):
            return Fine(path_join(cwd, normalized))
        case Fail(error):
            return Fail(legion_resource_message("legion.cli.cwd_failed", [], language))
    }
}

micro parse_build_request(args: [utf8]) -> BuildRequest {
    let mut request: BuildRequest = BuildRequest {
        demand: UnspecifiedDemand, language_options: [],
        project: "",
        target: "",
        output: "",
        verbose: false,
        language: "en-US",
        build_host: ""
    }

    let mut i: usize = 0
    while i < args.length() {
        let arg: utf8 = args⁅i⁆
        if arg == "--entry" || arg == "--test" {
            let name: utf8 = if i + 1 < args.length() { args⁅i + 1⁆ } else { "" }
            if arg == "--entry" { request.demand = NamedEntry { name: name } }
            else { request.demand = NamedTest { name: name } }
            i = i + 2
            continue
        }
        if arg.starts_with("--entry=") {
            request.demand = NamedEntry { name: arg.slice(8, arg.length() - 8) }
            i = i + 1
            continue
        }
        if arg.starts_with("--test=") {
            request.demand = NamedTest { name: arg.slice(7, arg.length() - 7) }
            i = i + 1
            continue
        }
        if arg == "--tests" {
            request.demand = AllTests
            i = i + 1
            continue
        }
        if arg == "--build-host" {
            if i + 1 < args.length() {
                request.build_host = args⁅i + 1⁆
            }
            i = i + 2
            continue
        }
        if arg.starts_with("--build-host=") {
            request.build_host = arg.slice(13, arg.length() - 13)
            i = i + 1
            continue
        }
        if arg == "-t" || arg == "--target" {
            if i + 1 < args.length() {
                request.target = args⁅i + 1⁆
            }
            i = i + 2
            continue
        }
        if arg.starts_with("--target=") {
            request.target = arg.slice(9, arg.length() - 9)
            i = i + 1
            continue
        }
        if arg == "-o" || arg == "--output" {
            if i + 1 < args.length() {
                request.output = args⁅i + 1⁆
            }
            i = i + 2
            continue
        }
        if arg.starts_with("--output=") {
            request.output = arg.slice(9, arg.length() - 9)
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
        if !arg.starts_with("-") && request.project.length() == 0 {
            request.project = arg
        }
        i = i + 1
    }

    return request
}

micro select_publish_target(manifest: LegionProjectManifest, requested_target: utf8, publish_format: LegionPublishFormat) -> PublishSelection {
    let mut i: usize = 0
    while i < manifest.publish_targets.length() {
        let target: LegionPublishTarget = manifest.publish_targets⁅i⁆
        if legion_publish_format_rank(target.format_type) == legion_publish_format_rank(publish_format) {
            if requested_target.length() == 0 || target.target == requested_target {
                return PublishSelection {
                    found: true,
                    target: target
                }
            }
        }
        i = i + 1
    }

    return PublishSelection {
        found: false,
        target: empty_publish_target()
    }
}

micro default_package_output_dir(project_dir: utf8) -> utf8 {
    return path_join(path_join(project_dir, "dist"), "nuget")
}

micro collect_tail_args(args: [utf8], start_index: usize) -> [utf8] {
    let mut result: ArrayList<utf8> = ArrayList::new(args.length())
    let mut i: usize = start_index
    while i < args.length() {
        result.push(args⁅i⁆)
        i = i + 1
    }
    return result.to_array()
}

micro print_root_help(language: utf8) -> unit {
    let session: LegionToolResourceSession = legion_tool_resource_session(language)
    std.io.print_line(legion_session_message(session, "legion.cli.banner", []))
    std.io.print_line("")
    std.io.print_line(legion_session_message(session, "legion.cli.usage", []))
    std.io.print_line(legion_session_message(session, "legion.cli.usage.build", []))
    std.io.print_line(legion_session_message(session, "legion.cli.usage.check", []))
    std.io.print_line(legion_session_message(session, "legion.cli.usage.publish", []))
    std.io.print_line(legion_session_message(session, "legion.cli.usage.publish_pack", []))
    std.io.print_line(legion_session_message(session, "legion.cli.usage.install", []))
    std.io.print_line(legion_session_message(session, "legion.cli.usage.package_ops", []))
    std.io.print_line(legion_session_message(session, "legion.cli.usage.query", []))
    std.io.print_line(legion_session_message(session, "legion.cli.usage.vendor", []))
    std.io.print_line(legion_session_message(session, "legion.cli.usage.help", []))
    std.io.print_line(legion_session_message(session, "legion.cli.usage.version", []))
}

micro execute_pack(request: BuildRequest) -> unit {
    let session: LegionToolResourceSession = legion_tool_resource_session(request.language)
    let project_dir: utf8 = match resolve_project_dir(request.project, request.language) {
        case Fine(path):
            path
        case Fail(error):
            std.io.error(error)
            return
    }
    let workspace_manifest: utf8 = path_join(project_dir, "legions.von")
    let project_manifest: utf8 = path_join(project_dir, "legion.von")

    if std.io.file_exists(workspace_manifest) && !std.io.file_exists(project_manifest) {
        std.io.error(legion_session_message(session, "legion.pack.workspace_unsupported", []))
        return
    }

    if !std.io.file_exists(project_manifest) {
        std.io.error(legion_session_message(session, "legion.pack.manifest_missing", []))
        return
    }

    let auto_link: WorkspaceAutoLinkResult = try_load_workspace_auto_link(project_dir, request.language)
    match legion_read_project_manifest(project_manifest, auto_link.core, auto_link.std, auto_link.has_default, request.language) {
        case Fine(manifest):
            let requested_target: utf8 = if request.target.length() > 0 { request.target } else { "clr" }
            let selected: PublishSelection = select_publish_target(manifest, requested_target, Nuget)
            if !selected.found {
                std.io.error(legion_session_message(session, "legion.pack.target_missing", [
                    SessionOption { name: "target", value: requested_target }
                ]))
                return
            }

            let publish_target: LegionPublishTarget = selected.target
            let package_version: utf8 = publish_target.version.trim()
            if package_version.length() == 0 || package_version == "workspace" {
                std.io.error(legion_session_message(session, "legion.pack.version_invalid", []))
                return
            }

            let package_id: utf8 = publish_target.package_id.trim()
            if package_id.length() == 0 {
                std.io.error(legion_session_message(session, "legion.pack.package_id_missing", []))
                return
            }

            let output_dir: utf8 = if request.output.trim().length() > 0 { request.output.trim() } else { default_package_output_dir(project_dir) }

            std.io.error(legion_session_message(session, "legion.pack.nuget_unimplemented", []))
            return
        case Fail(error):
            std.io.error(legion_session_message(session, "legion.pack.manifest_failed", [
                SessionOption { name: "detail", value: error.message }
            ]))
            return
    }
}

micro args_has_flag(args: [utf8], flag: utf8) -> bool {
    let mut i: usize = 0
    while i < args.length() {
        let arg: utf8 = args⁅i⁆
        if arg == flag || arg.starts_with(flag ++ "=") {
            return true
        }
        i = i + 1
    }
    return false
}

micro execute_publish(request: BuildRequest, registry_mode: bool) -> unit {
    let session: LegionToolResourceSession = legion_tool_resource_session(request.language)
    if registry_mode {
        std.io.print_line(legion_session_message(session, "legion.publish.registry_mode", []))
        execute_registry_publish(request.language)
        return
    }
    std.io.print_line(legion_session_message(session, "legion.publish.pack_mode", []))
    execute_pack(request)
}

# 尝试从项目目录向上查找 workspace legions.von，返回 workspace 级 auto_link 默认值
micro try_load_workspace_auto_link(project_dir: utf8, language: utf8) -> WorkspaceAutoLinkResult {
    let workspace_path: utf8 = find_workspace_manifest_path(project_dir)
    if workspace_path.length() == 0 {
        return WorkspaceAutoLinkResult { core: false, std: false, has_default: false }
    }
    match legion_read_von_document(workspace_path, language) {
        case Fine(document):
            return legion_parse_workspace_auto_link(document)
        case Fail(_):
            return WorkspaceAutoLinkResult { core: false, std: false, has_default: false }
    }
}

micro emit_single_project_build(
    project_dir: utf8,
    request: BuildRequest,
    session: LegionToolResourceSession,
    mut build_index: LegionWorkspaceIndex,
    mut service: NyarSession
) -> i32 {
    let effective_language: utf8 = session.language
    let manifest_path: utf8 = path_join(project_dir, "legion.von")
    let auto_link: WorkspaceAutoLinkResult = try_load_workspace_auto_link(project_dir, effective_language)
    match legion_read_project_manifest(manifest_path, auto_link.core, auto_link.std, auto_link.has_default, effective_language) {
        case Fine(manifest):

            match legion_build_contexts(project_dir, manifest_path, manifest, request) {
                case Fine(contexts):
                    let mut context_index: usize = 0
                    while context_index < contexts.length() {
                        let context: LegionBuildContext = contexts⁅context_index⁆
                        std.io.print_line(legion_session_message(session, "legion.build.building", [
                            SessionOption { name: "project", value: context.project_dir },
                            SessionOption { name: "target", value: context.canonical_target }
                        ]))
                        if context.verbose {
                            std.io.print_line(legion_session_message(session, "legion.build.verbose.manifest", [
                                SessionOption { name: "path", value: context.manifest_path }
                            ]))
                            std.io.print_line(legion_session_message(session, "legion.build.verbose.package", [
                                SessionOption { name: "name", value: context.project_name }
                            ]))
                            std.io.print_line(legion_session_message(session, "legion.build.verbose.output", [
                                SessionOption { name: "path", value: context.output_dir }
                            ]))
                            std.io.print_line(legion_session_message(session, "legion.build.verbose.backend_family", [
                                SessionOption { name: "family", value: context.resolved_target.family }
                            ]))
                            std.io.print_line(legion_session_message(session, "legion.build.verbose.arch_tag", [
                                SessionOption { name: "tag", value: context.resolved_target.architecture }
                            ]))
                            std.io.print_line(legion_session_message(session, "legion.build.verbose.abi", [
                                SessionOption { name: "abi", value: context.abi }
                            ]))
                            let test_sources_state: utf8 = if context.include_test_sources {
                                legion_session_message(session, "legion.build.verbose.enabled", [])
                            } else {
                                legion_session_message(session, "legion.build.verbose.disabled", [])
                            }
                            std.io.print_line(legion_session_message(session, "legion.build.verbose.test_sources", [
                                SessionOption { name: "state", value: test_sources_state }
                            ]))
                            std.io.print_line(legion_session_message(session, "legion.build.verbose.preferred_entry", [
                                SessionOption { name: "entry", value: legion_demand_text(context.demand) }
                            ]))
                            if context.build_options.source_map || context.build_options.type_script || context.build_options.wat || context.build_options.msil {
                                std.io.print_line(legion_session_message(session, "legion.build.verbose.build_options", [
                                    SessionOption { name: "source_map", value: if context.build_options.source_map { "true" } else { "false" } },
                                    SessionOption { name: "type_script", value: if context.build_options.type_script { "true" } else { "false" } },
                                    SessionOption { name: "wat", value: if context.build_options.wat { "true" } else { "false" } },
                                    SessionOption { name: "msil", value: if context.build_options.msil { "true" } else { "false" } }
                                ]))
                            }
                            if context.dependency_names.length() > 0 {
                                std.io.print_line(legion_session_message(session, "legion.build.verbose.direct_dependencies", [
                                    SessionOption { name: "count", value: "{context.dependency_names.length()}" }
                                ]))
                            }
                        }

                        match build_compile_plan_with_index(context, manifest, build_index) {
                            case Fine(compile_plan):
                                let execution_request: LegionBackendExecutionRequest = build_backend_execution_request(compile_plan, request.verbose)
                                if std.io.create_directory(compile_plan.output_dir).is_some() && !std.io.directory_exists(compile_plan.output_dir) {
                                    std.io.error(legion_session_message(session, "legion.build.output_dir_failed", [
                                        SessionOption { name: "path", value: compile_plan.output_dir }
                                    ]))
                                    return 1
                                }
                                let snapshots_started: i64 = if context.verbose { std.io.monotonic() } else { 0 }
                                if context.verbose { std.io.print_line("legion.stage plan_snapshots.begin") }
                                match write_compile_plan_snapshot(compile_plan, session) {
                                    case Fine(written):
                                    case Fail(error):
                                        std.io.error(legion_session_message(session, "legion.build.plan_snapshot_failed", [
                                            SessionOption { name: "path", value: compile_plan.output_dir }
                                        ]))
                                        return 1
                                }
                                match write_compile_plan_stats(compile_plan) {
                                    case Fine(written):
                                    case Fail(error):
                                        std.io.error(legion_session_message(session, "legion.build.plan_snapshot_failed", [
                                            SessionOption { name: "path", value: compile_plan.output_dir }
                                        ]))
                                        return 1
                                }
                                match write_backend_execution_request_snapshot(execution_request, session) {
                                    case Fine(written):
                                    case Fail(error):
                                        std.io.error(legion_session_message(session, "legion.build.request_snapshot_failed", [
                                            SessionOption { name: "path", value: execution_request.output_dir }
                                        ]))
                                        return 1
                                }
                                if context.verbose {
                                    std.io.print_line("legion.stage plan_snapshots.end {std.io.monotonic() - snapshots_started}ms")
                                }
                                let execution_result: LegionBackendExecutionResult = execute_backend_request(execution_request, service)
                                match write_backend_execution_result_snapshot(execution_request.output_dir, execution_result) {
                                    case Fine(written):
                                    case Fail(error):
                                        std.io.error(legion_session_message(session, "legion.build.result_snapshot_failed", [
                                            SessionOption { name: "path", value: execution_request.output_dir }
                                        ]))
                                }
                                std.io.print_line(legion_session_message(session, "legion.build.verbose.source_closure", [
                                    SessionOption { name: "packages", value: "{compile_plan.source_closure.package_names.length()}" },
                                    SessionOption { name: "files", value: "{compile_plan.source_closure.files.length()}" }
                                ]))
                                if context.verbose {
                                    let mut pkg_idx: usize = 0
                                    while pkg_idx < compile_plan.source_closure.package_names.length() {
                                        std.io.print_line(legion_session_message(session, "legion.build.verbose.closure_package", [
                                            SessionOption { name: "package", value: compile_plan.source_closure.package_names⁅pkg_idx⁆ }
                                        ]))
                                        pkg_idx = pkg_idx + 1
                                    }
                                    std.io.print_line(legion_session_message(session, "legion.build.verbose.plan_target", [
                                        SessionOption { name: "target", value: compile_plan.canonical_target }
                                    ]))
                                    std.io.print_line(legion_session_message(session, "legion.build.verbose.plan_output", [
                                        SessionOption { name: "path", value: compile_plan.output_dir }
                                    ]))
                                    std.io.print_line(legion_session_message(session, "legion.build.verbose.executor_mode", [
                                        SessionOption { name: "mode", value: legion_executor_mode_text(execution_request.executor_mode) }
                                    ]))
                                    std.io.print_line(legion_session_message(session, "legion.build.verbose.plan_snapshot", [
                                        SessionOption { name: "path", value: compile_plan_snapshot_path(compile_plan.output_dir) }
                                    ]))
                                    std.io.print_line(legion_session_message(session, "legion.build.verbose.backend_request", [
                                        SessionOption { name: "path", value: backend_execution_snapshot_path(execution_request.output_dir) }
                                    ]))
                                    std.io.print_line(legion_session_message(session, "legion.build.verbose.backend_result", [
                                        SessionOption { name: "path", value: backend_execution_result_snapshot_path(execution_request.output_dir) }
                                    ]))
                                    std.io.print_line(legion_session_message(session, "legion.build.verbose.executor", [
                                        SessionOption { name: "executor", value: execution_result.executor_kind }
                                    ]))
                                }

                                if !execution_result.success {
                                    if execution_result.error.length() > 0 {
                                        std.io.error(legion_session_message(session, "legion.build.error_prefix", [
                                            SessionOption { name: "detail", value: execution_result.error }
                                        ]))
                                    }
                                    let mut diagnostic_index: usize = 0
                                    while diagnostic_index < execution_result.diagnostics.length() {
                                        std.io.error(legion_render_build_diagnostic(execution_result.diagnostics⁅diagnostic_index⁆, compile_plan, session))
                                        diagnostic_index = diagnostic_index + 1
                                    }
                                    return 1
                                }
                            case Fail(error):
                                std.io.error(legion_session_message(session, "legion.build.plan_failed", [
                                    SessionOption { name: "detail", value: error.message }
                                ]))
                                return 1
                        }
                        context_index = context_index + 1
                    }
                    return 0
                case Fail(error):
                    std.io.error(legion_session_message(session, "legion.build.context_failed", [
                        SessionOption { name: "detail", value: error.message }
                    ]))
                    return 1
            }
        case Fail(error):
            std.io.error(legion_session_message(session, "legion.build.manifest_failed", [
                SessionOption { name: "detail", value: error.message }
            ]))
            return 1
    }
    return 1
}

micro emit_workspace_member(
    member_dir: utf8,
    request: BuildRequest,
    session: LegionToolResourceSession,
    mut build_index: LegionWorkspaceIndex,
    mut service: NyarSession
) -> i32 {
    let nested_manifest: utf8 = path_join(member_dir, "legions.von")
    if std.io.file_exists(nested_manifest) {
        return emit_workspace_build(member_dir, request, session, build_index, service)
    }

    let project_manifest: utf8 = path_join(member_dir, "legion.von")
    if std.io.file_exists(project_manifest) {
        return emit_single_project_build(member_dir, request, session, build_index, service)
    }
    return 0
}

micro emit_workspace_build(
    project_dir: utf8,
    request: BuildRequest,
    session: LegionToolResourceSession,
    mut build_index: LegionWorkspaceIndex,
    mut service: NyarSession
) -> i32 {
    let language: utf8 = session.language
    let manifest_path: utf8 = find_workspace_manifest_path(project_dir)
    if manifest_path.length() == 0 {
        std.io.error(legion_session_message(session, "legion.build.workspace_manifest_missing", []))
        return 1
    }

    let workspace_dir: utf8 = workspace_root_dir(manifest_path)
    match legion_read_workspace_manifest(manifest_path, language) {
        case Fine(manifest):
            let members: [utf8] = manifest.members
            if members.length() == 0 {
                std.io.error(legion_session_message(session, "legion.build.workspace_members_empty", []))
                return 1
            }

            let mut member_index: usize = 0
            while member_index < members.length() {
                let member_dir: utf8 = path_join(workspace_dir, members⁅member_index⁆)
                let code: i32 = emit_workspace_member(member_dir, request, session, build_index, service)
                if code != 0 {
                    return code
                }
                member_index = member_index + 1
            }
            return 0
        case Fail(error):
            std.io.error(legion_session_message(session, "legion.build.workspace_manifest_failed", [
                SessionOption { name: "detail", value: error.message }
            ]))
            return 1
    }
}

micro parse_legion_request(command: LegionCommand, command_name: utf8, args: [utf8]) -> LegionCliRequest {
    match command {
        case Build:
            return Build { request: parse_build_request(args) }
        case Test:
            let mut tests: BuildRequest = parse_build_request(args)
            match tests.demand {
                case NamedTest { name }: ()
                case NamedEntry { name }: tests.demand = NamedTest { name: name }
                else: tests.demand = AllTests
            }
            return Build { request: tests }
        case Check:
            return Check { request: parse_build_request(args), lint: parse_lint_options(args) }
        case Publish:
            let registry_mode: bool = args_has_flag(args, "--registry") || args_has_flag(args, "--dry-run") || args_has_flag(args, "--bump")
            return Publish { request: parse_build_request(args), registry_mode: registry_mode }
        case Install:
            return Install { args: args }
        case Add:
            return Add { args: args }
        case Remove:
            return Remove { args: args }
        case Update:
            return Update { args: args }
        case Search:
            return Search { args: args }
        case Info:
            return Info { args: args }
        case Vendor:
            return Vendor { args: args }
        case Help:
            return Help
        case Version:
            return Version
        case Unknown:
            return Unknown { name: command_name }
    }
}

micro execute_build_from_cli(project: utf8, target: utf8, output: utf8, verbose: bool, language: utf8, build_host: utf8, mut service: NyarSession) -> i32 {
    let request: BuildRequest = BuildRequest {
        project: project, target: target, output: output, verbose: verbose, language: language,
        build_host: build_host, demand: UnspecifiedDemand, language_options: []
    }
    return execute_build_from_request(request, service)
}

micro execute_build_from_request(request: BuildRequest, mut service: NyarSession) -> i32 {
    let session: LegionToolResourceSession = legion_tool_resource_session(request.language)
    let effective_language: utf8 = session.language
    let project_dir: utf8 = match resolve_project_dir(request.project, effective_language) {
        case Fine(path):
            path
        case Fail(error):
            std.io.error(error)
            return 1
    }
    let workspace_manifest: utf8 = find_workspace_manifest_path(project_dir)
    let project_manifest: utf8 = path_join(project_dir, "legion.von")
    let mut build_index: LegionWorkspaceIndex = legion_workspace_index_new()

    if std.io.file_exists(project_manifest) {
        return emit_single_project_build(project_dir, request, session, build_index, service)
    }

    if workspace_manifest.length() > 0 {
        return emit_workspace_build(project_dir, request, session, build_index, service)
    }

    std.io.error(legion_session_message(session, "legion.build.manifest_missing", []))
    return 1
}

enums LegionCommand {
    Build
    Test
    Check
    Publish
    Install
    Add
    Remove
    Update
    Search
    Info
    Vendor
    Help
    Version
    Unknown
}

# CLI 边界唯一一次把命令文本解析为封闭枚举；执行层只消费枚举，不再比较字符串。
micro parse_legion_command(name: utf8) -> LegionCommand {
    if name == "--version" || name == "-V" {
        return Version
    }
    if name == "--help" || name == "-h" {
        return Help
    }
    if name == "build" {
        return Build
    }
    if name == "test" { return Test }
    if name == "check" {
        return Check
    }
    if name == "publish" {
        return Publish
    }
    if name == "install" {
        return Install
    }
    if name == "add" {
        return Add
    }
    if name == "remove" {
        return Remove
    }
    if name == "update" {
        return Update
    }
    if name == "search" {
        return Search
    }
    if name == "info" {
        return Info
    }
    if name == "vendor" {
        return Vendor
    }
    return Unknown
}

micro execute_legion(args: [utf8], mut service: NyarSession) -> i32 {
    if args.length() == 0 {
        print_root_help("en-US")
        return 0
    }

    let cmd_name: utf8 = args⁅0⁆
    let command: LegionCommand = parse_legion_command(cmd_name)
    let cmd_args: [utf8] = collect_tail_args(args, 1)
    let invocation: LegionCliRequest = parse_legion_request(command, cmd_name, cmd_args)

    match invocation {
        case Version:
            std.io.print_line(version_text(parse_build_request(cmd_args).language))
        case Help:
            print_root_help(parse_build_request(cmd_args).language)
        case Build { request }:
            return execute_build_from_request(request, service)
        case Check { request, lint }:
            return execute_check_from_request(request, lint, service)
        case Publish { request, registry_mode }:
            execute_publish(request, registry_mode)
        case Install { args }:
            execute_install(args)
        case Add { args }:
            execute_add(args)
        case Remove { args }:
            execute_remove(args)
        case Update { args }:
            execute_update(args)
        case Search { args }:
            execute_search(args)
        case Info { args }:
            execute_info(args)
        case Vendor { args }:
            execute_vendor(args)
        case Unknown { name }:
            let unknown_language: utf8 = parse_build_request(cmd_args).language
            std.io.error(legion_resource_message("legion.cli.unknown_command", [
                SessionOption { name: "command", value: name }
            ], unknown_language))
            print_root_help(unknown_language)
            return 1
    }
    return 0
}
