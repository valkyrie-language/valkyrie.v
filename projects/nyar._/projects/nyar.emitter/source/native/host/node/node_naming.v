namespace nyar.emitter.native.host.node;

using nyar.emitter.native.host.node;

# Node-API 宿主导出命名：只负责宿主公开名称投影，不解释任何语言声明或类型。

micro node_host_text_bytes(text: utf8) -> u32 {
    return text.bytes().length() as u32
}

# ASCII 首字母大写：与宿主公开名 camelCase 投影保持同一分段规则。
micro node_host_ascii_upper(text: utf8) -> utf8 {
    if text == "a" { return "A" }
    if text == "b" { return "B" }
    if text == "c" { return "C" }
    if text == "d" { return "D" }
    if text == "e" { return "E" }
    if text == "f" { return "F" }
    if text == "g" { return "G" }
    if text == "h" { return "H" }
    if text == "i" { return "I" }
    if text == "j" { return "J" }
    if text == "k" { return "K" }
    if text == "l" { return "L" }
    if text == "m" { return "M" }
    if text == "n" { return "N" }
    if text == "o" { return "O" }
    if text == "p" { return "P" }
    if text == "q" { return "Q" }
    if text == "r" { return "R" }
    if text == "s" { return "S" }
    if text == "t" { return "T" }
    if text == "u" { return "U" }
    if text == "v" { return "V" }
    if text == "w" { return "W" }
    if text == "x" { return "X" }
    if text == "y" { return "Y" }
    if text == "z" { return "Z" }
    return text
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
            out = out ++ node_host_ascii_upper(first) ++ rest
        }
        previous_single = segment.length() == 1
        index = index + 1
    }
    return out
}

# 宿主公开名投影：snake_case 保留源码名，其余走 camelCase。
micro node_host_public_name(name: utf8, case_text: utf8) -> utf8 {
    if case_text == "snake_case" {
        return name
    }
    return node_host_camel_case(name)
}