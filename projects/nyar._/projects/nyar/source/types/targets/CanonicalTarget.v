namespace nyar;

using nyar;

structure CanonicalTarget {
    architecture: utf8
    vendor: utf8
    system: utf8
    abi: utf8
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
    return Some(CanonicalTarget {
        architecture: architecture,
        vendor: vendor,
        system: system,
        abi: abi
    })
}
