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
    if keep_all_public {
        return resources
    }
    let mut reachable: ArrayList<utf8> = ArrayList::new(0)
    let mut reachable_index: ValkyrieNameTable = ValkyrieNameTable::new(resources.length() + roots.length())
    let mut queue: ArrayList<utf8> = ArrayList::new(0)
    let mut root_index: usize = 0
    while root_index < roots.length() {
        let root: LocaleReference = roots⁅root_index⁆
        if root.dynamic {
            return resources
        }
        let key: utf8 = locale_normalize_key(root.key)
        if key.length() > 0 && reachable_index.lookup(key) < 0 {
            reachable.push(key)
            reachable_index = reachable_index.insert(key, 1)
            queue.push(key)
        }
        root_index = root_index + 1
    }
    let mut cursor: usize = 0
    while cursor < queue.length() {
        let current_key: utf8 = queue⁅cursor⁆
        let template: utf8 = locale_lookup_template(resources, language, current_key)
        let referenced: [utf8] = locale_template_resource_refs(template)
        let mut ref_index: usize = 0
        while ref_index < referenced.length() {
            let key: utf8 = referenced⁅ref_index⁆
            if reachable_index.lookup(key) < 0 {
                reachable.push(key)
                reachable_index = reachable_index.insert(key, 1)
                queue.push(key)
            }
            ref_index = ref_index + 1
        }
        cursor = cursor + 1
    }
    let mut kept: ArrayList<LocaleResource> = ArrayList::new(0)
    let mut resource_index: usize = 0
    while resource_index < resources.length() {
        let resource: LocaleResource = resources⁅resource_index⁆
        if reachable_index.lookup(locale_normalize_key(resource.key)) >= 0 {
            kept.push(resource)
        }
        resource_index = resource_index + 1
    }
    return kept.to_array()
}
