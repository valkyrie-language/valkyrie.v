namespace nyar;

using nyar;

using std.types::{Option, Some, None};

# 目标解析唯一入口（01 §2.4）。合法性按规则求得：
# 第一层语法（简写或三/四段，各段非空，五段以上即语法错误）；
# 第二层字段身份（架构/供应方/系统/ABI 各自独立词汇表）与目标族规则（字段间关系，
# 区分 ABI 必填、有唯一默认、族无 ABI 三种情形）；
# 第三层工具链能力与第四层交付描述不在本文件——合法目标不因缺少 emitter 或 SDK 改变身份。
# 禁止枚举完整目标串或预生成字段组合；新增符合规则的字段组合无需改动本文件。

structure CanonicalTarget {
    architecture: utf8
    vendor: utf8
    system: utf8
    # 显式 ABI 或族默认值；该族无 ABI 时为 None。
    abi: Option<utf8>
    # 目标族：native、wasm、wasi、jvm、clr、ovm、gnosis。
    family: utf8
}

# 解析结果分类（01 §2.4 第 3 条：区分语法错误、未知字段、字段组合冲突）。
unite TargetResolution {
    [constructor]
    Resolved { target: CanonicalTarget }
    [constructor]
    SyntaxError { detail: utf8 }
    [constructor]
    UnknownField { field: utf8, value: utf8 }
    [constructor]
    Incompatible { detail: utf8 }
}

# ── 字段词汇表（按字段独立登记，不是组合白名单）──────────────────

micro target_architectures() -> [utf8] {
    # 原生架构 + 执行模型标识；新增处理器只需在此追加一个架构名。
    return ["x86_64", "aarch64", "wasm32", "jvm", "clr", "ovm", "gnosis"]
}

micro target_vendors() -> [utf8] {
    return ["pc", "unknown", "apple", "microsoft", "openjdk", "unity", "graalvm", "android", "wechat", "deno", "bun"]
}

micro target_systems() -> [utf8] {
    # JS 装载环境（browser/deno/bun 等）属宿主配置，不占用平台字段（01 §2.4）。
    # wechat/deno/bun 作为过渡期系统值保留，清退随 Wasm 宿主配置改造批次裁定（账本 P1）。
    return ["windows", "linux", "darwin", "unknown", "wasi", "wasip1", "wasip2", "wasip3", "android", "ios", "native", "browser", "wechat", "deno", "bun"]
}

micro target_abis() -> [utf8] {
    return ["msvc", "gnu", "musl", "wasm", "wasip3", "managed", "native", "dex", "nativeaot", "il2cpp", "vulkan"]
}

micro target_families() -> [utf8] {
    return ["native", "wasm", "wasi", "jvm", "clr", "ovm", "gnosis"]
}

micro target_known(list: [utf8], value: utf8) -> bool {
    let mut index: usize = 0
    while index < list.length() {
        if list⁅index⁆ == value {
            return true
        }
        index = index + 1
    }
    return false
}

enums TargetField {
    TargetArchitecture
    TargetVendor
    TargetSystem
    TargetAbi
    TargetFamily
}

micro target_field(name: utf8) -> Option<TargetField> {
    if name == "architecture" { return Some(TargetArchitecture) }
    if name == "vendor" { return Some(TargetVendor) }
    if name == "system" { return Some(TargetSystem) }
    if name == "abi" { return Some(TargetAbi) }
    if name == "family" { return Some(TargetFamily) }
    return None
}

# Unknown values are errors, distinct from valid constraints on other targets.
micro target_field_matches(target: CanonicalTarget, field: TargetField, value: utf8) -> Option<bool> {
    match field {
        case TargetArchitecture:
            if !target_known(target_architectures(), value) { return None }
            return Some(target.architecture == value)
        case TargetVendor:
            if !target_known(target_vendors(), value) { return None }
            return Some(target.vendor == value)
        case TargetSystem:
            if !target_known(target_systems(), value) { return None }
            return Some(target.system == value)
        case TargetAbi:
            if !target_known(target_abis(), value) { return None }
            return Some(target.abi.is_some() && target.abi.unwrap() == value)
        case TargetFamily:
            if !target_known(target_families(), value) { return None }
            return Some(target.family == value)
    }
}

# ── 目标族规则：字段间关系，不做笛卡尔积穷举 ────────────────────

micro target_family_of(architecture: utf8, system: utf8) -> utf8 {
    if architecture == "wasm32" {
        if system == "wasi" || system == "wasip1" || system == "wasip2" || system == "wasip3" {
            return "wasi"
        }
        return "wasm"
    }
    if architecture == "jvm" {
        return "jvm"
    }
    if architecture == "clr" {
        return "clr"
    }
    if architecture == "ovm" {
        return "ovm"
    }
    if architecture == "gnosis" {
        return "gnosis"
    }
    return "native"
}

# ABI 与系统的兼容性由所属规则声明（字段级约束，非组合表）。
micro target_abi_allowed(family: utf8, abi: utf8, system: utf8) -> bool {
    if family == "native" {
        if abi == "msvc" {
            return system == "windows"
        }
        if abi == "gnu" {
            return system == "linux" || system == "windows"
        }
        if abi == "musl" {
            return system == "linux"
        }
        return false
    }
    if family == "wasm" {
        return abi == "wasm"
    }
    if family == "wasi" {
        # Preview 3 合同：拒绝 Preview 1/2，不降级（01 §2.4）。
        return abi == "wasip3"
    }
    if family == "jvm" {
        return abi == "managed" || abi == "dex" || abi == "native"
    }
    if family == "clr" {
        return abi == "managed" || abi == "nativeaot" || abi == "il2cpp"
    }
    if family == "ovm" {
        return abi == "managed"
    }
    if family == "gnosis" {
        return abi == "native"
    }
    return false
}

# 族默认 ABI：Some(值) 表示三段省略 ABI 时的唯一默认；None 表示不可省略或族无 ABI。
micro target_family_default_abi(family: utf8, system: utf8) -> Option<utf8> {
    if family == "wasm" {
        return Some("wasm")
    }
    if family == "wasi" {
        return Some("wasip3")
    }
    if family == "jvm" || family == "clr" {
        return Some("managed")
    }
    return None
}

# 该族是否允许完全无 ABI（ovm-unknown-unknown、gnosis-unknown-native 形态）。
micro target_family_allows_missing_abi(family: utf8) -> bool {
    return family == "ovm" || family == "gnosis"
}

# 原生族要求真实处理器架构；执行模型标识不得冒充原生平台。
micro target_native_arch_valid(architecture: utf8) -> bool {
    return architecture == "x86_64" || architecture == "aarch64"
}

# wasi 族系统必须声明 Preview 3（wasip1/wasip2 在字段身份阶段即拒绝，避免降级）。
micro target_wasi_system_valid(system: utf8) -> bool {
    return system == "wasi" || system == "wasip3"
}

micro target_resolve_fields(architecture: utf8, vendor: utf8, system: utf8, abi: Option<utf8>) -> TargetResolution {
    if !target_known(target_architectures(), architecture) {
        return UnknownField { field: "architecture", value: architecture }
    }
    if !target_known(target_vendors(), vendor) {
        return UnknownField { field: "vendor", value: vendor }
    }
    if !target_known(target_systems(), system) {
        return UnknownField { field: "system", value: system }
    }
    let family: utf8 = target_family_of(architecture, system)
    if family == "native" && !target_native_arch_valid(architecture) {
        return Incompatible { detail: "原生目标族要求真实处理器架构" }
    }
    if family == "wasi" && !target_wasi_system_valid(system) {
        return Incompatible { detail: "WASI 目标仅接受 Preview 3 合同" }
    }
    let mut resolved_abi: Option<utf8> = None
    match abi {
        case Some(value):
            if !target_known(target_abis(), value) {
                return UnknownField { field: "abi", value: value }
            }
            if !target_abi_allowed(family, value, system) {
                return Incompatible { detail: "ABI 与目标族或系统不兼容" }
            }
            resolved_abi = Some(value)
        case None:
            let default_abi: Option<utf8> = target_family_default_abi(family, system)
            match default_abi {
                case Some(value):
                    resolved_abi = Some(value)
                case None:
                    if !target_family_allows_missing_abi(family) {
                        return Incompatible { detail: "该目标族要求显式 ABI 且无唯一默认值" }
                    }
                    resolved_abi = None
            }
    }
    return Resolved { target: CanonicalTarget {
        architecture: architecture,
        vendor: vendor,
        system: system,
        abi: resolved_abi,
        family: family
    } }
}

# 第二层入口：分段 → 字段身份 → 族规则。
micro parse_target_resolution(triple: utf8) -> TargetResolution {
    let parts: [utf8] = triple.split("-")
    let count: usize = parts.length()
    if count != 3 && count != 4 {
        return SyntaxError { detail: "目标必须是三段式或四段式" }
    }
    let architecture: utf8 = parts⁅0⁆
    let vendor: utf8 = parts⁅1⁆
    let system: utf8 = parts⁅2⁆
    if architecture.is_empty() || vendor.is_empty() || system.is_empty() {
        return SyntaxError { detail: "目标段不得为空" }
    }
    let mut abi: Option<utf8> = None
    if count == 4 {
        if parts⁅3⁆.is_empty() {
            return SyntaxError { detail: "ABI 段不得为空" }
        }
        abi = Some(parts⁅3⁆)
    }
    return target_resolve_fields(architecture, vendor, system, abi)
}

# ── 独立维度：目标请求、交付形式、宿主合同与可信构建机事实 ──────────
# 平台（架构/供应方/系统/ABI）、交付形式、宿主合同分别建模；`native`/`node` 不再
# 展开为同一平台串后由下游回查原始请求。简写只在此解析一次。

# 可信构建机事实由外部（CLI 参数或宿主报告）提供，不从当前目录路径猜测。
# `invalid_text` 非空表示提供了文本但不是合法原生目标，与会话缺失分开诊断。
structure HostBuildFacts {
    known: bool
    invalid_text: utf8
    target: CanonicalTarget
}

micro host_build_facts_unknown() -> HostBuildFacts {
    return HostBuildFacts {
        known: false,
        invalid_text: "",
        target: CanonicalTarget {
            architecture: "",
            vendor: "",
            system: "",
            abi: None,
            family: ""
        }
    }
}

micro host_build_facts_invalid(text: utf8) -> HostBuildFacts {
    return HostBuildFacts {
        known: false,
        invalid_text: text,
        target: CanonicalTarget {
            architecture: "",
            vendor: "",
            system: "",
            abi: None,
            family: ""
        }
    }
}

micro host_build_facts_from_text(text: utf8) -> HostBuildFacts {
    let value: utf8 = text.trim().to_ascii_lowercase()
    if value.length() == 0 {
        return host_build_facts_unknown()
    }
    match parse_target_resolution(value) {
        case Resolved { target }:
            return HostBuildFacts { known: true, invalid_text: "", target: target }
        else:
            return host_build_facts_invalid(value)
    }
}

enums TargetDelivery {
    NativeExecutable
    NativeLibrary
    WasmModule
    WasiModule
    JvmArchive
    ManagedAssembly
    OvmProgram
    GnosisProgram
    NodeAddon
}

enums TargetHostContract {
    NoHostContract
    NodeApi
}

micro target_host_contract(value: utf8) -> Option<TargetHostContract> {
    if value == target_host_contract_text(NoHostContract) { return Some(NoHostContract) }
    if value == target_host_contract_text(NodeApi) { return Some(NodeApi) }
    return None
}

micro target_host_contract_text(contract: TargetHostContract) -> utf8 {
    match contract {
        case NodeApi:
            return "node-api"
        case NoHostContract:
            return ""
    }
}

enums PlatformConstraintSource {
    ExplicitPlatform
    BuildHostFact
    AliasFixed
}

structure TargetPlan {
    request: utf8
    target: CanonicalTarget
    delivery: TargetDelivery
    host_contract: TargetHostContract
    platform_source: PlatformConstraintSource
}

unite TargetPlanResolution {
    [constructor]
    Plan { plan: TargetPlan }
    [constructor]
    MissingHostFacts { requested: utf8 }
    [constructor]
    InvalidHostFacts { text: utf8 }
    [constructor]
    SyntaxError { detail: utf8 }
    [constructor]
    UnknownField { field: utf8, value: utf8 }
    [constructor]
    Incompatible { detail: utf8 }
}

micro target_default_delivery(target: CanonicalTarget) -> TargetDelivery {
    if target.family == "wasm" {
        return WasmModule
    }
    if target.family == "wasi" {
        return WasiModule
    }
    if target.family == "jvm" {
        return JvmArchive
    }
    if target.family == "clr" {
        return ManagedAssembly
    }
    if target.family == "ovm" {
        return OvmProgram
    }
    if target.family == "gnosis" {
        return GnosisProgram
    }
    return NativeExecutable
}

# 固定平台简写（不依赖构建机）；宿主简写 native/node 单独处理。
micro target_fixed_alias_platform(value: utf8) -> Option<utf8> {
    if value == "wasm" {
        return Some("wasm32-unknown-unknown-wasm")
    }
    if value == "wasi" {
        return Some("wasm32-unknown-wasi-wasip3")
    }
    if value == "browser" {
        return Some("wasm32-unknown-browser-wasm")
    }
    if value == "wechat" {
        return Some("wasm32-wechat-unknown-wasm")
    }
    if value == "deno" {
        return Some("wasm32-deno-unknown-wasm")
    }
    if value == "bun" {
        return Some("wasm32-bun-unknown-wasm")
    }
    if value == "jvm" {
        return Some("jvm-openjdk-unknown-managed")
    }
    if value == "clr" {
        return Some("clr-microsoft-unknown-managed")
    }
    if value == "ovm" {
        return Some("ovm-unknown-unknown")
    }
    if value == "gnosis" {
        return Some("gnosis-unknown-native")
    }
    return None
}

# 结构化目标请求解析：平台约束、交付形式、宿主合同分别产出；简写只解析一次。
micro resolve_target_plan(input: utf8, host: HostBuildFacts) -> TargetPlanResolution {
    let value: utf8 = input.trim().to_ascii_lowercase()
    if value.length() == 0 {
        return SyntaxError { detail: "目标为空" }
    }
    if host.invalid_text.length() > 0 {
        return InvalidHostFacts { text: host.invalid_text }
    }
    if value == "native" || value == "node" {
        if !host.known {
            return MissingHostFacts { requested: value }
        }
        if host.target.family != "native" {
            return Incompatible { detail: "宿主相关目标要求原生构建机事实" }
        }
        let delivery: TargetDelivery = if value == "node" {
            NodeAddon
        }
        else {
            NativeExecutable
        }
        let contract: TargetHostContract = if value == "node" {
            NodeApi
        }
        else {
            NoHostContract
        }
        return Plan { plan: TargetPlan {
            request: value,
            target: host.target,
            delivery: delivery,
            host_contract: contract,
            platform_source: BuildHostFact
        } }
    }
    match target_fixed_alias_platform(value) {
        case Some(platform):
            match parse_target_resolution(platform) {
                case Resolved { target }:
                    return Plan { plan: TargetPlan {
                        request: value,
                        target: target,
                        delivery: target_default_delivery(target),
                        host_contract: NoHostContract,
                        platform_source: AliasFixed
                    } }
                case SyntaxError { detail }:
                    return SyntaxError { detail: detail }
                case UnknownField { field, value }:
                    return UnknownField { field: field, value: value }
                case Incompatible { detail }:
                    return Incompatible { detail: detail }
            }
        case None:
            ()
    }
    match parse_target_resolution(value) {
        case Resolved { target }:
            return Plan { plan: TargetPlan {
                request: value,
                target: target,
                delivery: target_default_delivery(target),
                host_contract: NoHostContract,
                platform_source: ExplicitPlatform
            } }
        case SyntaxError { detail }:
            return SyntaxError { detail: detail }
        case UnknownField { field, value }:
            return UnknownField { field: field, value: value }
        case Incompatible { detail }:
            return Incompatible { detail: detail }
    }
}

# 宿主合同作为独立维度附加到已解析目标；Node-API 不绑定 Windows/x64。
micro target_plan_with_host_contract(plan: TargetPlan, host_abi: utf8) -> TargetPlanResolution {
    let value: utf8 = host_abi.trim().to_ascii_lowercase()
    if value.length() == 0 {
        return Plan { plan: plan }
    }
    if value == target_host_contract_text(NodeApi) {
        if plan.target.family != "native" {
            return Incompatible { detail: "Node-API 宿主合同要求原生目标族" }
        }
        return Plan { plan: TargetPlan {
            request: plan.request,
            target: plan.target,
            delivery: NodeAddon,
            host_contract: NodeApi,
            platform_source: plan.platform_source
        } }
    }
    return UnknownField { field: "host_abi", value: host_abi }
}

# 兼容入口：任何失败折叠为 None。
micro parse_target(triple: utf8) -> Option<CanonicalTarget> {
    let outcome: TargetResolution = parse_target_resolution(triple)
    match outcome {
        case Resolved { target }:
            return Some(target)
        else:
            return None
    }
}

# 规范渲染：语义等价的目标（简写、三段、四段）得到同一字符串，
# 供清单匹配、输出目录与缓存键统一使用（账本 P0-2）。
micro canonical_target_text(target: CanonicalTarget) -> utf8 {
    let head: utf8 = target.architecture ++ "-" ++ target.vendor ++ "-" ++ target.system
    match target.abi {
        case Some(value):
            return head ++ "-" ++ value
        case None:
            return head
    }
}

# ABI 字段单独渲染（无 ABI 返回空串）。
micro canonical_abi_text(abi: Option<utf8>) -> utf8 {
    match abi {
        case Some(value):
            return value
        case None:
            return ""
    }
}

# 作者面简写与宿主简写统一在 resolve_target_plan 中结构化解析；
# 不再保留把简写展开为规范字符串的第二套别名表。
# 结构化目标身份比较：字段逐项比较，不做规范字符串反查或重新解析。
micro target_abi_same(left: Option<utf8>, right: Option<utf8>) -> bool {
    match left {
        case Some(left_value):
            match right {
                case Some(right_value):
                    return left_value == right_value
                case None:
                    return false
            }
        case None:
            match right {
                case Some(_):
                    return false
                case None:
                    return true
            }
    }
}

micro canonical_target_equals(left: CanonicalTarget, right: CanonicalTarget) -> bool {
    if left.architecture != right.architecture {
        return false
    }
    if left.vendor != right.vendor {
        return false
    }
    if left.system != right.system {
        return false
    }
    if left.family != right.family {
        return false
    }
    return target_abi_same(left.abi, right.abi)
}

# 统一入口：按结构化目标计划解析，不先拼平台字符串再回查原始请求。
micro resolve_target(input: utf8, host_triple: utf8) -> TargetResolution {
    let host: HostBuildFacts = host_build_facts_from_text(host_triple)
    match resolve_target_plan(input, host) {
        case Plan { plan }:
            return Resolved { target: plan.target }
        case MissingHostFacts { requested }:
            return Incompatible { detail: "缺少可信构建机事实，无法解析宿主相关目标" }
        case InvalidHostFacts { text }:
            return Incompatible { detail: "构建机事实不是合法目标: " ++ text }
        case SyntaxError { detail }:
            return SyntaxError { detail: detail }
        case UnknownField { field, value }:
            return UnknownField { field: field, value: value }
        case Incompatible { detail }:
            return Incompatible { detail: detail }
    }
}
