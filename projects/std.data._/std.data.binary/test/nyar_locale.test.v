namespace std.data.binary;

using std.data.binary;
using std.types.{Result, Fine, Fail};

# 通用 NYARLOC1 资源包格式：排序确定性、校验和拒绝与条目字段回环。

[test]
micro `nyar locale bundle round trips sorted entries`() {
    let entries: [NyarLocaleEntry] = [
        NyarLocaleEntry {
            package_name: "nyar.language.valkyrie",
            language: "zh-CN",
            key: "example.b",
            template: "乙 \{0\}"
        },
        NyarLocaleEntry {
            package_name: "nyar.language.valkyrie",
            language: "en-US",
            key: "example.a",
            template: "A \{0\}"
        }
    ]
    let bytes: [u8] = nyar_locale_bundle_encode(entries)
    if bytes.length() < 20 || bytes⁅0⁆ != 78 {
        panic("locale bundle header must carry NYARLOC1 magic")
    }
    if bytes⁅8⁆ != 2 {
        panic("locale bundle header must carry version 2")
    }
    match nyar_locale_bundle_decode(bytes) {
        case Fine(decoded):
            if decoded.length() != 2 {
                panic("decoded bundle must contain both entries")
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
micro `nyar locale bundle rejects corrupted checksum`() {
    let entries: [NyarLocaleEntry] = [
        NyarLocaleEntry {
            package_name: "nyar.language.valkyrie",
            language: "en-US",
            key: "example.a",
            template: "A"
        }
    ]
    let bytes: [u8] = nyar_locale_bundle_encode(entries)
    let corrupted: [u8] = bytes ++ [0 as u8]
    match nyar_locale_bundle_decode(corrupted) {
        case Fine(_):
            panic("corrupted bundle must be rejected")
        case Fail(_):
            ()
    }
}

[test]
micro `nyar locale bundle keeps owner per producing package`() {
    let entries: [NyarLocaleEntry] = [
        NyarLocaleEntry {
            package_name: "nyar.language.valkyrie",
            language: "en-US",
            key: "valkyrie.typecheck.unknown_type",
            template: "Unknown type {0}."
        },
        NyarLocaleEntry {
            package_name: "legion.tools",
            language: "en-US",
            key: "legion.check.failed",
            template: "Check failed."
        }
    ]
    let bytes: [u8] = nyar_locale_bundle_encode(entries)
    match nyar_locale_bundle_decode(bytes) {
        case Fine(decoded):
            let mut saw_valkyrie: bool = false
            let mut saw_legion: bool = false
            let mut index: usize = 0
            while index < decoded.length() {
                if decoded⁅index⁆.package_name == "nyar.language.valkyrie" && decoded⁅index⁆.key == "valkyrie.typecheck.unknown_type" {
                    saw_valkyrie = true
                }
                if decoded⁅index⁆.package_name == "legion.tools" && decoded⁅index⁆.key == "legion.check.failed" {
                    saw_legion = true
                }
                index = index + 1
            }
            if !saw_valkyrie || !saw_legion {
                panic("bundle entries must preserve each producing package owner")
            }
        case Fail(error):
            panic("locale bundle decode failed: " ++ error)
    }
}