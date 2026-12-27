using unicode.case::{text_to_lower, text_to_upper};

[test]
micro `test utf16 case via scalar text`() {
    let value: utf16 = "hello"
    let upper: utf16 = text_to_upper(value.to_utf8().unwrap()).to_utf16()
    if !upper.equals("HELLO") {
        panic("utf16 to_upper test failed")
    }

    let lower: utf16 = text_to_lower(upper.to_utf8().unwrap()).to_utf16()
    if !lower.equals("hello") {
        panic("utf16 to_lower test failed")
    }
}

# 版本化表覆盖 BMP，非 BMP 码点原样保留。

[test]
micro `test case context across combining marks and supplementary scalars`() {
    if !text_to_lower("ΆΣ́😀ΑΣ́Α").equals("άς́😀ασ́α") {
        panic("final sigma must skip combining marks and stop at emoji")
    }
    if !text_to_upper("ß😀ﬃ").equals("SS😀FFI") {
        panic("case expansion must preserve adjacent supplementary scalars")
    }
}

[test]
micro `test utf8 case ascii`() {
    # "HeLLo123" → "hello123"
    let text: utf8 = "HeLLo123"

    if !text_to_lower(text).equals("hello123") {
        panic("utf8 to_lower ascii failed")
    }

    if text_to_lower(text).byte_length() != 8 {
        panic("utf8 to_lower ascii byte length failed")
    }

    let lower: utf8 = "hello"
    if !text_to_upper(lower).equals("HELLO") {
        panic("utf8 to_upper ascii failed")
    }
}

[test]
micro `test utf8 case all uppercase to lowercase`() {
    # "ÄÖÜ"（C3 84 / C3 96 / C3 9C）→ "äöü"（C3 A4 / C3 B6 / C3 BC）。
    let text: utf8 = "ÄÖÜ"

    if !text_to_lower(text).equals("äöü") {
        panic("utf8 to_lower uppercase pairs failed")
    }

    if text_to_lower(text).length() != 3 {
        panic("utf8 to_lower uppercase pairs count failed")
    }
}

[test]
micro `test utf8 case empty string`() {
    let empty: utf8 = ""

    if text_to_lower(empty).byte_length() != 0 {
        panic("utf8 to_lower empty must be empty")
    }

    if text_to_upper(empty).byte_length() != 0 {
        panic("utf8 to_upper empty must be empty")
    }

    if text_to_lower(empty).length() != 0 {
        panic("utf8 to_lower empty length failed")
    }
}

[test]
micro `test utf8 case non bmp preserved`() {
    # U+1F600（F0 9F 98 80）没有大小写映射：原样保留。
    let text: utf8 = "😀"

    if !text_to_lower(text).equals(text) {
        panic("utf8 to_lower non bmp must stay unchanged")
    }

    if !text_to_upper(text).equals(text) {
        panic("utf8 to_upper non bmp must stay unchanged")
    }

    if text_to_lower(text).byte_length() != 4 {
        panic("utf8 to_lower non bmp byte length failed")
    }

    if text_to_lower(text).length() != 1 {
        panic("utf8 to_lower non bmp code point count failed")
    }
}

[test]
micro `test utf8 case sharp s expands`() {
    # "ß"（U+00DF，C3 9F）大写是 1→多："SS"（53 53），长度从 1 变 2。
    let text: utf8 = "ß"

    if text_to_upper(text).byte_length() != 2 {
        panic("utf8 to_upper sharp s byte length failed")
    }

    if text_to_upper(text).length() != 2 {
        panic("utf8 to_upper sharp s code point count failed")
    }

    if text_to_upper(text).byte_at(0) != b'S' {
        panic("utf8 to_upper sharp s first byte failed")
    }

    if text_to_upper(text).byte_at(1) != b'S' {
        panic("utf8 to_upper sharp s second byte failed")
    }
}

[test]
micro `test utf8 case dotted capital i expands`() {
    # "İ"（U+0130，C4 B0）小写是 1→多："i" + U+0307（69 CC 87）。
    let text: utf8 = "İ"
    let lowered: utf8 = text_to_lower(text)

    if lowered.byte_length() != 3 {
        panic("utf8 to_lower dotted i byte length failed")
    }

    if lowered.length() != 2 {
        panic("utf8 to_lower dotted i code point count failed")
    }

    if lowered.byte_at(0) != b'i' {
        panic("utf8 to_lower dotted i first byte failed")
    }

    if lowered.byte_at(1) != 0xCC as u8 {
        panic("utf8 to_lower dotted i combining mark first byte failed")
    }

    if lowered.byte_at(2) != 0x87 as u8 {
        panic("utf8 to_lower dotted i combining mark second byte failed")
    }
}

[test]
micro `test utf8 case n apostrophe and j caron expand`() {
    # "ŉ"（U+0149，C5 89）大写是 "ʼN"（U+02BC + N）。
    let napostrophe: utf8 = "ŉ"
    if text_to_upper(napostrophe).byte_length() != 3 {
        panic("utf8 to_upper napostrophe byte length failed")
    }

    if text_to_upper(napostrophe).length() != 2 {
        panic("utf8 to_upper napostrophe code point count failed")
    }

    if text_to_upper(napostrophe).byte_at(2) != b'N' {
        panic("utf8 to_upper napostrophe trailing N failed")
    }

    # "ǰ"（U+01F0，C7 B0）大写是 "J" + U+030C（4A CC 8C）。
    let jcaron: utf8 = "ǰ"
    if text_to_upper(jcaron).byte_length() != 3 {
        panic("utf8 to_upper j caron byte length failed")
    }

    if text_to_upper(jcaron).byte_at(0) != b'J' {
        panic("utf8 to_upper j caron leading J failed")
    }

    if text_to_upper(jcaron).byte_at(1) != 0xCC as u8 {
        panic("utf8 to_upper j caron combining mark first byte failed")
    }
}

[test]
micro `test utf8 case final sigma at word end`() {
    # "ΑΣ" 小写是 "ας"：词尾 Σ 变成 ς（U+03C2，CE C2）。
    let text: utf8 = "ΑΣ"
    let lowered: utf8 = text_to_lower(text)

    if lowered.byte_length() != 4 {
        panic("utf8 to_lower final sigma byte length failed")
    }

    if lowered.byte_at(2) != 0xCE as u8 {
        panic("utf8 to_lower final sigma lead byte failed")
    }

    if lowered.byte_at(3) != 0xC2 as u8 {
        panic("utf8 to_lower final sigma must be U+03C2")
    }
}

[test]
micro `test utf8 case sigma not final`() {
    # "ΣΑ" 小写是 "σα"：Σ 后面还有字母，不是词尾。
    let text: utf8 = "ΣΑ"
    let lowered: utf8 = text_to_lower(text)

    if lowered.byte_at(1) != 0xC3 as u8 {
        panic("utf8 to_lower non final sigma must be U+03C3")
    }

    # 单独的 "Σ" 前面没有 Cased，也不构成词尾 Sigma，保持 σ。
    let lone: utf8 = "Σ"
    if text_to_lower(lone).byte_at(1) != 0xC3 as u8 {
        panic("utf8 to_lower lone sigma must be U+03C3")
    }
}
