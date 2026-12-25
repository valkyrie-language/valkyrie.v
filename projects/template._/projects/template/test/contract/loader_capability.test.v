namespace template;

using std.diagnostic::{Diagnostic, diagnostic_code};
using std.data::{DataOutcome, data_outcome_diagnostics, data_outcome_has_errors};

# T04 loader 能力拒绝（§9.4 TemplateResourceCapabilities / LoaderHostCapability；§9.6.3）。
#
# 独立 expected 来自合同：
#   - 能力面唯一形态 TemplateResourceCapabilities（can_read / can_list / can_stat）；
#   - 内存 root 全能力；宿主形态 root 未绑定 provider 时无能力，fail-closed；
#   - 缺读能力的 root 解析产 `template.loader.host_capability`；核心不读宿主文件系统。
# 本轮盲改：未构建、未装载，运行证据 blocked。

[test]
micro test_contract_t04_resource_capabilities_flags() -> unit {
    let none: TemplateResourceCapabilities = template_resource_capabilities_none()
    if template_resource_can_read(none) || template_resource_can_list(none) || template_resource_can_stat(none) {
        panic("none capabilities must not grant access")
    }
    let full: TemplateResourceCapabilities = template_resource_capabilities_full()
    if !template_resource_can_read(full) || !template_resource_can_list(full) || !template_resource_can_stat(full) {
        panic("full capabilities must grant read/list/stat")
    }
}

[test]
micro test_contract_t04_host_root_without_provider_fails_closed() -> unit {
    let host_root: TemplateRoot = TemplateRoot { name: "host", kind: Host, priority: 0 }
    let catalog: TemplateCatalog = TemplateCatalog { roots: [host_root], entries: [] }
    let resolved: DataOutcome<TemplateResolution> = template_resolve("host:anywhere", "", catalog)
    if !data_outcome_has_errors(resolved) {
        panic("host root without provider must fail closed")
    }
    let diagnostics: [Diagnostic] = data_outcome_diagnostics(resolved)
    if diagnostics.length() == 0 {
        panic("host capability failure must register a diagnostic")
    }
    if diagnostic_code(diagnostics⁅0⁆.unwrap()) != "template.loader.host_capability" {
        panic("host_capability diagnostic code expected")
    }
}
