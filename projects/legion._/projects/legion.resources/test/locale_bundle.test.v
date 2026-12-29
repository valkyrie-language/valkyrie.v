namespace legion.resources;

using std.types.{Result, Fine, Fail};

# locale bundle：排序确定性、校验和拒绝与条目字段回环。

[test]
micro `locale bundle round trips sorted entries`() {
    let entries: [LocaleBundleEntry] = [
        LocaleBundleEntry {
            package_name: "legion.tools",
            language: "zh-CN",
            key: "example.b",
            template: "乙 \{0\}"
        },
        LocaleBundleEntry {
            package_name: "legion.tools",
            language: "en-US",
            key: "example.a",
            template: "A \{0\}"
        }
    ]
    let bytes: [u8] = locale_bundle_encode(entries)
    if bytes.length() < 20 {
        std::types::panic("locale bundle header must carry a fixed-size prefix")
    }
    if bytes⁅8⁆ != 2 {
        std::types::panic("locale bundle header must carry version 2")
    }
    match locale_bundle_decode(bytes) {
        case Fine(decoded):
            if decoded.length() != 2 {
                std::types::panic("decoded bundle must contain both entries")
            }
            if decoded⁅0⁆.language != "en-US" || decoded⁅0⁆.key != "example.a" {
                std::types::panic("bundle entries must be sorted by language and key")
            }
            if decoded⁅1⁆.language != "zh-CN" || decoded⁅1⁆.template != "乙 \{0\}" {
                std::types::panic("bundle template must round trip")
            }
            if decoded⁅0⁆.package_name != "legion.tools" || decoded⁅1⁆.package_name != "legion.tools" {
                std::types::panic("bundle entries must preserve resource owner package")
            }
        case Fail(error):
            std::types::panic("locale bundle round trip failed: " ++ error)
    }
}

[test]
micro `locale bundle rejects corrupted checksum`() {
    let entries: [LocaleBundleEntry] = [
        LocaleBundleEntry {
            package_name: "legion.tools",
            language: "en-US",
            key: "example.a",
            template: "A"
        }
    ]
    let bytes: [u8] = locale_bundle_encode(entries)
    let corrupted: [u8] = bytes ++ [0 as u8]
    match locale_bundle_decode(corrupted) {
        case Fine(_):
            std::types::panic("corrupted bundle must be rejected")
        case Fail(_):
            ()
    }
}

[test]
micro `locale bundle keeps owner per producing package`() {
    let entries: [LocaleBundleEntry] = [
        LocaleBundleEntry {
            package_name: "legion.tools",
            language: "en-US",
            key: "legion.check.failed",
            template: "Check failed."
        },
        LocaleBundleEntry {
            package_name: "legion.cli",
            language: "en-US",
            key: "cli.command.missing",
            template: "Command missing."
        }
    ]
    let bytes: [u8] = locale_bundle_encode(entries)
    match locale_bundle_decode(bytes) {
        case Fine(decoded):
            let mut saw_tools: bool = false
            let mut saw_cli: bool = false
            let mut index: usize = 0
            while index < decoded.length() {
                if decoded⁅index⁆.package_name == "legion.tools" && decoded⁅index⁆.key == "legion.check.failed" {
                    saw_tools = true
                }
                if decoded⁅index⁆.package_name == "legion.cli" && decoded⁅index⁆.key == "cli.command.missing" {
                    saw_cli = true
                }
                index = index + 1
            }
            if !saw_tools || !saw_cli {
                std::types::panic("bundle entries must preserve each producing package owner")
            }
        case Fail(error):
            std::types::panic("locale bundle decode failed: " ++ error)
    }
}
