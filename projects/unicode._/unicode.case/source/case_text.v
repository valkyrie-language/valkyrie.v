namespace unicode.case;

using unicode.case;
using std.text.{Utf8Builder, Utf8Text};

# 文本级大小写映射：Unicode 默认全映射、locale 无关（不做土耳其语 `I→ı`）。
# 顺序：Final_Sigma 上下文 → `SpecialCasing` 1→多 → `UnicodeData` simple → 原样。
# 表外码点保留原值，编码和标量检查由 std.text 负责。

# 追加 1→多记录（`special_find` 返回的记录起点）。
# 下标运算全部用 `usize`：混用 `usize` 与 `u32` 会让 `⁅ ⁆` 与 `+` 的重载解析失败。
private micro push_special(mut output: Utf8Builder, entries: [char], index: usize) {
    let count: u32 = entries⁅index + 1⁆ as u32
    let limit: usize = count as usize
    let mut item: usize = 0
    while item < limit {
        output.append(entries⁅index + 2 + item⁆)
        item = item + 1
    }
}

# Final_Sigma：前后均跳过 Case_Ignorable，前有 Cased 且后无 Cased。
# 左侧状态由主循环维护；右侧只需查看下一个未忽略的码点。
private micro followed_by_cased(value: Utf8Text, start: usize, ignored: [char], cased: [char]) -> bool {
    let mut next: usize = start
    let size: usize = value.byte_length()
    while next < size {
        let code: u32 = value.character_at_byte(next) as u32
        if range_contains(ignored, code) {
            next = next + value.char_width_at(next)
            continue
        }

        return range_contains(cased, code)
    }

    return false
}

micro text_to_lower(value: Utf8Text) -> Utf8Text {
    let special: [char] = unicode_case_lower_special()
    let ignored: [char] = unicode::types::unicode_case_ignorable_ranges()
    let cased: [char] = unicode::types::unicode_cased_ranges()
    let mut preceded_by_cased: bool = false
    let mut output: Utf8Builder = Utf8Builder::new(value.byte_length())
    let size: usize = value.byte_length()
    let mut cursor: usize = 0
    while cursor < size {
        let width: usize = value.char_width_at(cursor)
        let current: char = value.character_at_byte(cursor)
        let code: u32 = current as u32
        if code == 0x03A3 && preceded_by_cased && !followed_by_cased(value, cursor + width, ignored, cased) {
            let final_sigma: char = 'ς'
            output.append(final_sigma)
        }
        else {
            let index: usize = special_find(special, code)
            if index < special.length() {
                push_special(output, special, index)
            }
            else {
                output.append(lower_simple(current))
            }
        }

        if !range_contains(ignored, code) { preceded_by_cased = range_contains(cased, code) }
        cursor = cursor + width
    }

    return output.build()
}

micro text_to_upper(value: Utf8Text) -> Utf8Text {
    let special: [char] = unicode_case_upper_special()
    let mut output: Utf8Builder = Utf8Builder::new(value.byte_length())
    let size: usize = value.byte_length()
    let mut cursor: usize = 0
    while cursor < size {
        let width: usize = value.char_width_at(cursor)
        let current: char = value.character_at_byte(cursor)
        let code: u32 = current as u32
        let index: usize = special_find(special, code)
        if index < special.length() {
            push_special(output, special, index)
        }
        else {
            output.append(upper_simple(current))
        }

        cursor = cursor + width
    }

    return output.build()
}
