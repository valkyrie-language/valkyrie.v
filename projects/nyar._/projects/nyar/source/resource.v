namespace nyar;

using nyar;

using std.collection.{ArrayList};

micro locale_text_list_index(items: ArrayList<utf8>, value: utf8) -> i32 {
    let mut index: usize = 0
    while index < items.length() {
        if items.get((index + 1) as isize).unwrap() == value {
            return index as i32
        }
        index = index + 1
    }
    return -1
}

# 通用诊断资源目录：资源条目、冲突收集、多语言模板选择与模板引用提取。
# 语言无关；语言包只保留自身资源引用检查。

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
                if locale_text_list_index(names, name) < 0 {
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
                if key.length() > 0 && locale_text_list_index(keys, key) < 0 {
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
    let mut index: usize = 0
    while index < resources.length() {
        let current: LocaleResource = resources⁅index⁆
        let current_key: utf8 = locale_normalize_key(current.key)
        let mut previous: i64 = index as i64 - 1
        while previous >= 0 {
            let prev: LocaleResource = resources⁅previous as usize⁆
            if prev.language == current.language && locale_normalize_key(prev.key) == current_key {
                conflicts.push(LocaleConflict {
                    language: current.language,
                    key: current_key,
                    first_path: prev.path,
                    second_path: current.path
                })
            }
            previous = previous - 1
        }
        index = index + 1
    }
    return conflicts.to_array()
}

micro locale_owned_template(resources: [LocaleResource], owner: utf8, key: utf8, language: utf8) -> utf8 {
    let mut index: usize = 0
    while index < resources.length() {
        let item: LocaleResource = resources⁅index⁆
        if item.package_name == owner && item.key == key && item.language == language { return item.template }
        index = index + 1
    }
    return ""
}

# Only scan the template. Substituted arguments are opaque text, including braces.
micro locale_render_template(template: utf8, arguments: [SessionOption]) -> utf8 {
    let length: usize = template.length()
    let mut text: utf8 = ""
    let mut start: usize = 0
    let mut index: usize = 0
    while index < length {
        if template.slice(index, 1) == "\{" {
            let mut end: usize = index + 1
            while end < length && template.slice(end, 1) != "\}" && template.slice(end, 1) != "\{" {
                end = end + 1
            }
            if end < length && template.slice(end, 1) == "\}" {
                let slot: i32 = locale_parse_slot_index(template.slice(index + 1, end - index - 1))
                if slot >= 0 && (slot as usize) < arguments.length() {
                    text = text ++ template.slice(start, index - start) ++ arguments⁅slot as usize⁆.value
                    start = end + 1
                }
                index = end
            }
        }
        index = index + 1
    }
    if start == 0 { return template }
    return text ++ template.slice(start, length - start)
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
micro locale_lookup_template(resources: [LocaleResource], language: utf8, key: utf8) -> utf8 {
    let direct: utf8 = locale_find_template(resources, language, key)
    if direct.length() > 0 || language == "en-US" {
        return direct
    }
    return locale_find_template(resources, "en-US", key)
}

# 资源引用根：由语言侧投影提供，资源服务不依赖任何语言引用类型。
structure LocaleResourceRoot {
    key: utf8
    dynamic: bool
}

micro locale_resource_root_index(keys: [utf8], key: utf8) -> i32 {
    let mut index: usize = 0
    while index < keys.length() {
        if keys⁅index⁆ == key {
            return index as i32
        }
        index = index + 1
    }
    return -1
}

# 可达集合裁剪：从根引用出发沿模板内 `{§key}` 传递闭包。
# 库发布传入 keep_all_public = true，保留全部资源；动态引用保守保留全部。
micro locale_prune_resource_entries(
    resources: [LocaleResource],
    language: utf8,
    roots: [LocaleResourceRoot],
    keep_all_public: bool
) -> [LocaleResource] {
    if keep_all_public {
        return resources
    }
    let mut reachable: [utf8] = []
    let mut queue: [utf8] = []
    let mut root_index: usize = 0
    while root_index < roots.length() {
        let root: LocaleResourceRoot = roots⁅root_index⁆
        if root.dynamic {
            return resources
        }
        let key: utf8 = locale_normalize_key(root.key)
        if key.length() > 0 && locale_resource_root_index(reachable, key) < 0 {
            reachable = reachable ++ [key]
            queue = queue ++ [key]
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
            if locale_resource_root_index(reachable, key) < 0 {
                reachable = reachable ++ [key]
                queue = queue ++ [key]
            }
            ref_index = ref_index + 1
        }
        cursor = cursor + 1
    }
    let mut kept: ArrayList<LocaleResource> = ArrayList::new(0)
    let mut resource_index: usize = 0
    while resource_index < resources.length() {
        let resource: LocaleResource = resources⁅resource_index⁆
        if locale_resource_root_index(reachable, locale_normalize_key(resource.key)) >= 0 {
            kept.push(resource)
        }
        resource_index = resource_index + 1
    }
    return kept.to_array()
}
