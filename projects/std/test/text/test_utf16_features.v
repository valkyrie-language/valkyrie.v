using std.text;

[test]
micro `test utf16 text features`() {
    let value: utf16 = "hello"

    if value.is_empty() {
        panic("utf16 is_empty test failed")
    }

    if !value.contains("ell") {
        panic("utf16 contains test failed")
    }

    if !value.starts_with("he") {
        panic("utf16 starts_with test failed")
    }

    if !value.ends_with("lo") {
        panic("utf16 ends_with test failed")
    }

    if value.index_of("ll") != Some(2) {
        panic("utf16 index_of test failed")
    }

    let part: utf16 = value.slice(1, 3)
    if part.length() != 3 {
        panic("utf16 substring length test failed")
    }

    if !part.starts_with("el") {
        panic("utf16 substring starts_with test failed")
    }

    let merged: utf16 = value.concat("!")
    if !merged.ends_with("!") {
        panic("utf16 concat test failed")
    }

    let padded: utf16 = "  hello  "
    let trimmed: utf16 = padded.trim()
    if !trimmed.equals("hello") {
        panic("utf16 trim test failed")
    }

    let edged: utf16 = Utf16Text::from_units([0x3000, 0xD83D, 0xDE00, 0xFEFF, 0x0085])
    let kept: utf16 = edged.trim()
    if kept.length() != 3 || kept⁅0⁆ != 0xD83D || kept⁅1⁆ != 0xDE00 || kept⁅2⁆ != 0xFEFF {
        panic("utf16 trim must preserve the surrogate pair and BOM")
    }
    let invalid: utf16 = Utf16Text::from_units([0xD800])
    match invalid.to_utf8().unwrap_fail() {
        case LoneHighSurrogate { position }:
            if position != 0 { panic("wrong surrogate position") }
        else: panic("wrong surrogate error")
    }

    let replaced: utf16 = value.replace("ll", "yy")
    if !replaced.equals("heyyo") {
        panic("utf16 replace test failed")
    }
}
