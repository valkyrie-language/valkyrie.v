namespace nyar.test;

using nyar;
using std.types.{Option, Some, None};

# 注册面验收（01 §2.4、账本 P0-6）：测试提供方新增满足既有族规则的字段后，
# 核心解析器不改代码即可组合；冲突 ABI 仍按组合冲突拒绝。

micro target_test_provider() -> TargetFieldProvider {
    return TargetFieldProvider {
        architectures: [
            TargetArchitecture { name: "riscv64", family: TargetFamily.Native, system_families: [] }
        ],
        vendors: [],
        systems: [],
        abis: [
            TargetAbi { name: "llvm", rules: [TargetAbiFamilyRule { family: TargetFamily.Native, systems: ["linux"] }] }
        ],
        aliases: [
            TargetAlias { name: "riscv", host_based: false, expansion: "riscv64-unknown-linux-gnu", host_contract: "" }
        ]
    }
}

[test]
micro test_provider_architecture_composes_without_core_change() {
    let registry: TargetRegistry = target_registry_with(target_default_registry(), target_test_provider())
    # 新架构 + 既有 ABI 规则：gnu 允许 linux，组合无需改动核心解析器即成立。
    match resolve_target_with(registry, "riscv64-unknown-linux-gnu", "x86_64-pc-windows-msvc") {
        case Resolved { target }:
            if canonical_target_text(target) != "riscv64-unknown-linux-gnu" {
                std::types::panic("provider architecture must compose with a registered abi")
            }
            if !(target.family == TargetFamily.Native) {
                std::types::panic("riscv64 must resolve into the native family")
            }
        else:
            std::types::panic("riscv64-unknown-linux-gnu must resolve")
    }
    # 提供方注册的简写走同一入口，得到同一规范身份。
    match resolve_target_with(registry, "riscv", "x86_64-pc-windows-msvc") {
        case Resolved { target }:
            if canonical_target_text(target) != "riscv64-unknown-linux-gnu" {
                std::types::panic("provider alias must expand to the same canonical identity")
            }
        else:
            std::types::panic("riscv alias must resolve")
    }
}

[test]
micro test_provider_conflicting_abi_still_rejected() {
    let registry: TargetRegistry = target_registry_with(target_default_registry(), target_test_provider())
    # 提供方新 ABI 受族规则约束：llvm 只登记了 linux，windows 组合必须冲突。
    match resolve_target_with(registry, "riscv64-unknown-windows-llvm", "x86_64-pc-windows-msvc") {
        case Incompatible { conflict, value }:
            if !(conflict == TargetConflict.AbiIncompatible) || value != "llvm" {
                std::types::panic("windows llvm must be rejected as an abi incompatibility")
            }
        else:
            std::types::panic("riscv64-unknown-windows-llvm must not resolve")
    }
    # 默认注册表不认识提供方字段：按未知架构分类拒绝。
    match resolve_target("riscv64-unknown-linux-gnu", "x86_64-pc-windows-msvc") {
        case UnknownField { field, value }:
            if field != "architecture" || value != "riscv64" {
                std::types::panic("default registry must report riscv64 as an unknown architecture")
            }
        else:
            std::types::panic("riscv64 must stay unknown to the default registry")
    }
}

[test]
micro test_builtin_targets_keep_canonical_identity() {
    # 三段省略取族默认 ABI，与显式四段等价（账本 P0-2 身份统一）。
    let short: Option<CanonicalTarget> = parse_target("jvm-openjdk-unknown")
    let explicit: Option<CanonicalTarget> = parse_target("jvm-openjdk-unknown-managed")
    if short.is_none() || explicit.is_none() {
        std::types::panic("jvm three- and four-segment forms must resolve")
    }
    if canonical_target_text(short.unwrap()) != canonical_target_text(explicit.unwrap()) {
        std::types::panic("default abi must normalize to the same canonical identity")
    }
    # 无 ABI 族保持三段的规范渲染，不合成空 ABI 段。
    let gnosis: Option<CanonicalTarget> = parse_target("gnosis-unknown-native")
    if gnosis.is_none() || canonical_target_text(gnosis.unwrap()) != "gnosis-unknown-native" {
        std::types::panic("gnosis must resolve without a synthetic abi segment")
    }
    # 已发布执行模型目标不因白名单删除而丢失。
    let spirv: Option<CanonicalTarget> = parse_target("spirv-unknown-vulkan")
    if spirv.is_none() || canonical_target_text(spirv.unwrap()) != "spirv-unknown-vulkan" {
        std::types::panic("spirv-unknown-vulkan must stay a legal target")
    }
    # 六段伪目标在语法层拒绝，不进入字段判断。
    match parse_target_resolution("x86_64-pc-windows-msvc-node-api") {
        case SyntaxError { issue }:
            if !(issue == TargetSyntaxIssue.SegmentCount) {
                std::types::panic("pseudo target must be a segment count syntax error")
            }
        else:
            std::types::panic("pseudo target must not resolve")
    }
}
