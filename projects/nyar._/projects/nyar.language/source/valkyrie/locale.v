namespace nyar.language.valkyrie;

using std.data.text.valkyrie;

# Locale Space：独立于 Name Space 与 Type Space 的资源空间。
# 资源键按包依赖图收集后统一规范化；同语种同键冲突必须报告双方来源，
# 不得依赖遍历顺序决定覆盖关系。库发布保留全部公开资源，最终应用交付才裁剪。

structure LocaleResource {
    package_name: utf8
    language: utf8
    key: utf8
    template: utf8
    path: utf8
}

structure LocaleConflict {
    language: utf8
    key: utf8
    first_path: utf8
    second_path: utf8
}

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

# `§.a.b` / `§a.b` / `§a::b` / `§a⸬b` 归一为同一个资源键 `a.b`。
micro locale_normalize_key(text: utf8) -> utf8 {
    let mut key: utf8 = text.trim()
    if key.starts_with("§") {
        key = key.slice(1, key.length() - 1)
    }
    if key.starts_with(".") {
        key = key.slice(1, key.length() - 1)
    }
    key = key.replace("::", ".")
    key = key.replace("⸬", ".")
    return key
}

# 返回模板中 `{name}` 占位符的首次出现顺序（去重）。
micro locale_template_placeholders(template: utf8) -> [utf8] {
    let mut names: [utf8] = []
    let length: usize = template.length()
    let mut index: usize = 0
    while index < length {
        let ch: utf8 = template.slice(index, 1)
        if ch == "\{" {
            let mut cursor: usize = index + 1
            let mut name: utf8 = ""
            let mut closed: bool = false
            while cursor < length {
                let inner: utf8 = template.slice(cursor, 1)
                if inner == "\}" {
                    closed = true
                    cursor = cursor + 1
                    break
                }
                if inner == "\{" {
                    break
                }
                name = name ++ inner
                cursor = cursor + 1
            }
            if closed && name.length() > 0 {
                if !valkan_string_list_contains(names, name) {
                    names = valkan_push(names, name)
                }
                index = cursor
                continue
            }
        }
        index = index + 1
    }
    return names
}

# 模板中通过 `{§a.b}` 间接引用的资源键，供可达性裁剪计算传递闭包。
micro locale_template_resource_refs(template: utf8) -> [utf8] {
    let mut keys: [utf8] = []
    let length: usize = template.length()
    let mut index: usize = 0
    while index < length {
        let ch: utf8 = template.slice(index, 1)
        if ch == "\{" {
            let mut cursor: usize = index + 1
            let mut inner_text: utf8 = ""
            let mut closed: bool = false
            while cursor < length {
                let inner: utf8 = template.slice(cursor, 1)
                if inner == "\}" {
                    closed = true
                    cursor = cursor + 1
                    break
                }
                if inner == "\{" {
                    break
                }
                inner_text = inner_text ++ inner
                cursor = cursor + 1
            }
            if closed && inner_text.starts_with("§") {
                let key: utf8 = locale_normalize_key(inner_text)
                if key.length() > 0 && !valkan_string_list_contains(keys, key) {
                    keys = valkan_push(keys, key)
                }
                index = cursor
                continue
            }
        }
        index = index + 1
    }
    return keys
}

micro locale_collect_conflicts(resources: [LocaleResource]) -> [LocaleConflict] {
    let mut conflicts: [LocaleConflict] = []
    let mut index: usize = 0
    while index < resources.length() {
        let current: LocaleResource = resources⁅index⁆
        let current_key: utf8 = locale_normalize_key(current.key)
        let mut earlier: usize = 0
        while earlier < index {
            let previous: LocaleResource = resources⁅earlier⁆
            if previous.language == current.language && locale_normalize_key(previous.key) == current_key {
                conflicts = valkan_push(conflicts, LocaleConflict {
                    language: current.language,
                    key: current_key,
                    first_path: previous.path,
                    second_path: current.path
                })
            }
            earlier = earlier + 1
        }
        index = index + 1
    }
    return conflicts
}

micro locale_find_template(resources: [LocaleResource], language: utf8, key: utf8) -> utf8 {
    let normalized: utf8 = locale_normalize_key(key)
    let mut index: usize = 0
    while index < resources.length() {
        let resource: LocaleResource = resources⁅index⁆
        if resource.language == language && locale_normalize_key(resource.key) == normalized {
            return resource.template
        }
        index = index + 1
    }
    return ""
}

# 缺译回退顺序：目标语言 → en-US；仍缺失返回空串。
micro locale_lookup_template(resources: [LocaleResource], language: utf8, key: utf8) -> utf8 {
    let direct: utf8 = locale_find_template(resources, language, key)
    if direct.length() > 0 || language == "en-US" {
        return direct
    }
    return locale_find_template(resources, "en-US", key)
}

micro locale_validate(
    resources: [LocaleResource],
    language: utf8,
    references: [LocaleReference]
) -> LocaleValidation {
    let conflicts: [LocaleConflict] = locale_collect_conflicts(resources)
    let mut missing_keys: [utf8] = []
    let mut argument_errors: [utf8] = []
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
            if !valkan_string_list_contains(missing_keys, key) {
                missing_keys = valkan_push(missing_keys, key)
            }
        }
        else {
            let placeholders: [utf8] = locale_template_placeholders(template)
            if placeholders.length() != reference.argument_count {
                argument_errors = valkan_push(argument_errors,
                    reference.path ++ ": " ++ key ++ " 期望 " ++ "{placeholders.length()}"
                    ++ " 个参数，实际 " ++ "{reference.argument_count}")
            }
        }
        index = index + 1
    }
    return LocaleValidation {
        ok: conflicts.length() == 0 && missing_keys.length() == 0 && argument_errors.length() == 0,
        conflicts: conflicts,
        missing_keys: missing_keys,
        argument_errors: argument_errors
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
    let mut reachable: [utf8] = []
    let mut queue: [utf8] = []
    let mut root_index: usize = 0
    while root_index < roots.length() {
        let root: LocaleReference = roots⁅root_index⁆
        if root.dynamic {
            return resources
        }
        let key: utf8 = locale_normalize_key(root.key)
        if key.length() > 0 && !valkan_string_list_contains(reachable, key) {
            reachable = valkan_push(reachable, key)
            queue = valkan_push(queue, key)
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
            if !valkan_string_list_contains(reachable, key) {
                reachable = valkan_push(reachable, key)
                queue = valkan_push(queue, key)
            }
            ref_index = ref_index + 1
        }
        cursor = cursor + 1
    }
    let mut kept: [LocaleResource] = []
    let mut resource_index: usize = 0
    while resource_index < resources.length() {
        let resource: LocaleResource = resources⁅resource_index⁆
        if valkan_string_list_contains(reachable, locale_normalize_key(resource.key)) {
            kept = valkan_push(kept, resource)
        }
        resource_index = resource_index + 1
    }
    return kept
}
