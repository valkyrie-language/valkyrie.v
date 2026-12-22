namespace nyar;

using nyar;

# 目标解析唯一入口（01 §2.4）：仅接受注册简写展开后的规范三/四元组。
# 各段非空、字段与组合均在注册表内；禁止截断、回退、按子串猜测或内部合成伪目标。
# 宿主合同（如 node-api）是独立字段，绝不参与目标串拼接。

structure CanonicalTarget {
    architecture: utf8
    vendor: utf8
    system: utf8
    abi: utf8
    # 目标族：native、wasm、wasi、jvm、clr、ovm、gnosis。
    family: utf8
}

# 注册表：规范目标串。`target_registry_defaults` 标记该条目是否接受省略 ABI 的三段形态
# （01 §2.4：省略 ABI 只取确有定义的默认值）。
micro target_registry_triples() -> [utf8] {
    return [
        "x86_64-pc-windows-msvc",
        "x86_64-unknown-linux-gnu",
        "wasm32-unknown-unknown-wasm",
        "wasm32-unknown-browser-wasm",
        "wasm32-wechat-unknown-wasm",
        "wasm32-deno-unknown-wasm",
        "wasm32-bun-unknown-wasm",
        "wasm32-unknown-wasi-wasip3",
        "jvm-openjdk-unknown-managed",
        "jvm-android-android-dex",
        "jvm-graalvm-linux-native",
        "jvm-graalvm-windows-native",
        "clr-microsoft-unknown-managed",
        "clr-microsoft-windows-nativeaot",
        "clr-microsoft-linux-nativeaot",
        "clr-unity-windows-managed",
        "clr-unity-windows-il2cpp",
        "gnosis-unknown-native",
        "spirv-unknown-vulkan",
        "ovm-unknown-unknown",
        "ovm-unknown-unknown-managed"
    ]
}

micro target_registry_families() -> [utf8] {
    return [
        "native",
        "native",
        "wasm",
        "wasm",
        "wasm",
        "wasm",
        "wasm",
        "wasi",
        "jvm",
        "jvm",
        "jvm",
        "jvm",
        "clr",
        "clr",
        "clr",
        "clr",
        "clr",
        "gnosis",
        "spirv",
        "ovm",
        "ovm"
    ]
}

# 三段省略形态的默认 ABI（"none" 表示不接收三段输入）。
micro target_registry_default_abis() -> [utf8] {
    return [
        "none",
        "none",
        "none",
        "none",
        "none",
        "none",
        "none",
        "none",
        "managed",
        "none",
        "none",
        "none",
        "managed",
        "none",
        "none",
        "none",
        "none",
        "none",
        "none",
        "none",
        "none"
    ]
}

micro parse_target(triple: utf8) -> Option<CanonicalTarget> {
    let parts: [utf8] = triple.split("-")
    let count: usize = parts.length()
    if count != 3 && count != 4 {
        return None
    }
    let architecture: utf8 = parts⁅0⁆
    let vendor: utf8 = parts⁅1⁆
    let system: utf8 = parts⁅2⁆
    if architecture.is_empty() || vendor.is_empty() || system.is_empty() {
        return None
    }
    let mut abi: utf8 = ""
    if count == 4 {
        abi = parts⁅3⁆
        if abi.is_empty() {
            return None
        }
    }
    # 组合验证：与注册表逐项比对；三段输入仅在该条目确有默认 ABI 时成立。
    let triples: [utf8] = target_registry_triples()
    let families: [utf8] = target_registry_families()
    let defaults: [utf8] = target_registry_default_abis()
    let mut index: usize = 0
    while index < triples.length() {
        let registered: [utf8] = triples⁅index⁆.split("-")
        if registered.length() == count + 1 && count == 3 && defaults⁅index⁆ != "none"
            && registered⁅0⁆ == architecture && registered⁅1⁆ == vendor && registered⁅2⁆ == system {
            return Some(CanonicalTarget {
                architecture: architecture,
                vendor: vendor,
                system: system,
                abi: defaults⁅index⁆,
                family: families⁅index⁆
            })
        }
        if registered.length() == count
            && registered⁅0⁆ == architecture
            && registered⁅1⁆ == vendor
            && registered⁅2⁆ == system
            && (count == 3 || registered⁅3⁆ == abi) {
            return Some(CanonicalTarget {
                architecture: architecture,
                vendor: vendor,
                system: system,
                abi: abi,
                family: families⁅index⁆
            })
        }
        index = index + 1
    }
    return None
}
