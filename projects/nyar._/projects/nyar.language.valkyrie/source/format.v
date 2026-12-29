namespace nyar.language.valkyrie;

using nyar.language.valkyrie;

using std.collection::{ArrayList};
using std.data.text.valkyrie;
using std.text::{Utf8Builder, char, utf8};

# Valkyrie 文本排版服务：不依赖类型检查与 LSP，只做可逆的文本规范化。
# 当前合同：统一换行符为 LF、去除行尾空白、折叠连续空行、文件末尾保留单个换行。
# 字符串/引号捕获内部内容（含实际 LF、CR、CRLF 与尾随空白）按原文保留，
# 其中的空白与换行不参与折叠或修剪；行列定位与文本值保持独立。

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

class ValkyrieFormatter {
    out: Utf8Builder
    line: ArrayList<char>
    protected_length: usize
    pending_blank: bool
    wrote_any: bool
}

imply ValkyrieFormatter {
    micro new(capacity: usize) -> Self {
        return ValkyrieFormatter {
            out: Utf8Builder::new(capacity),
            line: ArrayList::new(32),
            protected_length: 0,
            pending_blank: false,
            wrote_any: false
        }
    }

    micro append_outside(mut self, ch: char) -> unit {
        self.line.push(ch)
    }

    micro append_protected(mut self, ch: char) -> unit {
        self.line.push(ch)
        self.protected_length = self.line.length()
    }

    micro flush_line(mut self, protected_newline: bool) -> unit {
        let count: usize = self.line.length()
        let mut end: usize = count
        while end > self.protected_length {
            let ch: char = self.line⁅end - 1 as usize⁆
            if ch == ' ' || ch == '\t' || ch == '\r' {
                end = end - 1 as usize
            }
            else {
                break
            }
        }
        if end > 0 as usize {
            if self.pending_blank {
                self.out.append('\n')
                self.pending_blank = false
            }
            let mut index: usize = 0 as usize
            while index < end {
                self.out.append(self.line⁅index⁆)
                index = index + 1 as usize
            }
            self.out.append('\n')
            self.wrote_any = true
        }
        else if protected_newline {
            self.out.append('\n')
            self.wrote_any = true
            self.pending_blank = false
        }
        else if self.wrote_any {
            self.pending_blank = true
        }
        self.line = ArrayList::new(32)
        self.protected_length = 0
    }

    micro append_quote_capture(mut self, chars: [char], start: usize, stop: usize) -> unit {
        let mut index: usize = start
        while index < stop {
            let ch: char = chars⁅index⁆
            if ch == '\n' {
                self.flush_line(true)
            }
            else {
                self.append_protected(ch)
            }
            index = index + 1
        }
    }
}

micro valkyrie_format_source(source: utf8) -> utf8 {
    let chars: [char] = valkyrie_source_chars(source)
    let length: usize = chars.length()
    let mut formatter: ValkyrieFormatter = ValkyrieFormatter::new(length + 1 as usize)
    let mut index: usize = 0
    while index < length {
        let ch: char = chars⁅index⁆
        if ch == '#' || ch == '⍝' {
            while index < length && chars⁅index⁆ != '\n' {
                if chars⁅index⁆ == '\r' {
                    if (index + 1 as usize) < length && chars⁅index + 1 as usize⁆ == '\n' {
                        index = index + 2 as usize
                        formatter.flush_line(false)
                        break
                    }
                    formatter.flush_line(false)
                    index = index + 1 as usize
                    continue
                }
                formatter.append_outside(chars⁅index⁆)
                index = index + 1 as usize
            }
            if index < length && chars⁅index⁆ == '\n' {
                formatter.flush_line(false)
                index = index + 1 as usize
            }
            continue
        }
        if ch == '<' && (index + 1 as usize) < length && chars⁅index + 1 as usize⁆ == '#' {
            let mut depth: i32 = 1
            formatter.append_outside(ch)
            formatter.append_outside(chars⁅index + 1 as usize⁆)
            index = index + 2 as usize
            while index < length && depth > 0 {
                let current: char = chars⁅index⁆
                if current == '<' && (index + 1 as usize) < length && chars⁅index + 1 as usize⁆ == '#' {
                    depth = depth + 1
                }
                else if current == '#' && (index + 1 as usize) < length && chars⁅index + 1 as usize⁆ == '>' {
                    depth = depth - 1
                }
                if current == '\n' {
                    formatter.flush_line(false)
                }
                else if current == '\r' {
                    if (index + 1 as usize) < length && chars⁅index + 1 as usize⁆ == '\n' {
                        formatter.flush_line(false)
                        index = index + 1 as usize
                    }
                    else {
                        formatter.flush_line(false)
                    }
                }
                else {
                    formatter.append_outside(current)
                }
                index = index + 1 as usize
            }
            continue
        }
        # 标识符紧邻引号是前缀捕获（`r`、`b` 等），与定界串一起按原文保留。
        let mut quote_index: i32 = -1
        if ch == '"' || ch == '\u0027' {
            quote_index = index as i32
        }
        else if (ch >= 'a' && ch <= 'z') || (ch >= 'A' && ch <= 'Z') || ch == '_' {
            let mut cursor: usize = index + 1 as usize
            while cursor < length {
                let part: char = chars⁅cursor⁆
                if (part >= 'a' && part <= 'z') || (part >= 'A' && part <= 'Z') || (part >= '0' && part <= '9') || part == '_' {
                    cursor = cursor + 1 as usize
                }
                else {
                    break
                }
            }
            if cursor < length && (chars⁅cursor⁆ == '"' || chars⁅cursor⁆ == '\u0027') {
                quote_index = cursor as i32
            }
        }
        if quote_index >= 0 {
            let capture_end: usize = valkyrie_skip_quote_capture(chars, quote_index as usize, length)
            if capture_end <= quote_index as usize {
                # 未闭合捕获：按普通字符处理，保留输入。
                formatter.append_outside(ch)
                index = index + 1 as usize
                continue
            }
            formatter.append_quote_capture(chars, index, capture_end)
            index = capture_end
            continue
        }
        if ch == '\r' {
            if (index + 1 as usize) < length && chars⁅index + 1 as usize⁆ == '\n' {
                formatter.flush_line(false)
                index = index + 2 as usize
                continue
            }
            formatter.flush_line(false)
            index = index + 1 as usize
            continue
        }
        if ch == '\n' {
            formatter.flush_line(false)
            index = index + 1 as usize
            continue
        }
        formatter.append_outside(ch)
        index = index + 1 as usize
    }
    formatter.flush_line(false)
    if !formatter.wrote_any {
        return ""
    }
    return formatter.out.build()
}
