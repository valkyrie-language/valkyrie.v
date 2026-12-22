namespace legion;

using legion;

using std.collection::{ArrayList};
using std.data.text.valkyrie;

# 工具资源会话：一次工具调用内只做一次工作区发现、locale 读取、解析与模板索引建立。
# 后续消息只进行模板查询与参数渲染，不再随消息数量重复遍历工作区与加载资源。
class LegionToolResourceSession {
    language: utf8
    package_dirs: [utf8]
    entries: [DiagnosticMessageEntry]
    template_index: LegionTextTable
}

# 建立会话：集中工作区发现、资源读取、解析与模板索引；资源身份随会话固定。
micro legion_tool_resource_session(language: utf8) -> LegionToolResourceSession {
    let effective_language: utf8 = if language.length() > 0 { language } else { "en-US" }
    let dirs: [utf8] = legion_locale_package_dirs(effective_language)
    let entries: [DiagnosticMessageEntry] = valkyrie_diagnostic_entries_for_language(dirs, effective_language)
    let mut index: LegionTextTable = legion_text_table_new(entries.length())
    let mut entry_index: usize = 0
    while entry_index < entries.length() {
        let entry: DiagnosticMessageEntry = entries⁅entry_index⁆
        let key: utf8 = entry.owner ++ "/" ++ entry.code
        # 先加载的资源优先：同名 owner/code 不被后加载资源覆盖。
        if legion_text_table_find(index, key) < 0 {
            legion_text_table_put(index, key, entry_index as i64)
        }
        entry_index = entry_index + 1
    }
    return LegionToolResourceSession {
        language: effective_language,
        package_dirs: dirs,
        entries: entries,
        template_index: index
    }
}

# 会话内模板查询：按 owner/code 命中索引，语言与资源身份由会话固定。
micro legion_session_template(session: LegionToolResourceSession, owner: utf8, code: utf8) -> utf8 {
    let found: i64 = legion_text_table_find(session.template_index, owner ++ "/" ++ code)
    if found < 0 {
        return ""
    }
    let entry: DiagnosticMessageEntry = session.entries⁅found as usize⁆
    if entry.owner != owner || entry.code != code || entry.language != session.language {
        return ""
    }
    return entry.template
}

# 工具自身消息：工具资源优先，缺资源时保留机器码与结构化参数。
micro legion_session_message(session: LegionToolResourceSession, code: utf8, arguments: [DiagnosticArgument]) -> utf8 {
    let owner: utf8 = if code.starts_with("legion.") { "legion.tools" } else { "nyar.language.valkyrie" }
    let template: utf8 = legion_session_template(session, owner, code)
    if template.length() > 0 {
        return apply_diagnostic_template(template, arguments)
    }
    if arguments.length() > 0 {
        return code ++ " [" ++ format_diagnostic_arguments(arguments) ++ "]"
    }
    return code
}

# 冻结计划诊断条目：工具自身资源来自会话，项目消息来自计划冻结的 locale 资源包。
micro legion_session_plan_diagnostic_entries(session: LegionToolResourceSession, plan: LegionCompilePlan) -> [DiagnosticMessageEntry] {
    let mut merged: ArrayList<DiagnosticMessageEntry> = ArrayList::new(session.entries.length())
    let mut index: usize = 0
    while index < session.entries.length() {
        merged.push(session.entries⁅index⁆)
        index = index + 1
    }
    if plan.locale_bundle.length() > 0 {
        let bundle_entries: [DiagnosticMessageEntry] = valkyrie_diagnostic_entries_from_bundle(plan.locale_bundle, session.language)
        let mut bundle_index: usize = 0
        while bundle_index < bundle_entries.length() {
            merged.push(bundle_entries⁅bundle_index⁆)
            bundle_index = bundle_index + 1
        }
    }
    return merged.to_array()
}
