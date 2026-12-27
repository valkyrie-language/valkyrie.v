namespace nyar.language.valkyrie;

using nyar.language.valkyrie;

using std.collection.{ArrayList};
using std.data.text.valkyrie;

# 类型身份与元组归一化：
# - `()` 是 unit（零元组），`(T)` 是分组后的 T，`(T,)` 是单元素元组。
# - 类型比较基于归一化后的结构文本，不依赖未归一化的显示拼写。
# - 元组类型按元素个数组装方法检索键，使 `(T,)` 实现可匹配 `(i64,)` 接收者。

# 标识符字节：ASCII 字母/数字/下划线，或 UTF-8 多字节首字节。
micro valkyrie_type_is_identifier_byte(byte: u8) -> bool {
    if byte >= 0x80 as u8 {
        return true
    }
    if byte >= b'0' && byte <= b'9' {
        return true
    }
    if byte >= b'A' && byte <= b'Z' {
        return true
    }
    if byte >= b'a' && byte <= b'z' {
        return true
    }
    if byte == b'_' {
        return true
    }
    return false
}

# `mut` 关键字前缀长度：仅当 `mut` 是完整词（其后不是标识符字节）时返回 3，否则返回 0。
# 无此词边界会把 `&mutant` 误拆成 `mut` + `ant`。
micro valkyrie_type_mut_keyword_length(text: utf8) -> usize {
    if text.length() <= 3 || !text.starts_with("mut") {
        return 0 as usize
    }
    if valkyrie_type_is_identifier_byte(text.byte_at(3)) {
        return 0 as usize
    }
    return 3 as usize
}

# 语法边界构建类型结构节点：显示文本到节点只在这里解析一次。
# 形状以封闭 `TypeShape` 表达，不再是 0–6 整数编码。
micro valkyrie_type_node(ty: utf8) -> ValkyrieTypeNode {
    let trimmed: utf8 = valkyrie_trim_type_text(ty)
    let structural: bool = trimmed.starts_with("[") || trimmed.starts_with("&") || trimmed.starts_with("(")
        || trimmed.starts_with("◇") || trimmed.starts_with("◆") || trimmed.starts_with("micro(")
        || trimmed.starts_with("fn(") || trimmed.ends_with("?")
    if trimmed.length() == 0 || !structural {
        return ValkyrieTypeNode {
            shape: Nominal,
            inner: trimmed,
            parameters: [],
            return_type: "",
            prefix_len: 0 as usize,
            mutable: false
        }
    }
    if trimmed.length() >= 3 && trimmed.starts_with("[") && trimmed.ends_with("]") {
        return ValkyrieTypeNode {
            shape: Array,
            inner: valkyrie_trim_type_text(trimmed.slice(1, trimmed.length() - 2)),
            parameters: [],
            return_type: "",
            prefix_len: 1 as usize,
            mutable: false
        }
    }
    if trimmed.length() >= 2 && trimmed.starts_with("&") {
        let rest: utf8 = valkyrie_trim_type_text(trimmed.slice(1, trimmed.length() - 1))
        let mut target: utf8 = rest
        let mut is_mut: bool = false
        let mut_prefix: usize = valkyrie_type_mut_keyword_length(rest)
        if mut_prefix > 0 {
            target = valkyrie_trim_type_text(rest.slice(mut_prefix, rest.length() - mut_prefix))
            is_mut = true
        }
        return ValkyrieTypeNode {
            shape: Reference,
            inner: target,
            parameters: [],
            return_type: "",
            prefix_len: 1 as usize,
            mutable: is_mut
        }
    }
    if (trimmed.starts_with("micro(") || trimmed.starts_with("fn(")) && valkyrie_type_arrow_index(trimmed) > 0 {
        let arrow: i32 = valkyrie_type_arrow_index(trimmed)
        let mut prefix: usize = 3 as usize
        if trimmed.starts_with("micro(") {
            prefix = 6 as usize
        }
        let left: utf8 = trimmed.slice(0, arrow as usize).trim()
        let mut params: [utf8] = []
        if left.length() >= prefix + 1 {
            params = valkyrie_split_type_list(left.slice(prefix, left.length() - prefix - 1))
        }
        return ValkyrieTypeNode {
            shape: Function,
            inner: left,
            parameters: params,
            return_type: trimmed.slice(arrow as usize + 2, trimmed.length() - arrow as usize - 2).trim(),
            prefix_len: prefix,
            mutable: false
        }
    }
    if trimmed.length() >= 2 && trimmed.starts_with("(") && trimmed.ends_with(")") {
        let inside: utf8 = valkyrie_trim_type_text(trimmed.slice(1, trimmed.length() - 2))
        let mut parts: [utf8] = []
        if inside.length() > 0 {
            parts = valkyrie_split_type_list(inside)
        }
        return ValkyrieTypeNode {
            shape: Tuple,
            inner: inside,
            parameters: parts,
            return_type: "",
            prefix_len: 1 as usize,
            mutable: false
        }
    }
    if trimmed.length() >= 2 && (trimmed.starts_with("◇") || trimmed.starts_with("◆")) {
        let mut pointer_mut: bool = false
        if trimmed.starts_with("◆") {
            pointer_mut = true
        }
        return ValkyrieTypeNode {
            shape: Pointer,
            inner: valkyrie_trim_type_text(trimmed.slice(1, trimmed.length() - 1)),
            parameters: [],
            return_type: "",
            prefix_len: 1 as usize,
            mutable: pointer_mut
        }
    }
    if trimmed.length() >= 2 && trimmed.ends_with("?") {
        return ValkyrieTypeNode {
            shape: Optional,
            inner: valkyrie_trim_type_text(trimmed.slice(0, trimmed.length() - 1)),
            parameters: [],
            return_type: "",
            prefix_len: 0 as usize,
            mutable: false
        }
    }
    return ValkyrieTypeNode {
        shape: Nominal,
        inner: trimmed,
        parameters: [],
        return_type: "",
        prefix_len: 0 as usize,
        mutable: false
    }
}

# TypeShape 封闭枚举谓词：V 的 enums 不支持 `==`，所有"是否某形状"的布尔判定
# 统一经这些谓词，内部用 `match` 穷尽；消费方不再直接比较 `shape`，也不再持有整数。
micro valkyrie_node_is_nominal(node: ValkyrieTypeNode) -> bool {
    match node.shape {
        case Nominal:
            return true
        case _:
            return false
    }
}

micro valkyrie_node_is_array(node: ValkyrieTypeNode) -> bool {
    match node.shape {
        case Array:
            return true
        case _:
            return false
    }
}

micro valkyrie_node_is_reference(node: ValkyrieTypeNode) -> bool {
    match node.shape {
        case Reference:
            return true
        case _:
            return false
    }
}

micro valkyrie_node_is_function(node: ValkyrieTypeNode) -> bool {
    match node.shape {
        case Function:
            return true
        case _:
            return false
    }
}

micro valkyrie_node_is_tuple(node: ValkyrieTypeNode) -> bool {
    match node.shape {
        case Tuple:
            return true
        case _:
            return false
    }
}

micro valkyrie_node_is_pointer(node: ValkyrieTypeNode) -> bool {
    match node.shape {
        case Pointer:
            return true
        case _:
            return false
    }
}

micro valkyrie_node_is_optional(node: ValkyrieTypeNode) -> bool {
    match node.shape {
        case Optional:
            return true
        case _:
            return false
    }
}

# 原始指针类型：`◇T` 只读、`◆T` 可变。形状判定经分析器的驻留类型身份。

# 简单类型文本判定：仅含 ASCII 标识符/点号字符，不含任何需要规范化的结构记号。
# 对此类文本，`valkyrie_type_canonical(trim)` 恒等于 `trim`，可跳过递归规范化与字符串重建。
micro valkyrie_type_is_canonical_text(ty: utf8) -> bool {
    let bytes: usize = ty.byte_length()
    let mut index: usize = 0
    while index < bytes {
        let byte: u8 = ty.byte_at(index)
        if byte >= 0x80 as u8 {
            return false
        }
        if byte == 38 as u8 || byte == 40 as u8 || byte == 41 as u8
            || byte == 60 as u8 || byte == 62 as u8
            || byte == 91 as u8 || byte == 93 as u8
            || byte == 63 as u8 || byte == 44 as u8 {
            return false
        }
        index = index + 1
    }
    return true
}

# 顶层逗号判定：按字节扫描推进，避免逐码点切片带来的 O(n²) 成本。
micro valkyrie_type_has_top_level_comma(inner: utf8) -> bool {
    let bytes: usize = inner.byte_length()
    let mut depth: i32 = 0
    let mut byte_index: usize = 0
    while byte_index < bytes {
        let byte: u8 = inner.byte_at(byte_index)
        if byte == 60 as u8 || byte == 40 as u8 || byte == 91 as u8 {
            depth = depth + 1
        }
        else if byte == 62 as u8 || byte == 41 as u8 || byte == 93 as u8 {
            if depth > 0 {
                depth = depth - 1
            }
        }
        else if byte == 44 as u8 && depth == 0 {
            return true
        }
        else if byte == 0xE2 as u8 && byte_index + 2 < bytes
            && inner.byte_at(byte_index + 1) == 0x9F as u8 {
            let third: u8 = inner.byte_at(byte_index + 2)
            if third == 0xA8 as u8 {
                depth = depth + 1
            }
            else if third == 0xA9 as u8 {
                if depth > 0 {
                    depth = depth - 1
                }
            }
        }
        let width: usize = inner.char_width_at(byte_index)
        if width == 0 {
            byte_index = byte_index + 1
        }
        else {
            byte_index = byte_index + width
        }
    }
    return false
}

micro valkyrie_type_tuple_arity(ty: utf8) -> i32 {
    let trimmed: utf8 = valkyrie_trim_type_text(ty)
    if !trimmed.starts_with("(") || !trimmed.ends_with(")") || trimmed.length() < 3 {
        return -1
    }
    let inner: utf8 = trimmed.slice(1, trimmed.length() - 2).trim()
    if inner.length() == 0 {
        return 0
    }
    if !valkyrie_type_has_top_level_comma(inner) {
        return -1
    }
    let parts: [utf8] = valkyrie_split_type_list(inner)
    return parts.length() as i32
}

# 具名元组元素标签：仅识别顶层单冒号（排除 `::` 路径分隔），标签不是类型文本的一部分。
micro valkyrie_type_element_colon_index(text: utf8) -> i32 {
    let trimmed: utf8 = valkyrie_trim_type_text(text)
    let byte_length: usize = trimmed.byte_length()
    let mut byte_index: usize = 0
    let mut scalar_index: usize = 0
    while byte_index < byte_length {
        let byte: u8 = trimmed.byte_at(byte_index)
        if byte == 58 {
            if byte_index + 1 < byte_length && trimmed.byte_at(byte_index + 1) == 58 {
                byte_index = byte_index + 2
                scalar_index = scalar_index + 2
                continue
            }
            return scalar_index as i32
        }
        let width: usize = trimmed.char_width_at(byte_index)
        if width == 0 {
            byte_index = byte_index + 1
        }
        else {
            byte_index = byte_index + width
        }
        scalar_index = scalar_index + 1
    }
    return -1
}

micro valkyrie_type_element_label(part: utf8) -> utf8 {
    let trimmed: utf8 = valkyrie_trim_type_text(part)
    let colon: i32 = valkyrie_type_element_colon_index(trimmed)
    if colon <= 0 {
        return ""
    }
    return valkyrie_trim_type_text(trimmed.slice(0, colon as usize))
}

micro valkyrie_type_element_type(part: utf8) -> utf8 {
    let trimmed: utf8 = valkyrie_trim_type_text(part)
    let colon: i32 = valkyrie_type_element_colon_index(trimmed)
    if colon < 0 {
        return trimmed
    }
    if colon as usize + 1 >= trimmed.length() {
        return ""
    }
    return valkyrie_trim_type_text(trimmed.slice(colon as usize + 1, trimmed.length() - colon as usize - 1))
}

micro valkyrie_type_canonical(ty: utf8) -> utf8 {
    let trimmed: utf8 = valkyrie_trim_type_text(ty)
    if trimmed.length() == 0 {
        return trimmed
    }
    let structural: bool = trimmed.starts_with("[") || trimmed.starts_with("&") || trimmed.starts_with("(")
        || trimmed.starts_with("◇") || trimmed.starts_with("◆") || trimmed.starts_with("micro(")
        || trimmed.starts_with("fn(") || trimmed.ends_with("?")
    if !structural && !valkyrie_type_has_generic_args(trimmed) {
        return trimmed
    }
    let node: ValkyrieTypeNode = valkyrie_type_node(trimmed)
    if valkyrie_node_is_function(node) || valkyrie_node_is_optional(node) {
        return trimmed
    }
    if valkyrie_node_is_array(node) {
        return "[" ++ valkyrie_type_canonical(node.inner) ++ "]"
    }
    if valkyrie_node_is_reference(node) {
        if node.mutable {
            return "&mut " ++ valkyrie_type_canonical(node.inner)
        }
        return "&" ++ valkyrie_type_canonical(node.inner)
    }
    if valkyrie_node_is_pointer(node) {
        if node.mutable {
            return "◆" ++ valkyrie_type_canonical(node.inner)
        }
        return "◇" ++ valkyrie_type_canonical(node.inner)
    }
    if valkyrie_node_is_tuple(node) {
        if node.inner.length() == 0 {
            return "unit"
        }
        if !valkyrie_type_has_top_level_comma(node.inner) {
            return valkyrie_type_canonical(node.inner)
        }
        let parts: [utf8] = node.parameters
        let mut result: utf8 = "("
        let mut index: usize = 0
        while index < parts.length() {
            if index > 0 {
                result = result ++ ","
            }
            result = result ++ valkyrie_type_canonical(parts⁅index⁆)
            index = index + 1
        }
        if parts.length() == 1 {
            result = result ++ ","
        }
        result = result ++ ")"
        return result
    }
    let base: utf8 = valkyrie_type_base(trimmed)
    let args: [utf8] = valkyrie_type_arguments(trimmed)
    if args.length() > 0 {
        let mut result: utf8 = ""
        let mut index: usize = 0
        while index < args.length() {
            if index > 0 {
                result = result ++ ","
            }
            result = result ++ valkyrie_type_canonical(args⁅index⁆)
            index = index + 1
        }
        return base ++ "<" ++ result ++ ">"
    }
    return trimmed
}

micro valkyrie_type_is_tuple_type(ty: utf8) -> bool {
    return valkyrie_type_tuple_arity(ty) > 0
}

# ── 类型驻留：类型身份是 TypeId（ValkyrieTypeStore.records 下标）───────────
# 类型文本只在边界解析一次并驻留为结构记录；此后身份相等、子类型访问都走
# 记录与子 TypeId，不再从显示文本做前缀探测。

micro valkyrie_type_store_new() -> ValkyrieTypeStore {
    let mut records: ArrayList<ValkyrieTypeRecord> = ArrayList::new(16)
    return ValkyrieTypeStore {
        records: records,
        text_index: ValkyrieNameTable::new(16),
        buckets: ArrayList::new(0),
        next_entries: ArrayList::new(0)
    }
}

micro valkyrie_type_hash_mix(current: i64, value: i64) -> i64 {
    return (current * 31 + value) % 1048573
}

micro valkyrie_type_hash_text_hash(text: utf8) -> i64 {
    let length: usize = text.byte_length()
    let mut hash: i64 = 17
    let mut index: usize = 0
    while index < length {
        hash = valkyrie_type_hash_mix(hash, text.byte_at(index) as i64)
        index = index + 1
    }
    return hash
}

micro valkyrie_type_hash_constructor(current: i64, constructor: TypeConstructor) -> i64 {
    match constructor {
        case Nominal { name }:
            return valkyrie_type_hash_mix(current, valkyrie_type_hash_text_hash(name))
        case Reference { mutable }:
            let mut flag: i64 = 0
            if mutable {
                flag = 1
            }
            return valkyrie_type_hash_mix(current, 41 + flag)
        case Pointer { mutable }:
            let mut flag: i64 = 0
            if mutable {
                flag = 1
            }
            return valkyrie_type_hash_mix(current, 43 + flag)
        case Array:
            return valkyrie_type_hash_mix(current, 47)
        case Tuple:
            return valkyrie_type_hash_mix(current, 53)
        case Function:
            return valkyrie_type_hash_mix(current, 59)
        case Optional:
            return valkyrie_type_hash_mix(current, 61)
    }
}

micro valkyrie_type_store_record_hash(record: ValkyrieTypeRecord) -> i64 {
    let mut hash: i64 = valkyrie_type_hash_constructor(17, record.constructor)
    let mut child_index: usize = 0
    while child_index < record.children.length() {
        hash = valkyrie_type_hash_mix(hash, record.children⁅child_index⁆ as i64)
        child_index = child_index + 1
    }
    let mut label_index: usize = 0
    while label_index < record.labels.length() {
        hash = valkyrie_type_hash_mix(hash, valkyrie_type_hash_text_hash(record.labels⁅label_index⁆))
        label_index = label_index + 1
    }
    return hash
}

micro valkyrie_type_int_list_equal(left: [i32], right: [i32]) -> bool {
    if left.length() != right.length() {
        return false
    }
    let mut index: usize = 0
    while index < left.length() {
        if left⁅index⁆ != right⁅index⁆ {
            return false
        }
        index = index + 1
    }
    return true
}

micro valkyrie_type_constructor_equal(left: TypeConstructor, right: TypeConstructor) -> bool {
    match left {
        case Nominal { name }:
            let left_name: utf8 = name
            match right {
                case Nominal { name }:
                    return left_name == name
                case _:
                    return false
            }
        case Reference { mutable }:
            let left_mutable: bool = mutable
            match right {
                case Reference { mutable }:
                    return left_mutable == mutable
                case _:
                    return false
            }
        case Pointer { mutable }:
            let left_mutable: bool = mutable
            match right {
                case Pointer { mutable }:
                    return left_mutable == mutable
                case _:
                    return false
            }
        case Array:
            match right {
                case Array:
                    return true
                case _:
                    return false
            }
        case Tuple:
            match right {
                case Tuple:
                    return true
                case _:
                    return false
            }
        case Function:
            match right {
                case Function:
                    return true
                case _:
                    return false
            }
        case Optional:
            match right {
                case Optional:
                    return true
                case _:
                    return false
            }
    }
    return false
}

micro valkyrie_type_utf8_list_equal(left: [utf8], right: [utf8]) -> bool {
    if left.length() != right.length() {
        return false
    }
    let mut index: usize = 0
    while index < left.length() {
        if left⁅index⁆ != right⁅index⁆ {
            return false
        }
        index = index + 1
    }
    return true
}

micro valkyrie_type_record_equal(left: ValkyrieTypeRecord, right: ValkyrieTypeRecord) -> bool {
    if !valkyrie_type_constructor_equal(left.constructor, right.constructor) {
        return false
    }
    if !valkyrie_type_utf8_list_equal(left.labels, right.labels) {
        return false
    }
    return valkyrie_type_int_list_equal(left.children, right.children)
}

# 驻留一段类型文本，返回 TypeId。解析边界仅构造语法树，随后递归驻留子类型；
# 名义类型同时驻留泛型实参，元组驻留元素标签与类型；显示文本只作显示，不参与相等。
private micro valkyrie_type_store_bucket_count() -> usize { return 8192 }

micro valkyrie_type_store_intern(mut store: ValkyrieTypeStore, text: utf8) -> i32 {
    let display_text: utf8 = valkyrie_trim_type_text(text)
    let cached: i64 = store.text_index.lookup(display_text)
    if cached >= 0 {
        return cached as i32
    }
    let node: ValkyrieTypeNode = valkyrie_type_node(text)
    let mut constructor: TypeConstructor = Nominal { name: node.inner }
    let mut children: ArrayList<i32> = ArrayList::new(4)
    let mut labels: ArrayList<utf8> = ArrayList::new(0)
    if valkyrie_node_is_array(node) {
        constructor = Array
        children.push(valkyrie_type_store_intern(store, node.inner))
    }
    else if valkyrie_node_is_reference(node) {
        constructor = Reference { mutable: node.mutable }
        children.push(valkyrie_type_store_intern(store, node.inner))
    }
    else if valkyrie_node_is_pointer(node) {
        constructor = Pointer { mutable: node.mutable }
        children.push(valkyrie_type_store_intern(store, node.inner))
    }
    else if valkyrie_node_is_optional(node) {
        constructor = Optional
        children.push(valkyrie_type_store_intern(store, node.inner))
    }
    else if valkyrie_node_is_function(node) {
        constructor = Function
        let mut parameter_index: usize = 0
        while parameter_index < node.parameters.length() {
            children.push(valkyrie_type_store_intern(store, node.parameters⁅parameter_index⁆))
            parameter_index = parameter_index + 1
        }
        children.push(valkyrie_type_store_intern(store, node.return_type))
    }
    else if valkyrie_node_is_tuple(node) {
        constructor = Tuple
        let mut part_index: usize = 0
        while part_index < node.parameters.length() {
            let part: utf8 = node.parameters⁅part_index⁆
            labels.push(valkyrie_type_element_label(part))
            children.push(valkyrie_type_store_intern(store, valkyrie_type_element_type(part)))
            part_index = part_index + 1
        }
    }
    else {
        let base_name: utf8 = valkyrie_type_base(display_text)
        let generic_args: [utf8] = valkyrie_type_arguments(display_text)
        constructor = Nominal { name: base_name }
        let mut arg_index: usize = 0
        while arg_index < generic_args.length() {
            children.push(valkyrie_type_store_intern(store, generic_args⁅arg_index⁆))
            arg_index = arg_index + 1
        }
    }
    let record: ValkyrieTypeRecord = ValkyrieTypeRecord {
        constructor: constructor,
        children: children.to_array(),
        labels: labels.to_array(),
        display: display_text
    }
    let bucket_count: usize = valkyrie_type_store_bucket_count()
    if store.buckets.length() == 0 {
        let mut slot: usize = 0
        while slot < bucket_count {
            store.buckets.push(-1)
            slot = slot + 1
        }
    }
    let record_hash: i64 = valkyrie_type_store_record_hash(record)
    let bucket: usize = (record_hash % (bucket_count as i64)) as usize
    let mut entry: i64 = store.buckets⁅bucket⁆
    while entry >= 0 {
        let record_index: usize = entry as usize
        let existing: ValkyrieTypeRecord = store.records⁅record_index⁆
        if valkyrie_type_record_equal(existing, record) {
            store.text_index = store.text_index.insert(display_text, record_index as i64)
            return record_index as i32
        }
        entry = store.next_entries⁅record_index⁆
    }
    let stored_index: usize = store.records.length()
    store.records.push(record)
    store.next_entries.push(store.buckets⁅bucket⁆)
    store.buckets⁅bucket⁆ = stored_index as i64
    let stored_id: i32 = stored_index as i32
    store.text_index = store.text_index.insert(display_text, stored_id as i64)
    return stored_id
}

micro valkyrie_type_store_constructor(store: ValkyrieTypeStore, type_id: i32) -> TypeConstructor {
    return store.records⁅type_id as usize⁆.constructor
}

micro valkyrie_type_store_children(store: ValkyrieTypeStore, type_id: i32) -> [i32] {
    return store.records⁅type_id as usize⁆.children
}

# ── 类型驻留访问器：形状与子类型都从 TypeId 的 TypeConstructor 取 ──────────

micro valkyrie_type_store_display(store: ValkyrieTypeStore, type_id: i32) -> utf8 {
    return store.records⁅type_id as usize⁆.display
}

micro valkyrie_type_store_child_count(store: ValkyrieTypeStore, type_id: i32) -> usize {
    return store.records⁅type_id as usize⁆.children.length()
}

# 子类型显示文本：仅用于递归比较与诊断显示，类型身份仍是子 TypeId。
micro valkyrie_type_store_child_text(store: ValkyrieTypeStore, type_id: i32, index: usize) -> utf8 {
    let children: [i32] = store.records⁅type_id as usize⁆.children
    if index >= children.length() {
        return ""
    }
    let child_id: i32 = children⁅index⁆
    return store.records⁅child_id as usize⁆.display
}

micro valkyrie_type_store_mutable(store: ValkyrieTypeStore, type_id: i32) -> bool {
    let constructor: TypeConstructor = store.records⁅type_id as usize⁆.constructor
    match constructor {
        case Reference { mutable }:
            return mutable
        case Pointer { mutable }:
            return mutable
        case _:
            return false
    }
}

# TypeConstructor 封闭判定：形状由构造子得出，不再由显示文本前缀探测。
micro valkyrie_constructor_is_nominal(constructor: TypeConstructor) -> bool {
    match constructor {
        case Nominal { name }:
            return true
        case _:
            return false
    }
}

micro valkyrie_constructor_is_array(constructor: TypeConstructor) -> bool {
    match constructor {
        case Array:
            return true
        case _:
            return false
    }
}

micro valkyrie_constructor_is_reference(constructor: TypeConstructor) -> bool {
    match constructor {
        case Reference { mutable }:
            return true
        case _:
            return false
    }
}

micro valkyrie_constructor_is_pointer(constructor: TypeConstructor) -> bool {
    match constructor {
        case Pointer { mutable }:
            return true
        case _:
            return false
    }
}

micro valkyrie_constructor_is_function(constructor: TypeConstructor) -> bool {
    match constructor {
        case Function:
            return true
        case _:
            return false
    }
}

micro valkyrie_constructor_is_tuple(constructor: TypeConstructor) -> bool {
    match constructor {
        case Tuple:
            return true
        case _:
            return false
    }
}

micro valkyrie_constructor_is_optional(constructor: TypeConstructor) -> bool {
    match constructor {
        case Optional:
            return true
        case _:
            return false
    }
}

