namespace nyar.language.valkyrie;

using std.text::{Utf8Builder};

# Valkyrie 文本排版服务：不依赖类型检查与 LSP，只做可逆的文本规范化。
# 当前合同：统一换行符为 LF、去除行尾空白、折叠连续空行、文件末尾保留单个换行。
# 不改变字符串/注释内部内容，不重排 token，保证幂等。

micro valkyrie_trim_trailing_whitespace(line: utf8) -> utf8 {
    let mut stop: usize = line.length()
    let mut running: bool = true
    while running && stop > 0 {
        let ch: utf8 = line.slice(stop - 1, 1)
        if ch == " " || ch == "\t" || ch == "\r" {
            stop = stop - 1
        }
        else {
            running = false
        }
    }
    if stop == line.length() {
        return line
    }
    return line.slice(0, stop)
}

micro valkyrie_format_source(source: utf8) -> utf8 {
    let normalized: utf8 = source.replace("\r\n", "\n").replace("\r", "\n")
    let lines: [utf8] = normalized.split("\n")
    let mut builder: Utf8Builder = Utf8Builder::new(normalized.length() + 1)
    let nl: char = '\n'
    let mut pending_blank: bool = false
    let mut wrote_any: bool = false
    let mut index: usize = 0
    while index < lines.length() {
        let trimmed: utf8 = valkyrie_trim_trailing_whitespace(lines⁅index⁆)
        if trimmed.length() == 0 {
            if wrote_any {
                pending_blank = true
            }
        }
        else {
            if pending_blank {
                builder.append(nl)
                pending_blank = false
            }
            builder.append(trimmed)
            builder.append(nl)
            wrote_any = true
        }
        index = index + 1
    }
    if !wrote_any {
        return ""
    }
    return builder.build()
}
