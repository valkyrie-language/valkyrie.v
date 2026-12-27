namespace nyar.emitter.native.host.node;

using nyar.emitter.native.host.node;
using std.text.{encode_char_as_utf8};

# Node-API 宿主导出命名：只负责宿主公开名称投影，不解释任何语言声明或类型。

# 宿主导出名命名合同：结构化枚举，替代在公开面逐字比较的合同字符串。
enums NodeHostNameConvention {
    SnakeCase
    CamelCase
}

micro node_host_text_bytes(text: utf8) -> u32 {
    return text.bytes().length() as u32
}

# `two_sum` → `twoSum`；连续单字母段合并为一个词首。
micro node_host_camel_case(name: utf8) -> utf8 {
    let parts: [utf8] = name.split("_")
    let mut out: utf8 = ""
    let mut first_seen: bool = false
    let mut previous_single: bool = false
    let mut index: usize = 0
    while index < parts.length() {
        let segment: utf8 = parts⁅index⁆
        if segment.length() == 0 {
            previous_single = false
            index = index + 1
            continue
        }
        if !first_seen {
            out = out ++ segment
            first_seen = true
            previous_single = false
            index = index + 1
            continue
        }
        let first: utf8 = segment.slice(0, 1)
        let rest: utf8 = segment.slice(1, segment.length() - 1)
        if previous_single && segment.length() == 1 {
            out = out ++ first
        }
        else {
            out = out ++ encode_char_as_utf8(segment⁅0⁆.to_ascii_uppercase()) ++ rest
        }
        previous_single = segment.length() == 1
        index = index + 1
    }
    return out
}

# 宿主公开名投影：SnakeCase 保留源码名，CamelCase 走 camelCase 分段。
micro node_host_public_name(name: utf8, convention: NodeHostNameConvention) -> utf8 {
    match convention {
        case SnakeCase:
            return name
        case CamelCase:
            return node_host_camel_case(name)
    }
}
