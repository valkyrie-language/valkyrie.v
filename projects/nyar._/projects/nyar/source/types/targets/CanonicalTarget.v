namespace nyar;

using nyar;

using std.collection.{ArrayList};
using std.types::{Option, Some, None};

# 目标解析唯一入口（01 §2.4）。合法性按规则求得，字段身份、目标族规则与简写别名
# 以数据形式由所属提供方注册（TargetFieldProvider），核心解析器只做结构化组合判断，
# 禁止枚举完整目标串或预生成字段组合：
# 第一层语法（简写或三/四段，各段非空，五段以上即语法错误）；
# 第二层字段身份（架构/供应方/系统/ABI 各自独立注册表）与目标族规则（字段间关系，
# 区分 ABI 必填、有唯一默认、族无 ABI 三种情形）；
# 第三层工具链能力与第四层交付描述不在本文件——合法目标不因缺少 emitter 或 SDK 改变身份。
# 新增符合既有规则的字段组合只需提供方注册条目，无需改动本文件。
# 失败结果只携带结构化诊断枚举与字段值，不含自然语言文案；文案由消费方 locale 渲染（01 §6.1.2）。

# 目标族：native、wasm、wasi、jvm、clr、ovm、gnosis、spirv。
enums TargetFamily {
    Native
    Wasm
    Wasi
    Jvm
    Clr
    Ovm
    Gnosis
    Spirv
}

structure CanonicalTarget {
    architecture: utf8
    vendor: utf8
    system: utf8
    # 显式 ABI 或族默认值；该族无 ABI 时为 None。
    abi: Option<utf8>
    family: TargetFamily
}

# ── 字段身份提供方与注册表（01 §2.4：扩展由所属提供方声明）──────────

# 系统级族改写：同一架构按系统分裂到不同族（wasm32 的 wasi 系走 wasi 族）。
structure TargetSystemFamily {
    system: utf8
    family: TargetFamily
}

# 架构身份：名称、所属族与系统级改写。新增处理器架构注册 family=Native 的条目即可；
# 执行模型标识（jvm/clr/ovm/gnosis/spirv）声明各自的族，天然不冒充原生平台。
structure TargetArchitecture {
    name: utf8
    family: TargetFamily
    system_families: [TargetSystemFamily]
}

# ABI 在单个族内的系统约束；systems 为空表示该族内不额外约束系统。
structure TargetAbiFamilyRule {
    family: TargetFamily
    systems: [utf8]
}

# ABI 身份：名称 + 各接受族的规则。族不接受该 ABI 时按组合冲突拒绝。
structure TargetAbi {
    name: utf8
    rules: [TargetAbiFamilyRule]
}

# 作者面简写：host_based 展开取宿主三元组；host_contract 为该简写隐含的宿主合同
# （如 node → node-api），平台字段与宿主合同各自独立，不得互相推导（01 §2.4）。
structure TargetAlias {
    name: utf8
    host_based: bool
    expansion: utf8
    host_contract: utf8
}

structure TargetFieldProvider {
    architectures: [TargetArchitecture]
    vendors: [utf8]
    systems: [utf8]
    abis: [TargetAbi]
    aliases: [TargetAlias]
}

structure TargetRegistry {
    providers: [TargetFieldProvider]
}

# 解析结果分类（01 §2.4 第 3 条：区分语法错误、未知字段、字段组合冲突）。
# 失败只携带稳定诊断枚举与字段值，不含自然语言文案。
unite TargetResolution {
    [constructor]
    Resolved { target: CanonicalTarget }
    [constructor]
    SyntaxError { issue: TargetSyntaxIssue }
    [constructor]
    UnknownField { field: utf8, value: utf8 }
    [constructor]
    Incompatible { conflict: TargetConflict, value: utf8 }
}

enums TargetSyntaxIssue {
    EmptyInput
    SegmentCount
    EmptySegment
    EmptyAbi
}

enums TargetConflict {
    AbiIncompatible
    AbiRequired
}

micro target_default_registry() -> TargetRegistry {
    return TargetRegistry { providers: [target_builtin_provider()] }
}

micro target_registry_with(registry: TargetRegistry, provider: TargetFieldProvider) -> TargetRegistry {
    let mut providers: ArrayList<TargetFieldProvider> = ArrayList::new(registry.providers.length() + 1)
    let mut index: usize = 0
    while index < registry.providers.length() {
        providers.push(registry.providers⁅index⁆)
        index = index + 1
    }
    providers.push(provider)
    return TargetRegistry { providers: providers.to_array() }
}

# 内置提供方：规范文档 target-triples 已发布的字段身份与族规则。
# JS 装载环境不占用系统字段：wechat/deno/bun 以供应方身份注册，node 以宿主合同表达；
# browser 是已发布清单使用的规范（specification）值，其清退随 Wasm 宿主配置改造批次裁定。
micro target_builtin_provider() -> TargetFieldProvider {
    return TargetFieldProvider {
        architectures: [
            TargetArchitecture { name: "x86_64", family: TargetFamily.Native, system_families: [] },
            TargetArchitecture { name: "aarch64", family: TargetFamily.Native, system_families: [] },
            TargetArchitecture { name: "wasm32", family: TargetFamily.Wasm, system_families: [
                TargetSystemFamily { system: "wasi", family: TargetFamily.Wasi },
                TargetSystemFamily { system: "wasip3", family: TargetFamily.Wasi }
            ] },
            TargetArchitecture { name: "wasm64", family: TargetFamily.Wasm, system_families: [
                TargetSystemFamily { system: "wasi", family: TargetFamily.Wasi },
                TargetSystemFamily { system: "wasip3", family: TargetFamily.Wasi }
            ] },
            TargetArchitecture { name: "jvm", family: TargetFamily.Jvm, system_families: [] },
            TargetArchitecture { name: "clr", family: TargetFamily.Clr, system_families: [] },
            TargetArchitecture { name: "ovm", family: TargetFamily.Ovm, system_families: [] },
            TargetArchitecture { name: "gnosis", family: TargetFamily.Gnosis, system_families: [] },
            TargetArchitecture { name: "spirv", family: TargetFamily.Spirv, system_families: [] }
        ],
        vendors: ["pc", "unknown", "apple", "microsoft", "openjdk", "unity", "mono", "graalvm", "android", "wechat", "deno", "bun"],
        systems: ["windows", "linux", "darwin", "unknown", "wasi", "wasip3", "android", "ios", "native", "browser", "vulkan"],
        abis: [
            TargetAbi { name: "msvc", rules: [TargetAbiFamilyRule { family: TargetFamily.Native, systems: ["windows"] }] },
            TargetAbi { name: "gnu", rules: [TargetAbiFamilyRule { family: TargetFamily.Native, systems: ["linux", "windows"] }] },
            TargetAbi { name: "musl", rules: [TargetAbiFamilyRule { family: TargetFamily.Native, systems: ["linux"] }] },
            TargetAbi { name: "wasm", rules: [TargetAbiFamilyRule { family: TargetFamily.Wasm, systems: [] }] },
            TargetAbi { name: "wasip3", rules: [TargetAbiFamilyRule { family: TargetFamily.Wasi, systems: [] }] },
            TargetAbi { name: "managed", rules: [
                TargetAbiFamilyRule { family: TargetFamily.Jvm, systems: [] },
                TargetAbiFamilyRule { family: TargetFamily.Clr, systems: [] },
                TargetAbiFamilyRule { family: TargetFamily.Ovm, systems: [] }
            ] },
            TargetAbi { name: "dex", rules: [TargetAbiFamilyRule { family: TargetFamily.Jvm, systems: [] }] },
            TargetAbi { name: "native", rules: [TargetAbiFamilyRule { family: TargetFamily.Jvm, systems: [] }] },
            TargetAbi { name: "nativeaot", rules: [TargetAbiFamilyRule { family: TargetFamily.Clr, systems: [] }] },
            TargetAbi { name: "il2cpp", rules: [TargetAbiFamilyRule { family: TargetFamily.Clr, systems: [] }] }
        ],
        aliases: [
            TargetAlias { name: "native", host_based: true, expansion: "", host_contract: "" },
            TargetAlias { name: "node", host_based: true, expansion: "", host_contract: "node-api" },
            TargetAlias { name: "wasm", host_based: false, expansion: "wasm32-unknown-unknown-wasm", host_contract: "" },
            TargetAlias { name: "wasi", host_based: false, expansion: "wasm32-unknown-wasi-wasip3", host_contract: "" },
            # wasip3 简写取系统显式形态：wasi 适配器按 specification 区分 wasi/wasip3 两个交付变体。
            TargetAlias { name: "wasip3", host_based: false, expansion: "wasm32-unknown-wasip3-wasip3", host_contract: "" },
            TargetAlias { name: "browser", host_based: false, expansion: "wasm32-unknown-browser-wasm", host_contract: "" },
            TargetAlias { name: "wechat", host_based: false, expansion: "wasm32-wechat-unknown-wasm", host_contract: "" },
            TargetAlias { name: "deno", host_based: false, expansion: "wasm32-deno-unknown-wasm", host_contract: "" },
            TargetAlias { name: "bun", host_based: false, expansion: "wasm32-bun-unknown-wasm", host_contract: "" },
            TargetAlias { name: "jvm", host_based: false, expansion: "jvm-openjdk-unknown-managed", host_contract: "" },
            TargetAlias { name: "clr", host_based: false, expansion: "clr-microsoft-unknown-managed", host_contract: "" },
            TargetAlias { name: "ovm", host_based: false, expansion: "ovm-unknown-unknown", host_contract: "" },
            TargetAlias { name: "gnosis", host_based: false, expansion: "gnosis-unknown-native", host_contract: "" }
        ]
    }
}

# ── 注册表查询（按提供方聚合，不依赖注册顺序解释字段）──────────────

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

micro target_lookup_architecture(registry: TargetRegistry, name: utf8) -> Option<TargetArchitecture> {
    let mut pi: usize = 0
    while pi < registry.providers.length() {
        let provider: TargetFieldProvider = registry.providers⁅pi⁆
        let mut ai: usize = 0
        while ai < provider.architectures.length() {
            if provider.architectures⁅ai⁆.name == name {
                return Some(provider.architectures⁅ai⁆)
            }
            ai = ai + 1
        }
        pi = pi + 1
    }
    return None
}

micro target_lookup_abi(registry: TargetRegistry, name: utf8) -> Option<TargetAbi> {
    let mut pi: usize = 0
    while pi < registry.providers.length() {
        let provider: TargetFieldProvider = registry.providers⁅pi⁆
        let mut ai: usize = 0
        while ai < provider.abis.length() {
            if provider.abis⁅ai⁆.name == name {
                return Some(provider.abis⁅ai⁆)
            }
            ai = ai + 1
        }
        pi = pi + 1
    }
    return None
}

micro target_alias_entry(registry: TargetRegistry, name: utf8) -> Option<TargetAlias> {
    let mut pi: usize = 0
    while pi < registry.providers.length() {
        let provider: TargetFieldProvider = registry.providers⁅pi⁆
        let mut ai: usize = 0
        while ai < provider.aliases.length() {
            if provider.aliases⁅ai⁆.name == name {
                return Some(provider.aliases⁅ai⁆)
            }
            ai = ai + 1
        }
        pi = pi + 1
    }
    return None
}

micro target_vendor_known(registry: TargetRegistry, value: utf8) -> bool {
    let mut pi: usize = 0
    while pi < registry.providers.length() {
        if target_known(registry.providers⁅pi⁆.vendors, value) {
            return true
        }
        pi = pi + 1
    }
    return false
}

micro target_system_known(registry: TargetRegistry, value: utf8) -> bool {
    let mut pi: usize = 0
    while pi < registry.providers.length() {
        if target_known(registry.providers⁅pi⁆.systems, value) {
            return true
        }
        pi = pi + 1
    }
    return false
}

# ── 目标族规则：字段间关系，不做笛卡尔积穷举 ────────────────────

micro target_family_for(architecture: TargetArchitecture, system: utf8) -> TargetFamily {
    let mut index: usize = 0
    while index < architecture.system_families.length() {
        let rule: TargetSystemFamily = architecture.system_families⁅index⁆
        if rule.system == system {
            return rule.family
        }
        index = index + 1
    }
    return architecture.family
}

# ABI 与族/系统的兼容性由提供方登记的规则声明（字段级约束，非组合表）。
micro target_abi_allowed(rule: TargetAbi, family: TargetFamily, system: utf8) -> bool {
    let mut index: usize = 0
    while index < rule.rules.length() {
        let entry: TargetAbiFamilyRule = rule.rules⁅index⁆
        if entry.family == family {
            if entry.systems.length() == 0 || target_known(entry.systems, system) {
                return true
            }
        }
        index = index + 1
    }
    return false
}

# 族默认 ABI：Some(值) 表示三段省略 ABI 时的唯一默认；None 表示不可省略或族无 ABI。
micro target_family_default_abi(family: TargetFamily) -> Option<utf8> {
    match family {
        case Wasm:
            return Some("wasm")
        case Wasi:
            # Preview 3 合同：wasi 族只接受 wasip3，不降级到 Preview 1/2（01 §2.4）。
            return Some("wasip3")
        case Jvm:
            return Some("managed")
        case Clr:
            return Some("managed")
        else:
            return None
    }
}

# 该族是否允许完全无 ABI（ovm-unknown-unknown、gnosis-unknown-native、spirv-unknown-vulkan 形态）。
micro target_family_allows_missing_abi(family: TargetFamily) -> bool {
    match family {
        case Ovm:
            return true
        case Gnosis:
            return true
        case Spirv:
            return true
        else:
            return false
    }
}

micro target_family_text(family: TargetFamily) -> utf8 {
    match family {
        case Native:
            return "native"
        case Wasm:
            return "wasm"
        case Wasi:
            return "wasi"
        case Jvm:
            return "jvm"
        case Clr:
            return "clr"
        case Ovm:
            return "ovm"
        case Gnosis:
            return "gnosis"
        case Spirv:
            return "spirv"
    }
}

micro target_resolve_fields(registry: TargetRegistry, architecture: utf8, vendor: utf8, system: utf8, abi: Option<utf8>) -> TargetResolution {
    let arch_hit: Option<TargetArchitecture> = target_lookup_architecture(registry, architecture)
    if arch_hit.is_none() {
        return UnknownField { field: "architecture", value: architecture }
    }
    if !target_vendor_known(registry, vendor) {
        return UnknownField { field: "vendor", value: vendor }
    }
    if !target_system_known(registry, system) {
        return UnknownField { field: "system", value: system }
    }
    let family: TargetFamily = target_family_for(arch_hit.unwrap(), system)
    match abi {
        case Some(value):
            let abi_hit: Option<TargetAbi> = target_lookup_abi(registry, value)
            if abi_hit.is_none() {
                return UnknownField { field: "abi", value: value }
            }
            if !target_abi_allowed(abi_hit.unwrap(), family, system) {
                return Incompatible { conflict: TargetConflict.AbiIncompatible, value: value }
            }
            return Resolved { target: CanonicalTarget {
                architecture: architecture,
                vendor: vendor,
                system: system,
                abi: Some(value),
                family: family
            } }
        case None:
            let default_abi: Option<utf8> = target_family_default_abi(family)
            match default_abi {
                case Some(value):
                    return Resolved { target: CanonicalTarget {
                        architecture: architecture,
                        vendor: vendor,
                        system: system,
                        abi: Some(value),
                        family: family
                    } }
                case None:
                    if !target_family_allows_missing_abi(family) {
                        return Incompatible { conflict: TargetConflict.AbiRequired, value: target_family_text(family) }
                    }
                    return Resolved { target: CanonicalTarget {
                        architecture: architecture,
                        vendor: vendor,
                        system: system,
                        abi: None,
                        family: family
                    } }
            }
    }
}

# 第二层入口：分段 → 字段身份 → 族规则。
micro parse_target_resolution_with(registry: TargetRegistry, triple: utf8) -> TargetResolution {
    let parts: [utf8] = triple.split("-")
    let count: usize = parts.length()
    if count != 3 && count != 4 {
        return SyntaxError { issue: TargetSyntaxIssue.SegmentCount }
    }
    let architecture: utf8 = parts⁅0⁆
    let vendor: utf8 = parts⁅1⁆
    let system: utf8 = parts⁅2⁆
    if architecture.is_empty() || vendor.is_empty() || system.is_empty() {
        return SyntaxError { issue: TargetSyntaxIssue.EmptySegment }
    }
    let mut abi: Option<utf8> = None
    if count == 4 {
        if parts⁅3⁆.is_empty() {
            return SyntaxError { issue: TargetSyntaxIssue.EmptyAbi }
        }
        abi = Some(parts⁅3⁆)
    }
    return target_resolve_fields(registry, architecture, vendor, system, abi)
}

micro parse_target_resolution(triple: utf8) -> TargetResolution {
    return parse_target_resolution_with(target_default_registry(), triple)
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

# 作者面简写展开：注册接口，展开为规范输入串后仍走同一规则解析。
# host_based 简写（native、node）依赖宿主平台，由调用方传入宿主三元组。
micro target_alias_expansion(registry: TargetRegistry, value: utf8, host_triple: utf8) -> utf8 {
    let hit: Option<TargetAlias> = target_alias_entry(registry, value)
    match hit {
        case Some(entry):
            if entry.host_based {
                return host_triple
            }
            return entry.expansion
        else:
            return ""
    }
}

# 简写隐含的宿主合同（如 node → node-api）；无隐含返回空串。
micro target_alias_host_contract(registry: TargetRegistry, value: utf8) -> utf8 {
    let hit: Option<TargetAlias> = target_alias_entry(registry, value)
    match hit {
        case Some(entry):
            return entry.host_contract
        else:
            return ""
    }
}

micro target_alias_host(input: utf8) -> utf8 {
    return target_alias_host_contract(target_default_registry(), input.trim().to_lower())
}

# 统一入口：简写展开一次 + 规则解析一次；`node` 的平台来自宿主三元组。
micro resolve_target_with(registry: TargetRegistry, input: utf8, host_triple: utf8) -> TargetResolution {
    let value: utf8 = input.trim().to_lower()
    if value.length() == 0 {
        return SyntaxError { issue: TargetSyntaxIssue.EmptyInput }
    }
    let alias: utf8 = target_alias_expansion(registry, value, host_triple)
    let canonical_input: utf8 = if alias.length() > 0 { alias } else { value }
    return parse_target_resolution_with(registry, canonical_input)
}

micro resolve_target(input: utf8, host_triple: utf8) -> TargetResolution {
    return resolve_target_with(target_default_registry(), input, host_triple)
}
