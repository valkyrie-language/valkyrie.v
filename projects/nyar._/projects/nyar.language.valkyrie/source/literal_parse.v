namespace nyar.language.valkyrie;

using nyar.language.valkyrie;

using std.types.{Result, Fine, Fail};

# 语言字面量语义：目标 lowering 不再解析整数/字符常量。

micro valkyrie_parse_i64_literal(text: utf8) -> Result<i64, utf8> {
    if text.length() == 0 {
        return Fail("整数常量为空")
    }
    let mut index: usize = 0
    let mut negative: bool = false
    if text.slice(0, 1) == "-" {
        negative = true
        index = 1
    }
    if index >= text.length() {
        return Fail("整数常量缺少数字")
    }
    let mut base: i64 = 10
    if index + 2 <= text.length() {
        let prefix: utf8 = text.slice(index, 2)
        if prefix == "0x" || prefix == "0X" {
            base = 16
            index = index + 2
        }
        else if prefix == "0b" || prefix == "0B" {
            base = 2
            index = index + 2
        }
        else if prefix == "0o" || prefix == "0O" {
            base = 8
            index = index + 2
        }
    }
    let mut value: i64 = 0
    let mut digit_count: i64 = 0
    while index < text.length() {
        let digit_text: utf8 = text.slice(index, 1)
        if digit_text == "_" {
            index = index + 1
            continue
        }
        let mut digit: i64 = -1
        if digit_text == "0" { digit = 0 }
        if digit_text == "1" { digit = 1 }
        if digit_text == "2" { digit = 2 }
        if digit_text == "3" { digit = 3 }
        if digit_text == "4" { digit = 4 }
        if digit_text == "5" { digit = 5 }
        if digit_text == "6" { digit = 6 }
        if digit_text == "7" { digit = 7 }
        if digit_text == "8" { digit = 8 }
        if digit_text == "9" { digit = 9 }
        if digit_text == "a" || digit_text == "A" { digit = 10 }
        if digit_text == "b" || digit_text == "B" { digit = 11 }
        if digit_text == "c" || digit_text == "C" { digit = 12 }
        if digit_text == "d" || digit_text == "D" { digit = 13 }
        if digit_text == "e" || digit_text == "E" { digit = 14 }
        if digit_text == "f" || digit_text == "F" { digit = 15 }
        if digit < 0 || digit >= base {
            return Fail("整数常量含非数字字符：" ++ text)
        }
        value = value * base + digit
        digit_count = digit_count + 1
        index = index + 1
    }
    if digit_count == 0 {
        return Fail("整数常量缺少数字")
    }
    if negative {
        value = 0 - value
    }
    return Fine(value)
}

# 解码字符常量的首个 UTF-8 码点；运行时槽位以码点整数承载 `char`。
micro valkyrie_parse_char_literal(text: utf8) -> Result<u64, utf8> {
    let raw: [u8] = text.bytes()
    if raw.length() == 0 {
        return Fail("字符常量为空")
    }
    let b0: u32 = raw⁅0⁆ as u32
    if b0 < 0x80 as u32 {
        return Fine(b0 as u64)
    }
    if (b0 & 0xE0 as u32) == 0xC0 as u32 && raw.length() >= 2 {
        let b1: u32 = raw⁅1⁆ as u32
        return Fine((((b0 & 0x1F as u32) << 6) | (b1 & 0x3F as u32)) as u64)
    }
    if (b0 & 0xF0 as u32) == 0xE0 as u32 && raw.length() >= 3 {
        let b1: u32 = raw⁅1⁆ as u32
        let b2: u32 = raw⁅2⁆ as u32
        return Fine((((b0 & 0x0F as u32) << 12) | ((b1 & 0x3F as u32) << 6) | (b2 & 0x3F as u32)) as u64)
    }
    if (b0 & 0xF8 as u32) == 0xF0 as u32 && raw.length() >= 4 {
        let b1: u32 = raw⁅1⁆ as u32
        let b2: u32 = raw⁅2⁆ as u32
        let b3: u32 = raw⁅3⁆ as u32
        return Fine((((b0 & 0x07 as u32) << 18)
            | ((b1 & 0x3F as u32) << 12)
            | ((b2 & 0x3F as u32) << 6)
            | (b3 & 0x3F as u32)) as u64)
    }
    return Fail("字符常量编码非法：" ++ text)
}

