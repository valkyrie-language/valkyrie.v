namespace nyar.language.valkyrie;

using std.text.{Utf8Builder};

micro valkyrie_source_has_arch_directive(source: utf8) -> bool {
    let bytes: [u8] = source.bytes()
    let length: usize = bytes.length()
    let mut position: usize = 0
    while position < length {
        let line_start: usize = position
        while position < length && bytes⁅position⁆ != 10 {
            position = position + 1
        }
        let mut trimmed_start: usize = line_start
        while trimmed_start < position && (bytes⁅trimmed_start⁆ == 32 || bytes⁅trimmed_start⁆ == 9 || bytes⁅trimmed_start⁆ == 13) {
            trimmed_start = trimmed_start + 1
        }
        let mut trimmed_end: usize = position
        while trimmed_end > trimmed_start && (bytes⁅trimmed_end - 1⁆ == 32 || bytes⁅trimmed_end - 1⁆ == 9 || bytes⁅trimmed_end - 1⁆ == 13) {
            trimmed_end = trimmed_end - 1
        }
        if trimmed_end - trimmed_start >= 4
            && bytes⁅trimmed_start⁆ == 60
            && bytes⁅trimmed_start + 1⁆ == 37
            && bytes⁅trimmed_end - 2⁆ == 37
            && bytes⁅trimmed_end - 1⁆ == 62 {
            return true
        }
        if position < length {
            position = position + 1
        }
    }
    return false
}

micro valkyrie_expand_arch_template(source: utf8, arch: utf8) -> utf8 {
    if !source.contains("<%") {
        return source
    }
    let mut builder: Utf8Builder = Utf8Builder::new(source.length() + 16)
    let mut in_match: bool = false
    let mut active: bool = false
    let mut matched: bool = false
    let lines: [utf8] = source.split("\n")
    let mut line_index: usize = 0
    while line_index < lines.length() {
        let line: utf8 = lines⁅line_index⁆
        let trimmed: utf8 = line.trim()
        let mut directive: bool = false
        if trimmed.length() >= 4 && trimmed.starts_with("<%") && trimmed.ends_with("%>") {
            let body: utf8 = trimmed.slice(2, trimmed.length() - 4).trim()
            directive = body == "match arch" || (in_match && (body.starts_with("case ") || body == "else" || body == "end match"))
            if body == "match arch" {
                in_match = true
                active = false
                matched = false
            }
            else if body.starts_with("case ") {
                let target: utf8 = body.slice(5, body.length() - 5).trim()
                let want: utf8 = "\u0022" ++ arch ++ "\u0022"
                if in_match && !matched && target == want {
                    active = true
                    matched = true
                }
                else {
                    active = false
                }
            }
            else if body == "else" {
                if in_match && !matched {
                    active = true
                    matched = true
                }
                else {
                    active = false
                }
            }
            else if body == "end match" {
                in_match = false
                active = false
                matched = false
            }
        }
        if !directive && (!in_match || active) {
            builder.append(line)
        }
        else {
            let mut remaining: usize = line.length()
            while remaining > 0 {
                builder.append(' ' as char)
                remaining = remaining - 1
            }
        }
        if line_index + 1 < lines.length() {
            builder.append('\n' as char)
        }
        line_index = line_index + 1
    }
    return builder.build()
}
