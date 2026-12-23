namespace nyar.language.valkyrie;

using nyar.language.valkyrie;
using nyar;

using std.collection.{ArrayList};
using std.data.text.valkyrie;

# Valkyrie 资源引用检查：通用资源选择由 nyar 资源服务负责。

structure LocaleReference {
    key: utf8
    argument_count: usize
    dynamic: bool
    path: utf8
}

structure LocaleValidation {
    ok: bool
    conflicts: [LocaleConflict]
    missing_keys: [utf8]
    argument_errors: [utf8]
}

micro locale_validate(
    resources: [LocaleResource],
    language: utf8,
    references: [LocaleReference]
) -> LocaleValidation {
    let conflicts: [LocaleConflict] = locale_collect_conflicts(resources)
    let mut missing_keys: ArrayList<utf8> = ArrayList::new(0)
    let mut argument_errors: ArrayList<utf8> = ArrayList::new(0)
    let mut index: usize = 0
    while index < references.length() {
        let reference: LocaleReference = references⁅index⁆
        if reference.dynamic {
            index = index + 1
            continue
        }
        let key: utf8 = locale_normalize_key(reference.key)
        let template: utf8 = locale_lookup_template(resources, language, key)
        if template.length() == 0 {
            if valkan_text_list_index(missing_keys, key) < 0 {
                missing_keys.push(key)
            }
        }
        else {
            let template_error: utf8 = locale_template_argument_error(template, reference.argument_count)
            if template_error.length() > 0 {
                argument_errors.push(reference.path ++ ": " ++ key ++ ": " ++ template_error)
            }
        }
        index = index + 1
    }
    return LocaleValidation {
        ok: conflicts.length() == 0 && missing_keys.length() == 0 && argument_errors.length() == 0,
        conflicts: conflicts,
        missing_keys: missing_keys.to_array(),
        argument_errors: argument_errors.to_array()
    }
}

# 可达集合裁剪：从根引用出发沿模板内 `{§key}` 传递闭包。
# 库发布传入 keep_all_public = true，保留全部资源；动态引用保守保留全部。
micro locale_prune_resources(
    resources: [LocaleResource],
    language: utf8,
    roots: [LocaleReference],
    keep_all_public: bool
) -> [LocaleResource] {
    let mut mapped: ArrayList<LocaleResourceRoot> = ArrayList::new(roots.length())
    let mut index: usize = 0
    while index < roots.length() {
        let root: LocaleReference = roots⁅index⁆
        mapped.push(LocaleResourceRoot { key: root.key, dynamic: root.dynamic })
        index = index + 1
    }
    return locale_prune_resource_entries(resources, language, mapped.to_array(), keep_all_public)
}
