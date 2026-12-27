namespace nyar.test;

using nyar;
using std.types.{Option, Some, None};

# 目标解析验收（01 §2.4）：字段独立、简写只解析一次，平台/交付/宿主合同分维。
# 旧注册表 API 已不存在；这里只使用当前 CanonicalTarget 入口。

micro expect_text(target: CanonicalTarget, expected: utf8, message: utf8) -> unit {
    if canonical_target_text(target) != expected {
        std::types::panic(message)
    }
}

[test]
micro test_builtin_targets_keep_canonical_identity() {
    match parse_target_resolution("jvm-openjdk-unknown") {
        case Resolved { target }:
            expect_text(target, "jvm-openjdk-unknown-managed", "jvm default abi must normalize to canonical identity")
        case _:
            std::types::panic("jvm three-segment form must resolve")
    }
    match parse_target_resolution("jvm-openjdk-unknown-managed") {
        case Resolved { target }:
            expect_text(target, "jvm-openjdk-unknown-managed", "jvm explicit abi must keep canonical identity")
        case _:
            std::types::panic("jvm four-segment form must resolve")
    }
    match parse_target_resolution("gnosis-unknown-native") {
        case Resolved { target }:
            expect_text(target, "gnosis-unknown-native", "gnosis must resolve without synthetic abi segment")
        case _:
            std::types::panic("gnosis-unknown-native must resolve")
    }
    match parse_target_resolution("x86_64-pc-windows-msvc-node-api") {
        case SyntaxError { detail }:
            ()
        case _:
            std::types::panic("six-segment pseudo target must be a syntax error")
    }
    match parse_target_resolution("x86_64-pc-windows-msvc") {
        case Resolved { target }:
            if target.family != "native" {
                std::types::panic("x86_64-pc-windows-msvc must resolve in native family")
            }
        case _:
            std::types::panic("native target must resolve")
    }
    match parse_target_resolution("aarch64-pc-windows-unknown") {
        case UnknownField { field, value }:
            if field != "abi" || value != "unknown" {
                std::types::panic("unknown abi must be reported by field identity")
            }
        case _:
            std::types::panic("unknown abi must be rejected as unknown field")
    }
    match parse_target_resolution("x86_64-unknown-linux-msvc") {
        case Incompatible { detail }:
            ()
        case _:
            std::types::panic("windows msvc abi on linux must be incompatible")
    }
}

[test]
micro test_host_shorthand_requires_trusted_build_facts() {
    match resolve_target_plan("native", host_build_facts_unknown()) {
        case MissingHostFacts { requested }:
            if requested != "native" {
                std::types::panic("missing host facts must retain requested shorthand")
            }
        case _:
            std::types::panic("native shorthand must not guess a host")
    }
    let host: HostBuildFacts = host_build_facts_from_text("x86_64-pc-windows-msvc")
    match resolve_target_plan("native", host) {
        case Plan { plan }:
            expect_text(plan.target, "x86_64-pc-windows-msvc", "native shorthand must carry host platform")
            match plan.delivery {
                case NativeExecutable:
                    ()
                case _:
                    std::types::panic("native shorthand must request executable delivery")
            }
            match plan.host_contract {
                case NoHostContract:
                    ()
                case _:
                    std::types::panic("native shorthand must not invent host contract")
            }
        case _:
            std::types::panic("native shorthand with host facts must resolve")
    }
}

[test]
micro test_node_shorthand_is_not_bound_to_windows_x64() {
    let linux_host: HostBuildFacts = host_build_facts_from_text("x86_64-unknown-linux-gnu")
    match resolve_target_plan("node", linux_host) {
        case Plan { plan }:
            expect_text(plan.target, "x86_64-unknown-linux-gnu", "node shorthand must preserve sysv host platform")
            match plan.delivery {
                case NodeAddon:
                    ()
                case _:
                    std::types::panic("node shorthand must request addon delivery")
            }
            match plan.host_contract {
                case NodeApi:
                    ()
                case _:
                    std::types::panic("node shorthand must declare Node-API contract")
            }
        case _:
            std::types::panic("node shorthand must resolve from explicit linux host facts")
    }
}

[test]
micro test_host_contract_is_independent_dimension() {
    let wasm_plan: TargetPlan = TargetPlan {
        request: "wasm",
        target: CanonicalTarget {
            architecture: "wasm32",
            vendor: "unknown",
            system: "unknown",
            abi: Some("wasm"),
            family: "wasm"
        },
        delivery: WasmModule,
        host_contract: NoHostContract,
        platform_source: AliasFixed
    }
    match target_plan_with_host_contract(wasm_plan, "node-api") {
        case Incompatible { detail }:
            ()
        case _:
            std::types::panic("Node-API contract must reject non-native family")
    }
    let native_plan: TargetPlan = TargetPlan {
        request: "x86_64-unknown-linux-gnu",
        target: CanonicalTarget {
            architecture: "x86_64",
            vendor: "unknown",
            system: "linux",
            abi: Some("gnu"),
            family: "native"
        },
        delivery: NativeExecutable,
        host_contract: NoHostContract,
        platform_source: ExplicitPlatform
    }
    match target_plan_with_host_contract(native_plan, "node-api") {
        case Plan { plan }:
            match plan.delivery {
                case NodeAddon:
                    ()
                case _:
                    std::types::panic("host contract must select addon delivery independently")
            }
            match plan.host_contract {
                case NodeApi:
                    ()
                case _:
                    std::types::panic("host contract must be recorded independently")
            }
            expect_text(plan.target, "x86_64-unknown-linux-gnu", "host contract must not rewrite target platform")
        case _:
            std::types::panic("Node-API contract must compose with native platform")
    }
    match target_plan_with_host_contract(native_plan, "node") {
        case UnknownField { field, value }:
            if field != "host_abi" || value != "node" {
                std::types::panic("unknown host contract must be reported by field identity")
            }
        case _:
            std::types::panic("host contract vocabulary is closed to node-api")
    }
}

[test]
micro test_invalid_build_host_facts_are_reported_structurally() {
    let invalid: HostBuildFacts = host_build_facts_from_text("not-a-real-platform")
    match resolve_target_plan("native", invalid) {
        case InvalidHostFacts { text }:
            if text != "not-a-real-platform" {
                std::types::panic("invalid host facts must retain the offending text")
            }
        case _:
            std::types::panic("invalid build host text must not collapse into missing host facts")
    }
    let short_invalid: HostBuildFacts = host_build_facts_from_text("x86_64-pc")
    match resolve_target_plan("x86_64-pc-windows-msvc", short_invalid) {
        case InvalidHostFacts { text }:
            if text != "x86_64-pc" {
                std::types::panic("syntax-broken build host text must be reported as invalid")
            }
        case _:
            std::types::panic("invalid build host facts must be rejected even for explicit platforms")
    }
    match resolve_target("node", "not-a-real-platform") {
        case Incompatible { detail }:
            ()
        case _:
            std::types::panic("resolve_target must surface invalid host facts as incompatible")
    }
}

[test]
micro test_host_shorthand_rejects_non_native_build_facts() {
    let wasm_host: HostBuildFacts = host_build_facts_from_text("wasm32-unknown-unknown-wasm")
    match resolve_target_plan("native", wasm_host) {
        case Incompatible { detail }:
            ()
        case _:
            std::types::panic("host shorthand must reject non-native build host facts")
    }
    match resolve_target_plan("node", wasm_host) {
        case Incompatible { detail }:
            ()
        case _:
            std::types::panic("node shorthand must reject non-native build host facts")
    }
    let linux_host: HostBuildFacts = host_build_facts_from_text("x86_64-unknown-linux-gnu")
    match resolve_target_plan("node", linux_host) {
        case Plan { plan }:
            match plan.platform_source {
                case BuildHostFact:
                    ()
                case _:
                    std::types::panic("node shorthand must record build host constraint source")
            }
        case _:
            std::types::panic("node shorthand must resolve from trusted linux host facts")
    }
    match resolve_target("node", "x86_64-unknown-linux-gnu") {
        case Resolved { target }:
            expect_text(target, "x86_64-unknown-linux-gnu", "resolve_target must resolve node through structured plan")
        case _:
            std::types::panic("resolve_target node shorthand must resolve from trusted host triple")
    }
    match resolve_target("native", "") {
        case Incompatible { detail }:
            ()
        case _:
            std::types::panic("resolve_target must not guess a native host")
    }
}

[test]
micro test_cross_request_keeps_explicit_platform_and_separate_contract() {
    let linux_host: HostBuildFacts = host_build_facts_from_text("x86_64-unknown-linux-gnu")
    match resolve_target_plan("x86_64-pc-windows-msvc", linux_host) {
        case Plan { plan }:
            expect_text(plan.target, "x86_64-pc-windows-msvc", "explicit platform must not follow the build host")
            match plan.platform_source {
                case ExplicitPlatform:
                    ()
                case _:
                    std::types::panic("explicit platform must keep explicit constraint source")
            }
            match plan.host_contract {
                case NoHostContract:
                    ()
                case _:
                    std::types::panic("explicit platform must not invent a host contract")
            }
            match plan.delivery {
                case NativeExecutable:
                    ()
                case _:
                    std::types::panic("explicit native platform must default to executable delivery")
            }
            match target_plan_with_host_contract(plan, "node-api") {
                case Plan { plan: with_contract }:
                    expect_text(with_contract.target, "x86_64-pc-windows-msvc", "manifest host contract must not rewrite explicit platform")
                    match with_contract.platform_source {
                        case ExplicitPlatform:
                            ()
                        case _:
                            std::types::panic("host contract must preserve platform constraint source")
                    }
                    match with_contract.delivery {
                        case NodeAddon:
                            ()
                        case _:
                            std::types::panic("manifest host contract must select addon delivery")
                    }
                    match with_contract.host_contract {
                        case NodeApi:
                            ()
                        case _:
                            std::types::panic("manifest host contract must be recorded independently")
                    }
                case _:
                    std::types::panic("Node-API contract must compose with explicit native platform")
            }
        case _:
            std::types::panic("explicit platform must resolve regardless of build host")
    }
    let windows_host: HostBuildFacts = host_build_facts_from_text("x86_64-pc-windows-msvc")
    match resolve_target_plan("x86_64-unknown-linux-gnu", windows_host) {
        case Plan { plan }:
            expect_text(plan.target, "x86_64-unknown-linux-gnu", "explicit linux platform must not follow the windows build host")
            match plan.platform_source {
                case ExplicitPlatform:
                    ()
                case _:
                    std::types::panic("explicit linux platform must keep explicit constraint source")
            }
        case _:
            std::types::panic("explicit linux platform must resolve from windows build host")
    }
}

[test]
micro test_structured_target_identity_compares_fields() {
    let gnu: Option<CanonicalTarget> = parse_target("x86_64-unknown-linux-gnu")
    let gnu_again: Option<CanonicalTarget> = parse_target("x86_64-unknown-linux-gnu")
    let musl: Option<CanonicalTarget> = parse_target("x86_64-unknown-linux-musl")
    if gnu.is_none() || gnu_again.is_none() || musl.is_none() {
        std::types::panic("linux x86_64 targets must resolve")
    }
    if !canonical_target_equals(gnu.unwrap(), gnu_again.unwrap()) {
        std::types::panic("identical targets must compare equal by fields")
    }
    if canonical_target_equals(gnu.unwrap(), musl.unwrap()) {
        std::types::panic("different ABI values must not compare equal")
    }
}

[test]
micro test_node_shorthand_rejects_invalid_host_facts_structurally() {
    let invalid: HostBuildFacts = host_build_facts_from_text("x86_64-pc")
    match resolve_target_plan("node", invalid) {
        case InvalidHostFacts { text }:
            if text != "x86_64-pc" {
                std::types::panic("invalid host facts must retain the offending text for node shorthand")
            }
        case _:
            std::types::panic("node with invalid host facts must not resolve or collapse to missing facts")
    }
}

[test]
micro test_host_contract_preserves_shorthand_platform_source() {
    let linux_host: HostBuildFacts = host_build_facts_from_text("x86_64-unknown-linux-gnu")
    match resolve_target_plan("native", linux_host) {
        case Plan { plan }:
            match target_plan_with_host_contract(plan, "node-api") {
                case Plan { with_contract }:
                    match with_contract.platform_source {
                        case BuildHostFact:
                            ()
                        case _:
                            std::types::panic("host contract must preserve the build-host constraint source")
                    }
                    expect_text(with_contract.target, "x86_64-unknown-linux-gnu", "host contract must not rewrite the shorthand platform")
                case _:
                    std::types::panic("node-api contract must compose with the native shorthand plan")
            }
        case _:
            std::types::panic("native shorthand must resolve from the trusted linux host")
    }
}

[test]
micro test_ovm_resolves_without_synthetic_abi_segment() {
    match parse_target_resolution("ovm-unknown-unknown") {
        case Resolved { target }:
            match target.abi {
                case None:
                    ()
                case _:
                    std::types::panic("ovm must keep an absent ABI")
            }
            expect_text(target, "ovm-unknown-unknown", "ovm must render without a synthetic ABI segment")
        case _:
            std::types::panic("ovm-unknown-unknown must resolve")
    }
}

[test]
micro test_empty_target_is_syntax_error_before_host_facts() {
    match resolve_target_plan("", host_build_facts_from_text("x86_64-pc-windows-msvc")) {
        case SyntaxError { detail }:
            ()
        case _:
            std::types::panic("empty target must be a syntax error before host facts are consulted")
    }
}