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

# 作者面简写：有限的注册接口，展开为规范输入串后仍走同一规则解析。
# `node` 与 `native` 依赖宿主平台，由调用方传入宿主三元组。
micro target_alias_expansion(value: utf8, host_triple: utf8) -> utf8 {
    if value == "native" || value == "node" {
        return host_triple
    }
    if value == "wasm" {
        return "wasm32-unknown-unknown-wasm"
    }
    if value == "wasi" {
        return "wasm32-unknown-wasi-wasip3"
    }
    if value == "browser" {
        return "wasm32-unknown-browser-wasm"
    }
    if value == "wechat" {
        return "wasm32-wechat-unknown-wasm"
    }
    if value == "deno" {
        return "wasm32-deno-unknown-wasm"
    }
    if value == "bun" {
        return "wasm32-bun-unknown-wasm"
    }
    if value == "jvm" {
        return "jvm-openjdk-unknown-managed"
    }
    if value == "clr" {
        return "clr-microsoft-unknown-managed"
    }
    if value == "ovm" {
        return "ovm-unknown-unknown"
    }
    if value == "gnosis" {
        return "gnosis-unknown-native"
    }
    return ""
}

# 统一入口：简写展开一次 + 规则解析一次；`node` 的平台来自宿主三元组。
micro resolve_target(input: utf8, host_triple: utf8) -> TargetResolution {
    let value: utf8 = input.trim().to_lower()
    if value.length() == 0 {
        return SyntaxError { detail: "目标为空" }
    }
    let alias: utf8 = target_alias_expansion(value, host_triple)
    let canonical_input: utf8 = if alias.length() > 0 { alias } else { value }
    return parse_target_resolution(canonical_input)
}
