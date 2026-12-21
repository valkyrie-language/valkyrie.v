namespace nyar.language.valkyrie;

using nyar.language.valkyrie;

using std.collection::{ArrayList};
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

# 规范形态 `§valkyrie.parse.no_sources` 归一为资源键 `valkyrie.parse.no_sources`；
# 兼容 `§.a.b` / `§a::b` / `§a⸬b` 等旧写法。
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

# 位置槽索引：只接受纯十进制数字；非法或具名占位符返回 -1。
micro locale_parse_slot_index(text: utf8) -> i32 {
    if text.length() == 0 {
        return -1
    }
    let bytes: [u8] = text.bytes()
    let mut value: i32 = 0
    let mut index: usize = 0
    while index < bytes.length() {
        let code: i32 = bytes⁅index⁆ as i32
        if code < 48 || code > 57 {
            return -1
        }
        value = value * 10 + (code - 48)
        index = index + 1
    }
    return value
}

# 校验位置槽模板：允许未使用调用端参数、重复槽位与任意顺序；
# 非法具名槽或索引越界才是参数错误。
micro locale_template_argument_error(template: utf8, argument_count: usize) -> utf8 {
    let length: usize = template.length()
    let mut index: usize = 0
    while index < length {
        let ch: utf8 = template.slice(index, 1)
        if ch == "\{" {
            let mut cursor: usize = index + 1
            let mut slot_text: utf8 = ""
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
                slot_text = slot_text ++ inner
                cursor = cursor + 1
            }
            if closed && slot_text.length() > 0 {
                let slot: i32 = locale_parse_slot_index(slot_text)
                if slot < 0 {
                    return "非法的具名占位符 \{" ++ slot_text ++ "\}；首版只接受位置槽 \{0\}/\{1\}/..."
                }
                if slot as usize >= argument_count {
                    return "位置槽 \{" ++ slot_text ++ "\} 越界；调用端只提供 " ++ "{argument_count}" ++ " 个参数"
                }
                index = cursor
                continue
            }
        }
        index = index + 1
    }
    return ""
}

# 返回模板中 `{name}` 占位符的首次出现顺序（去重）。
micro locale_template_placeholders(template: utf8) -> [utf8] {
    let mut names: ArrayList<utf8> = ArrayList::new(4)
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
                if valkan_text_list_index(names, name) < 0 {
                    names.push(name)
                }
                index = cursor
                continue
            }
        }
        index = index + 1
    }
    return names.to_array()
}

# 模板中通过 `{§a.b}` 间接引用的资源键，供可达性裁剪计算传递闭包。
micro locale_template_resource_refs(template: utf8) -> [utf8] {
    let mut keys: ArrayList<utf8> = ArrayList::new(2)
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
                if key.length() > 0 && valkan_text_list_index(keys, key) < 0 {
                    keys.push(key)
                }
                index = cursor
                continue
            }
        }
        index = index + 1
    }
    return keys.to_array()
}

# 冲突检测：按 (language, 规范化键) 建立首次出现链，只对真实冲突对输出记录，
# 无冲突时线性扫描；规范化键每个资源只计算一次。
micro locale_collect_conflicts(resources: [LocaleResource]) -> [LocaleConflict] {
    let mut conflicts: ArrayList<LocaleConflict> = ArrayList::new(0)
    let mut paths: ArrayList<utf8> = ArrayList::new(resources.length())
    let mut nexts: ArrayList<i64> = ArrayList::new(resources.length())
    let mut table: ValkyrieNameTable = valkan_name_table_new(resources.length())
    let mut index: usize = 0
    while index < resources.length() {
        let current: LocaleResource = resources⁅index⁆
        let current_key: utf8 = locale_normalize_key(current.key)
        let composite: utf8 = current.language ++ "\n" ++ current_key
        let mut cursor: i64 = valkan_name_table_find(table, composite)
        while cursor >= 0 {
            conflicts.push(LocaleConflict {
                language: current.language,
                key: current_key,
                first_path: paths.get((cursor as usize + 1) as isize).unwrap(),
                second_path: current.path
            })
            cursor = nexts.get((cursor as usize + 1) as isize).unwrap()
        }
        let entry_index: usize = paths.length()
        paths.push(current.path)
        nexts.push(valkan_name_table_find(table, composite))
        table = valkan_name_table_put(table, composite, entry_index as i64)
        index = index + 1
    }
    return conflicts.to_array()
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

# 模板索引：一次规范化全部资源键，供校验与裁剪阶段 O(1) 查找。
micro locale_template_index_key(language: utf8, key: utf8) -> utf8 {
    return language ++ "\n" ++ key
}

micro locale_build_template_index(resources: [LocaleResource]) -> ValkyrieNameTable {
    let mut table: ValkyrieNameTable = valkan_name_table_new(resources.length())
    let mut index: usize = 0
    while index < resources.length() {
        let resource: LocaleResource = resources⁅index⁆
        let composite: utf8 = locale_template_index_key(resource.language, locale_normalize_key(resource.key))
        if valkan_name_table_find(table, composite) < 0 {
            table = valkan_name_table_put(table, composite, index as i64)
        }
        index = index + 1
    }
    return table
}

# 带索引的模板查询：目标语言 → en-US 回退，语义与 locale_lookup_template 一致。
micro locale_lookup_template_indexed(
    resources: [LocaleResource],
    table: ValkyrieNameTable,
    language: utf8,
    key: utf8
) -> utf8 {
    let normalized: utf8 = locale_normalize_key(key)
    let direct_slot: i64 = valkan_name_table_find(table, locale_template_index_key(language, normalized))
    if direct_slot >= 0 {
        return resources⁅direct_slot as usize⁆.template
    }
    if language == "en-US" {
        return ""
    }
    let fallback_slot: i64 = valkan_name_table_find(table, locale_template_index_key("en-US", normalized))
    if fallback_slot >= 0 {
        return resources⁅fallback_slot as usize⁆.template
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
    let template_index: ValkyrieNameTable = locale_build_template_index(resources)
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
        let template: utf8 = locale_lookup_template_indexed(resources, template_index, language, key)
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
    let template_index: ValkyrieNameTable = locale_build_template_index(resources)
    let mut reachable: ArrayList<utf8> = ArrayList::new(0)
    let mut reachable_index: ValkyrieNameTable = valkan_name_table_new(resources.length() + roots.length())
    let mut queue: ArrayList<utf8> = ArrayList::new(0)
    let mut root_index: usize = 0
    while root_index < roots.length() {
        let root: LocaleReference = roots⁅root_index⁆
        if root.dynamic {
            return resources
        }
        let key: utf8 = locale_normalize_key(root.key)
        if key.length() > 0 && valkan_name_table_find(reachable_index, key) < 0 {
            reachable.push(key)
            reachable_index = valkan_name_table_put(reachable_index, key, 1)
            queue.push(key)
        }
        root_index = root_index + 1
    }
    let mut cursor: usize = 0
    while cursor < queue.length() {
        let current_key: utf8 = queue⁅cursor⁆
        let template: utf8 = locale_lookup_template_indexed(resources, template_index, language, current_key)
        let referenced: [utf8] = locale_template_resource_refs(template)
        let mut ref_index: usize = 0
        while ref_index < referenced.length() {
            let key: utf8 = referenced⁅ref_index⁆
            if valkan_name_table_find(reachable_index, key) < 0 {
                reachable.push(key)
                reachable_index = valkan_name_table_put(reachable_index, key, 1)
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
        if valkan_name_table_find(reachable_index, locale_normalize_key(resource.key)) >= 0 {
            kept.push(resource)
        }
        resource_index = resource_index + 1
    }
    return kept.to_array()
}
