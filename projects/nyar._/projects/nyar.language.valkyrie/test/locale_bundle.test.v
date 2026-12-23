namespace nyar.language.valkyrie.test;

using std.data.text.valkyrie;
using nyar.language.valkyrie;

# E 线资源包编解码、排序确定性、校验和拒绝与按语言条目提取。

[test]
micro `locale bundle round trips sorted resources`() {
    let resources: [LocaleResource] = [
        LocaleResource {
            package_name: "nyar.language.valkyrie",
            language: "zh-CN",
            key: "example.b",
            template: "乙 \{0\}",
            path: "zh.von"
        },
        LocaleResource {
            package_name: "nyar.language.valkyrie",
            language: "en-US",
            key: "example.a",
            template: "A \{0\}",
            path: "en.von"
        }
    ]
    let bytes: [u8] = valkyrie_locale_bundle_encode(resources)
    if bytes.length() < 20 || bytes⁅0⁆ != 78 {
        panic("locale bundle header must carry NYARLOC1 magic")
    }
    if bytes⁅8⁆ != 2 {
        panic("locale bundle header must carry version 2")
    }
    match valkyrie_locale_bundle_decode(bytes) {
        case Fine(decoded):
            if decoded.length() != 2 {
                panic("decoded bundle must contain both resources")
            }
            if decoded⁅0⁆.language != "en-US" || decoded⁅0⁆.key != "example.a" {
                panic("bundle entries must be sorted by language and key")
            }
            if decoded⁅1⁆.language != "zh-CN" || decoded⁅1⁆.template != "乙 \{0\}" {
                panic("bundle template must round trip")
            }
            if decoded⁅0⁆.package_name != "nyar.language.valkyrie" || decoded⁅1⁆.package_name != "nyar.language.valkyrie" {
                panic("bundle entries must preserve resource owner package")
            }
        case Fail(error):
            panic("locale bundle round trip failed: " ++ error)
    }
}

[test]
micro `locale bundle rejects corrupted checksum and filters language`() {
    let resources: [LocaleResource] = [
        LocaleResource {
            package_name: "nyar.language.valkyrie",
            language: "en-US",
            key: "example.a",
            template: "A",
            path: "en.von"
        }
    ]
    let bytes: [u8] = valkyrie_locale_bundle_encode(resources)
    let corrupted: [u8] = bytes ++ [0 as u8]
    match valkyrie_locale_bundle_decode(corrupted) {
        case Fine(_):
            panic("corrupted bundle must be rejected")
        case Fail(_):
            ()
    }
    let entries: [DiagnosticMessageEntry] = valkyrie_locale_bundle_entries(bytes, "en-US")
    if entries.length() != 1 || entries⁅0⁆.code != "example.a" || entries⁅0⁆.template != "A" {
        panic("bundle entries must expose requested language templates")
    }
}

[test]
micro `locale bundle keeps owner per producing package`() {
    let resources: [LocaleResource] = [
        LocaleResource {
            package_name: "nyar.language.valkyrie",
            language: "en-US",
            key: "valkyrie.typecheck.unknown_type",
            template: "Unknown type {0}.",
            path: "nyar/en.von"
        },
        LocaleResource {
            package_name: "legion.tools",
            language: "en-US",
            key: "legion.check.failed",
            template: "Check failed.",
            path: "legion/en.von"
        }
    ]
    let bytes: [u8] = valkyrie_locale_bundle_encode(resources)
    let entries: [DiagnosticMessageEntry] = valkyrie_locale_bundle_entries(bytes, "en-US")
    if entries.length() != 2 {
        panic("bundle entries must include every producing package")
    }
    let mut saw_valkyrie: bool = false
    let mut saw_legion: bool = false
    let mut index: usize = 0
    while index < entries.length() {
        if entries⁅index⁆.owner == "nyar.language.valkyrie" && entries⁅index⁆.code == "valkyrie.typecheck.unknown_type" {
            saw_valkyrie = true
        }
        if entries⁅index⁆.owner == "legion.tools" && entries⁅index⁆.code == "legion.check.failed" {
            saw_legion = true
        }
        index = index + 1
    }
    if !saw_valkyrie || !saw_legion {
        panic("bundle entries must preserve each producing package owner")
    }
}
