namespace legion;

# Legion CLI 请求解析与目标/SDK 枚举边界回归。

[test]
micro test_parse_command_closed_enum() {
    match parse_legion_command("build") {
        case Build:
            ()
        else:
            std::types::panic("build must decode to Build command")
    }
    match parse_legion_command("check") {
        case Check:
            ()
        else:
            std::types::panic("check must decode to Check command")
    }
    match parse_legion_command("unknown-cmd") {
        case Unknown:
            ()
        else:
            std::types::panic("unknown command must decode to Unknown")
    }
}

[test]
micro test_parse_build_request_typed() {
    let args: [utf8] = ["demo", "--target", "wasm-node", "--output", "dist-out", "--verbose"]
    let request: LegionCliRequest = parse_legion_request(Build, "build", args)
    match request {
        case Build { request }:
            if request.project != "demo" || request.target != "wasm-node" || request.output != "dist-out" || !request.verbose {
                std::types::panic("build request fields must be parsed once")
            }
        else:
            std::types::panic("build command must produce Build request")
    }
}

[test]
micro test_parse_check_request_lint_options() {
    let args: [utf8] = ["--no-lint", "--warn-lines=10", "--error-lines=20"]
    let request: LegionCliRequest = parse_legion_request(Check, "check", args)
    match request {
        case Check { request, lint }:
            if request.project != "" || lint.enabled || lint.warn_lines != 10 || lint.error_lines != 20 {
                std::types::panic("check request must carry parsed lint options")
            }
        else:
            std::types::panic("check command must produce Check request")
    }
    let defaults: LegionLintOptions = empty_lint_options()
    if !defaults.enabled || !defaults.semantic_enabled || defaults.warn_lines != 1024 || defaults.error_lines != 4096 {
        std::types::panic("lint defaults must match file-lines contract")
    }
    let semantic_off_args: [utf8] = ["--no-semantic-lint"]
    let semantic_off: LegionCliRequest = parse_legion_request(Check, "check", semantic_off_args)
    match semantic_off {
        case Check { request, lint }:
            if lint.enabled || lint.semantic_enabled {
                std::types::panic("semantic lint flag must disable only semantic rules")
            }
        else:
            std::types::panic("check command must produce Check request")
    }
}

[test]
micro test_target_architecture_and_sdk_enums() {
    if legion_canonical_target("wasm-node") != "wasm32-node-unknown-wasm" {
        std::types::panic("wasm-node alias must canonicalize")
    }
    match legion_parse_architecture("wasm32") {
        case Wasm:
            ()
        else:
            std::types::panic("wasm32 architecture must decode to Wasm")
    }
    match legion_parse_architecture("unknown-arch") {
        case Unknown:
            ()
        else:
            std::types::panic("unknown architecture must decode to Unknown")
    }
    match legion_parse_sdk_kind("distribution-default") {
        case DistributionDefault:
            ()
        else:
            std::types::panic("distribution-default sdk kind must decode")
    }
    match legion_parse_sdk_kind("") {
        case Absent:
            ()
        else:
            std::types::panic("empty sdk kind must decode to Absent")
    }
    match legion_parse_publish_format("nuget") {
        case Nuget:
            ()
        else:
            std::types::panic("nuget publish format must decode")
    }
    match legion_parse_publish_format("unknown") {
        case Unknown:
            ()
        else:
            std::types::panic("unknown publish format must decode to Unknown")
    }
}
