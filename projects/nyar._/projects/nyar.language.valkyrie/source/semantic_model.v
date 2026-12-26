namespace nyar.language.valkyrie;

using nyar.language.valkyrie;

using std.collection::{ArrayList};
using std.data.text.valkyrie;
using nyar.language.valkyrie.hir;

# Valkyrie 语义分析：跨包符号绑定、泛型实例化、类型检查与 HIR 构造。
# 每个失败仅记录首个诊断；调用方按 stage 判断失败归因。

structure ValkyriePackageEdge {
    from_id: utf8
    to_id: utf8
}

# 主机合同提供者：候选收集、目标决议、成功绑定三责分离（07 §2/§3）。
# 收集期只登记「合同声明→实现声明」关系及来源，绝不选胜者：同一合同可有
# Windows/Linux/Wasm/OVM 等多个合法实现，是否冲突取决于同一次目标查询是否同时
# 适用两个以上不同候选，故冲突判定属决议阶段，不属于收集阶段。contract 与
# implementation 为声明表下标（纯数组下标，非状态哨兵），仅在已确证存在该候选时出现；
# 冲突诊断的来源位置由 implementation 反查声明取得，不在候选表重复存 Span。
structure ProviderCandidate {
    contract: i32
    implementation: i32
}

# 成功绑定记录：决议选中唯一候选后落账。
structure ProviderBinding {
    contract: i32
    candidate: i32
    implementation: i32
}

# 冲突集：至少两个不同适用候选时由决议创建，保留全部冲突候选及其来源以供诊断定位。
structure ProviderConflictSet {
    contract: i32
    candidates: [i32]
}

# 提供方决议结果：一次有效查询的三种互斥结局，各持不同载荷。NoCandidate 不携带任何
# 绑定字段，消费者必须对 unite 穷尽 match、仅在 Selected 分支取出绑定引用。
# binding 与 candidates 分别为成功绑定表与冲突集表的数组下标，仅存在于携带它们的变体之内，
# 不存在「冲突却仍带单一 provider」「未绑定却带伪 provider」一类的非法状态组合，
# 该类状态无法经由本联合类型构造。种子 tuple-variant 语法（Selected(binding: T)）尚未落地，
# 此处以种子已支持的具名载荷变体表达同一代数结构，不改动模型语义、不回退整数。
unite ProviderResolution {
    NoCandidate
    [constructor]
    Selected { binding: i32 }
    [constructor]
    Ambiguous { candidates: i32 }
}

structure ValkyrieFunctionSymbol {
    symbol: utf8
    package_name: utf8
    namespace_name: utf8
    owner_type: utf8
    name: utf8
    module_index: usize
    function_index: usize
    param_names: [utf8]
    param_types: [utf8]
    return_type: utf8
    type_parameters: [utf8]
    is_private: bool
    is_exported: bool
    has_self: bool
    # 声明身份：全局符号表下标（01 §4.17）。`module_index + function_index` 是可重排稳定来源，
    # 符号表下标供调用点直引；合成与临时拷贝符号继承来源声明的身份。
    declaration_id: i32
    # 提供者目标操作：登记期把目标适配器源码标注 `[x86_64_operator("<目标>")]` 的
    # 作者拼写一次性解析为结构化操作并缓存。HIR/MIR 只读此字段，不再按名反查属性。
    # 非提供者函数恒为 NoProvider；拷贝与特化符号继承来源的解析结果。
    provider_operation: ProviderOperation
}

structure ValkyrieLocal {
    name: utf8
    ty: utf8
    is_mutable: bool
}

structure ValkyrieModuleAnnotation {
    expr_types: [utf8]
    # 调用点选中的声明身份（符号表下标）；-1 表示合成操作或未选中声明。
    call_declarations: [i32]
    # 合成调用的结构化操作：绑定期由已判定的类别变体一次性结算（不再经伪符号文本回填）。
    call_synthetic: [ProviderOperation]
    variant_types: [utf8]
    variant_names: [utf8]
    pattern_types: [utf8]
    method_receivers: [i32]
}

structure ValkyriePatternLayout {
    ok: bool
    message: utf8
    field_names: [utf8]
    binding_types: [utf8]
}

structure ValkyrieCandidateMatch {
    ok: bool
    return_type: utf8
    expected_types: [utf8]
    # 候选匹配是否依赖数组容器强制转换（ArrayList/List/Array 充当 [T]）。
    # 选择重载时精确匹配优先，两侧同精度才报歧义。
    coerced: bool
}

structure ValkyrieBindOutcome {
    ok: bool
    bindings: [utf8]
    expected: utf8
    coerced: bool
}

structure ValkyrieBoundMap {
    params: [utf8]
    args: [utf8]
}

# trait 实现索引项：所有者键到模块与实现位置的映射，避免派发时全模块扫描。
structure ValkyrieTraitImplIndexEntry {
    module_index: usize
    impl_index: usize
}

# 变体索引项：变体名到所属联合与变体位置的映射，避免变体构造全模块扫描。
structure ValkyrieVariantIndexEntry {
    name: utf8
    module_index: usize
    unite_index: usize
    variant_index: usize
}

# 类型声明索引项：短名到模块与声明位置的映射，避免类型查找全模块扫描。
# kind：0 结构体、1 联合、2 枚举、3 flags、4 trait。
structure ValkyrieTypeIndexEntry {
    name: utf8
    module_index: usize
    kind: TypeDeclarationKind
    decl_index: usize
}

# 类型索引条目的声明类别：结构体、余类型、枚举、标志、约束。
# 用封闭枚举替代 0–4 魔法数字；判定经下方 match 谓词，不用 == 比较枚举。
enums TypeDeclarationKind {
    Structure
    Unite
    Enum
    Flag
    Trait
}

micro type_declaration_is_structure(kind: TypeDeclarationKind) -> bool {
    match kind {
        case Structure:
            return true
        case _:
            return false
    }
}

micro type_declaration_is_unite(kind: TypeDeclarationKind) -> bool {
    match kind {
        case Unite:
            return true
        case _:
            return false
    }
}

micro type_declaration_is_enum(kind: TypeDeclarationKind) -> bool {
    match kind {
        case Enum:
            return true
        case _:
            return false
    }
}

micro type_declaration_is_flag(kind: TypeDeclarationKind) -> bool {
    match kind {
        case Flag:
            return true
        case _:
            return false
    }
}

micro type_declaration_is_trait(kind: TypeDeclarationKind) -> bool {
    match kind {
        case Trait:
            return true
        case _:
            return false
    }
}

# 自举 primitive 身份表项：规范身份来自声明上的 `[primitive("...")]`，
# 声明身份由声明所在命名空间与实际名字构成，二者登记时逐一校验一致。
structure ValkyriePrimitiveEntry {
    identity: utf8
    declaration_key: utf8
    name: utf8
    kind: i32
}

# 类型结构形状：名义、数组、引用、函数、元组/分组、原始指针、可选七种封闭分类。
# 取代旧 `kind: i32`（0=名义，1=数组，2=引用，3=函数，4=元组，5=原始指针，6=可选）的
# 魔法数字编码；消费方不得再按整数分派，只能经 `valkyrie_node_is_*` 谓词或 `match` 判定。
enums TypeShape {
    Nominal
    Array
    Reference
    Function
    Tuple
    Pointer
    Optional
}

# 类型结构节点：数组/引用/函数/元组/原始指针/可选在语法边界一次性构造，
# 调用方读取 shape、inner、parameters、return_type 与 prefix_len，不再自行切分类型文本。
structure ValkyrieTypeNode {
    shape: TypeShape
    inner: utf8
    parameters: [utf8]
    return_type: utf8
    prefix_len: usize
    mutable: bool
}

# 类型构造子：类型的结构身份。承载不同载荷的分类用 unite 表达
# （引用/指针带可变性，名义带名称）；无载荷分类用封闭变体。
# 取代“从显示文本 starts_with 前缀重新推断结构”的反解析。
unite TypeConstructor {
    [constructor]
    Nominal { name: utf8 }
    [constructor]
    Reference { mutable: bool }
    [constructor]
    Pointer { mutable: bool }
    Array
    Tuple
    Function
    Optional
}

# 驻留类型记录：子类型按 TypeId（records 下标）引用，display 只用于显示与诊断，
# 不参与身份相等、替换与缓存键。
structure ValkyrieTypeRecord {
    constructor: TypeConstructor
    children: [i32]
    display: utf8
}

# 类型驻留表：类型身份是记录下标 TypeId，显示文本不是身份。
structure ValkyrieTypeStore {
    records: ArrayList<ValkyrieTypeRecord>
}

# 有效导入索引项：每个文件的 `using` 导入在收集阶段规范化一次，
# 保留目标路径、别名/短名与选择集，候选可见性查询直接按索引命中，
# 不再为每个候选重扫导入并重复替换、切分路径文本。
structure ValkyrieImportIndexEntry {
    path: utf8
    short_name: utf8
    glob: bool
    bindings: [utf8]
}

# 约束证据：泛型形参在声明 type_parameters 中的位置 + 约束 trait。
# 形参按位置引用；trait 名义身份尚未结构化（仍为文本），属名义层待翻项。
structure ValkyrieConstraintEvidence {
    parameter_index: i32
    trait_name: utf8
}

# 泛型特化证据记录：实例符号、来源符号、泛型实参与约束证据、候选实现。
structure ValkyrieSpecializationRecord {
    symbol: utf8
    source_symbol: utf8
    owner_params: [utf8]
    owner_args: [utf8]
    receiver_type: utf8
    type_parameters: [utf8]
    constraints: [ValkyrieConstraintEvidence]
    candidate_symbol: utf8
}

# 简单开放寻址名称表：把符号收集里的线性查找降为均摊 O(1)。
structure ValkyrieNameTable {
    keys: [utf8]
    values: [i64]
    capacity: usize
}

imply ValkyrieNameTable {
    micro new(hint: usize) -> Self {
        let mut capacity: usize = 16
        while capacity < hint * 2 + 8 {
            capacity = capacity * 2
        }
        let mut keys: ArrayList<utf8> = ArrayList::new(capacity)
        let mut values: ArrayList<i64> = ArrayList::new(capacity)
        let mut index: usize = 0
        while index < capacity {
            keys.push("")
            values.push(-1)
            index = index + 1
        }
        return ValkyrieNameTable {
            keys: keys.to_array(),
            values: values.to_array(),
            capacity: capacity
        }
    }

    micro hash_key(text: utf8) -> usize {
        let length: usize = text.byte_length()
        let mut hash: usize = 2166136261
        let mut index: usize = 0
        while index < length {
            hash = hash ^ (text.byte_at(index) as usize)
            hash = hash * 16777619
            index = index + 1
        }
        return hash
    }

    micro lookup(self, key: utf8) -> i64 {
        let mut slot: usize = ValkyrieNameTable::hash_key(key) % self.capacity
        let mut probes: usize = 0
        while probes < self.capacity {
            let current: utf8 = self.keys⁅slot⁆
            if current.length() == 0 {
                return -1
            }
            if current == key {
                return self.values⁅slot⁆
            }
            slot = (slot + 1) % self.capacity
            probes = probes + 1
        }
        return -1
    }

    micro insert(self, key: utf8, value: i64) -> Self {
        let mut slot: usize = ValkyrieNameTable::hash_key(key) % self.capacity
        let mut probes: usize = 0
        while probes < self.capacity {
            let current: utf8 = self.keys⁅slot⁆
            if current.length() == 0 || current == key {
                self.keys⁅slot⁆ = key
                self.values⁅slot⁆ = value
                return self
            }
            slot = (slot + 1) % self.capacity
            probes = probes + 1
        }
        # 表满：容量翻倍后重新散列。
        let mut grown: ValkyrieNameTable = ValkyrieNameTable::new(self.capacity)
        let mut index: usize = 0
        while index < self.capacity {
            let existing_key: utf8 = self.keys⁅index⁆
            if existing_key.length() > 0 {
                grown = grown.insert(existing_key, self.values⁅index⁆)
            }
            index = index + 1
        }
        return grown.insert(key, value)
    }
}

micro valkan_string_list_contains(items: [utf8], value: utf8) -> bool {
    let mut index: usize = 0
    while index < items.length() {
        if items⁅index⁆ == value {
            return true
        }
        index = index + 1
    }
    return false
}

micro valkan_string_list_index(items: [utf8], value: utf8) -> i32 {
    let mut index: usize = 0
    while index < items.length() {
        if items⁅index⁆ == value {
            return index as i32
        }
        index = index + 1
    }
    return -1
}

# 可变长文本列表中的查找：与 valkan_string_list_index 语义一致但无需转数组。
micro valkan_text_list_index(items: ArrayList<utf8>, value: utf8) -> i32 {
    let mut index: usize = 0
    while index < items.length() {
        if items.get((index + 1) as isize).unwrap() == value {
            return index as i32
        }
        index = index + 1
    }
    return -1
}

micro valkan_empty_strings(count: usize) -> [utf8] {
    let mut result: ArrayList<utf8> = ArrayList::new(count)
    let mut index: usize = 0
    while index < count {
        result.push("")
        index = index + 1
    }
    return result.to_array()
}

micro valkan_filled_i32(count: usize, value: i32) -> [i32] {
    let mut result: ArrayList<i32> = ArrayList::new(count)
    let mut index: usize = 0
    while index < count {
        result.push(value)
        index = index + 1
    }
    return result.to_array()
}


micro valkyrie_strip_mut_prefix(ty: utf8) -> utf8 {
    let text: utf8 = valkyrie_trim_type_text(ty)
    let mut_prefix: usize = valkyrie_type_mut_keyword_length(text)
    if mut_prefix > 0 {
        let rest: utf8 = valkyrie_trim_type_text(text.slice(mut_prefix, text.length() - mut_prefix))
        if rest.length() > 0 {
            return rest
        }
    }
    return text
}

micro valkyrie_type_base(ty: utf8) -> utf8 {
    return valkyrie_type_base_without_whitespace(valkyrie_trim_type_text(ty))
}

# The caller has already removed whitespace from this type spelling.
micro valkyrie_type_base_without_whitespace(text: utf8) -> utf8 {
    let byte_length: usize = text.byte_length()
    let mut byte_index: usize = 0
    let mut scalar_index: usize = 0
    while byte_index < byte_length {
        let byte: u8 = text.byte_at(byte_index)
        if byte == 60 {
            return text.slice(0, scalar_index)
        }
        if byte == 0xE2 && byte_index + 2 < byte_length
            && text.byte_at(byte_index + 1) == 0x9F && text.byte_at(byte_index + 2) == 0xA8 {
            return text.slice(0, scalar_index)
        }
        if byte < 0x80 {
            byte_index = byte_index + 1
            scalar_index = scalar_index + 1
            continue
        }
        let width: usize = text.char_width_at(byte_index)
        if width == 0 {
            byte_index = byte_index + 1
        }
        else {
            byte_index = byte_index + width
        }
        scalar_index = scalar_index + 1
    }
    return text
}

# 顶层函数类型箭头：按括号深度扫描，`->` 视为整体 token，嵌套签名内的箭头不参与。
micro valkyrie_type_arrow_index(ty: utf8) -> i32 {
    let byte_length: usize = ty.byte_length()
    let mut byte_index: usize = 0
    let mut scalar_index: usize = 0
    let mut depth: i32 = 0
    while byte_index < byte_length {
        let byte: u8 = ty.byte_at(byte_index)
        if byte == 45 && byte_index + 1 < byte_length && ty.byte_at(byte_index + 1) == 62 {
            if depth == 0 {
                return scalar_index as i32
            }
            byte_index = byte_index + 2
            scalar_index = scalar_index + 2
            continue
        }
        if byte == 40 || byte == 91 || byte == 60 {
            depth = depth + 1
        }
        else if byte == 41 || byte == 93 || byte == 62 {
            if depth > 0 {
                depth = depth - 1
            }
        }
        else if byte == 0xE2 && byte_index + 2 < byte_length && ty.byte_at(byte_index + 1) == 0x9F {
            let third: u8 = ty.byte_at(byte_index + 2)
            if third == 0xA8 {
                depth = depth + 1
            }
            else if third == 0xA9 {
                if depth > 0 {
                    depth = depth - 1
                }
            }
        }
        let width: usize = ty.char_width_at(byte_index)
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

micro valkyrie_type_generic_first_arg(ty: utf8) -> utf8 {
    let text: utf8 = valkyrie_trim_type_text(ty)
    let byte_length: usize = text.byte_length()
    let mut byte_index: usize = 0
    let mut scalar_index: usize = 0
    let mut open_scalar: i32 = -1
    let mut open_byte: usize = 0
    while byte_index < byte_length {
        let byte: u8 = text.byte_at(byte_index)
        let is_open: bool = byte == 60
            || (byte == 0xE2 && byte_index + 2 < byte_length
                && text.byte_at(byte_index + 1) == 0x9F && text.byte_at(byte_index + 2) == 0xA8)
        if is_open {
            open_scalar = scalar_index as i32
            open_byte = byte_index
            break
        }
        let width: usize = text.char_width_at(byte_index)
        if width == 0 {
            byte_index = byte_index + 1
        }
        else {
            byte_index = byte_index + width
        }
        scalar_index = scalar_index + 1
    }
    if open_scalar < 0 {
        return ""
    }
    let start_scalar: usize = open_scalar as usize + 1
    let mut depth: i32 = 0
    let mut cursor_byte: usize = open_byte
    let mut cursor_scalar: usize = open_scalar as usize
    let mut stop_scalar: i32 = -1
    while cursor_byte < byte_length {
        let byte: u8 = text.byte_at(cursor_byte)
        let is_open: bool = byte == 60 || byte == 91 || byte == 40
            || (byte == 0xE2 && cursor_byte + 2 < byte_length
                && text.byte_at(cursor_byte + 1) == 0x9F && text.byte_at(cursor_byte + 2) == 0xA8)
        let is_close: bool = byte == 62 || byte == 93 || byte == 41
            || (byte == 0xE2 && cursor_byte + 2 < byte_length
                && text.byte_at(cursor_byte + 1) == 0x9F && text.byte_at(cursor_byte + 2) == 0xA9)
        if is_open {
            depth = depth + 1
        }
        else if is_close {
            if depth == 1 {
                stop_scalar = cursor_scalar as i32
                break
            }
            depth = depth - 1
        }
        else if byte == 44 && depth == 1 {
            stop_scalar = cursor_scalar as i32
            break
        }
        let width: usize = text.char_width_at(cursor_byte)
        if width == 0 {
            cursor_byte = cursor_byte + 1
        }
        else {
            cursor_byte = cursor_byte + width
        }
        cursor_scalar = cursor_scalar + 1
    }
    if stop_scalar < 0 || stop_scalar as usize <= start_scalar {
        return ""
    }
    return text.slice(start_scalar, stop_scalar as usize - start_scalar).trim()
}

micro valkyrie_type_last_segment(name: utf8) -> utf8 {
    let byte_length: usize = name.byte_length()
    if byte_length == 0 {
        return name
    }
    let mut byte_index: usize = 0
    let mut scalar_index: usize = 0
    let mut segment_start: usize = 0
    let mut found: bool = false
    let mut last_start: usize = 0
    let mut last_count: usize = 0
    while byte_index < byte_length {
        let byte: u8 = name.byte_at(byte_index)
        let mut separator: usize = 0
        if byte == 46 {
            separator = 1
        }
        else if byte == 58 && byte_index + 1 < byte_length && name.byte_at(byte_index + 1) == 58 {
            separator = 2
        }
        if separator > 0 {
            if scalar_index > segment_start {
                found = true
                last_start = segment_start
                last_count = scalar_index - segment_start
            }
            byte_index = byte_index + separator
            scalar_index = scalar_index + separator
            segment_start = scalar_index
        }
        else if byte < 0x80 {
            byte_index = byte_index + 1
            scalar_index = scalar_index + 1
        }
        else {
            let width: usize = name.char_width_at(byte_index)
            if width == 0 {
                byte_index = byte_index + 1
            }
            else {
                byte_index = byte_index + width
            }
            scalar_index = scalar_index + 1
        }
    }
    if scalar_index > segment_start {
        found = true
        last_start = segment_start
        last_count = scalar_index - segment_start
    }
    if !found {
        if name.contains("::") {
            return name.replace("::", ".")
        }
        return name
    }
    if last_start == 0 && last_count == scalar_index {
        return name
    }
    return name.slice(last_start, last_count)
}

# 最后一个 `.` 的码点下标：按字节扫描，避免逐码点切片带来的重复整串扫描。
micro valkyrie_last_separator_index(text: utf8) -> i32 {
    let bytes: usize = text.byte_length()
    let mut last: i32 = -1
    let mut byte_index: usize = 0
    let mut scalar_index: usize = 0
    while byte_index < bytes {
        if text.byte_at(byte_index) == 46 as u8 {
            last = scalar_index as i32
        }
        let width: usize = text.char_width_at(byte_index)
        if width == 0 {
            byte_index = byte_index + 1
        }
        else {
            byte_index = byte_index + width
        }
        scalar_index = scalar_index + 1
    }
    return last
}

# 命名空间路径的父路径：截到最后一个 `.` 或 `::` 分隔符之前，无分隔符时返回空串。
micro valkyrie_namespace_parent(path: utf8) -> utf8 {
    let bytes: usize = path.byte_length()
    let mut byte_index: usize = 0
    let mut scalar_index: usize = 0
    let mut cut_scalar: i32 = -1
    while byte_index < bytes {
        let c: u8 = path.byte_at(byte_index)
        if c == 46 as u8 {
            cut_scalar = scalar_index as i32
            byte_index = byte_index + 1
            scalar_index = scalar_index + 1
        }
        else if c == 58 as u8 && byte_index + 1 < bytes && path.byte_at(byte_index + 1) == 58 as u8 {
            cut_scalar = scalar_index as i32
            byte_index = byte_index + 2
            scalar_index = scalar_index + 2
        }
        else {
            let width: usize = path.char_width_at(byte_index)
            if width == 0 {
                byte_index = byte_index + 1
            }
            else {
                byte_index = byte_index + width
            }
            scalar_index = scalar_index + 1
        }
    }
    if cut_scalar <= 0 {
        return ""
    }
    return path.slice(0, cut_scalar as usize)
}

micro valkyrie_generic_inner(ty: utf8) -> utf8 {
    let trimmed: utf8 = valkyrie_trim_type_text(ty)
    let byte_length: usize = trimmed.byte_length()
    let mut byte_index: usize = 0
    let mut scalar_index: usize = 0
    let mut open_scalar: i32 = -1
    let mut open_byte: usize = 0
    while byte_index < byte_length {
        let byte: u8 = trimmed.byte_at(byte_index)
        let is_open: bool = byte == 60
            || (byte == 0xE2 && byte_index + 2 < byte_length
                && trimmed.byte_at(byte_index + 1) == 0x9F && trimmed.byte_at(byte_index + 2) == 0xA8)
        if is_open {
            open_scalar = scalar_index as i32
            open_byte = byte_index
            break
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
    if open_scalar < 0 {
        return ""
    }
    let mut depth: i32 = 0
    let mut cursor_byte: usize = open_byte
    let mut cursor_scalar: usize = open_scalar as usize
    while cursor_byte < byte_length {
        let byte: u8 = trimmed.byte_at(cursor_byte)
        let is_open: bool = byte == 60
            || (byte == 0xE2 && cursor_byte + 2 < byte_length
                && trimmed.byte_at(cursor_byte + 1) == 0x9F && trimmed.byte_at(cursor_byte + 2) == 0xA8)
        let is_close: bool = byte == 62
            || (byte == 0xE2 && cursor_byte + 2 < byte_length
                && trimmed.byte_at(cursor_byte + 1) == 0x9F && trimmed.byte_at(cursor_byte + 2) == 0xA9)
        if is_open {
            depth = depth + 1
        }
        else if is_close {
            depth = depth - 1
            if depth == 0 {
                return trimmed.slice(open_scalar as usize + 1, cursor_scalar - open_scalar as usize - 1)
            }
        }
        let width: usize = trimmed.char_width_at(cursor_byte)
        if width == 0 {
            cursor_byte = cursor_byte + 1
        }
        else {
            cursor_byte = cursor_byte + width
        }
        cursor_scalar = cursor_scalar + 1
    }
    return ""
}

micro valkyrie_split_type_list(inner: utf8) -> [utf8] {
    let mut result: ArrayList<utf8> = ArrayList::new(2)
    let byte_length: usize = inner.byte_length()
    if byte_length == 0 {
        return result.to_array()
    }
    let mut depth: i32 = 0
    let mut start: usize = 0
    let mut byte_index: usize = 0
    let mut scalar_index: usize = 0
    while byte_index < byte_length {
        let byte: u8 = inner.byte_at(byte_index)
        let mut is_open: bool = byte == 60 || byte == 40 || byte == 91
        let mut is_close: bool = byte == 62 || byte == 41 || byte == 93
        if byte == 0xE2 && byte_index + 2 < byte_length && inner.byte_at(byte_index + 1) == 0x9F {
            let third: u8 = inner.byte_at(byte_index + 2)
            if third == 0xA8 {
                is_open = true
            }
            else if third == 0xA9 {
                is_close = true
            }
        }
        if is_open {
            depth = depth + 1
        }
        else if is_close {
            if depth > 0 {
                depth = depth - 1
            }
        }
        else if byte == 44 && depth == 0 {
            let part: utf8 = inner.slice(start, scalar_index - start).trim()
            if part.length() > 0 {
                result.push(part)
            }
            start = scalar_index + 1
        }
        let width: usize = inner.char_width_at(byte_index)
        if width == 0 {
            byte_index = byte_index + 1
        }
        else {
            byte_index = byte_index + width
        }
        scalar_index = scalar_index + 1
    }
    if scalar_index > start {
        let tail: utf8 = inner.slice(start, scalar_index - start).trim()
        if tail.length() > 0 {
            result.push(tail)
        }
    }
    return result.to_array()
}


# 顶层 trait 约束拆分：按顶层 `&` 分段并跳过嵌套泛型内的分隔符。
# 按字节扫描推进，避免逐码点切片导致的重复整串扫描。
micro valkyrie_split_trait_bounds(trait_name: utf8) -> [utf8] {
    let mut result: ArrayList<utf8> = ArrayList::new(2)
    let bytes: usize = trait_name.byte_length()
    let mut start_scalar: usize = 0
    let mut depth: i32 = 0
    let mut byte_index: usize = 0
    let mut scalar_index: usize = 0
    while byte_index <= bytes {
        let at_end: bool = byte_index == bytes
        let mut is_open: bool = false
        let mut is_close: bool = false
        let mut is_separator: bool = false
        if !at_end {
            let byte: u8 = trait_name.byte_at(byte_index)
            if byte == 60 as u8 {
                is_open = true
            }
            else if byte == 62 as u8 {
                is_close = true
            }
            else if byte == 38 as u8 && depth == 0 {
                is_separator = true
            }
            else if byte == 0xE2 as u8 && byte_index + 2 < bytes
                && trait_name.byte_at(byte_index + 1) == 0x9F as u8 {
                let third: u8 = trait_name.byte_at(byte_index + 2)
                if third == 0xA8 as u8 {
                    is_open = true
                }
                else if third == 0xA9 as u8 {
                    is_close = true
                }
            }
        }
        if !at_end && is_open {
            depth = depth + 1
        }
        else if !at_end && is_close {
            if depth > 0 {
                depth = depth - 1
            }
        }
        else if at_end || is_separator {
            if scalar_index > start_scalar {
                let segment: utf8 = trait_name.slice(start_scalar, scalar_index - start_scalar).trim()
                if segment.length() > 0 {
                    result.push(segment)
                }
            }
            start_scalar = scalar_index + 1
        }
        if at_end {
            break
        }
        if !at_end {
            let width: usize = trait_name.char_width_at(byte_index)
            if width == 0 {
                byte_index = byte_index + 1
            }
            else {
                byte_index = byte_index + width
            }
            scalar_index = scalar_index + 1
        }
    }
    return result.to_array()
}

# 关联类型绑定 `Name=Type` 中 `=` 的码点下标；无绑定时返回 -1。按字节扫描不切片。
micro valkyrie_type_binding_equals_index(text: utf8) -> i32 {
    let bytes: usize = text.byte_length()
    let mut byte_index: usize = 0
    let mut scalar_index: usize = 0
    while byte_index < bytes {
        if text.byte_at(byte_index) == 61 as u8 {
            return scalar_index as i32
        }
        let width: usize = text.char_width_at(byte_index)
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

# 判断类型文本是否按标识符边界引用了给定名称（类型形参名）。
micro valkyrie_type_references_name(ty: utf8, name: utf8) -> bool {
    let target: usize = name.byte_length()
    if target == 0 {
        return false
    }
    let byte_length: usize = ty.byte_length()
    let mut byte_index: usize = 0
    let mut scalar_index: usize = 0
    let mut run_start_scalar: i32 = -1
    let mut run_start_byte: usize = 0
    while byte_index <= byte_length {
        let mut is_part: bool = false
        let mut is_start: bool = false
        if byte_index < byte_length {
            let byte: u8 = ty.byte_at(byte_index)
            is_part = (byte >= b'0' && byte <= b'9') || (byte >= b'A' && byte <= b'Z') || (byte >= b'a' && byte <= b'z') || byte == b'_'
            is_start = (byte >= b'A' && byte <= b'Z') || (byte >= b'a' && byte <= b'z') || byte == b'_'
        }
        if is_part {
            if run_start_scalar < 0 && is_start {
                run_start_scalar = scalar_index as i32
                run_start_byte = byte_index
            }
            let width: usize = ty.char_width_at(byte_index)
            if width == 0 {
                byte_index = byte_index + 1
            }
            else {
                byte_index = byte_index + width
            }
            scalar_index = scalar_index + 1
            continue
        }
        if run_start_scalar >= 0 {
            if byte_index - run_start_byte == target {
                let mut match_index: usize = 0
                let mut same: bool = true
                while match_index < target {
                    if ty.byte_at(run_start_byte + match_index) != name.byte_at(match_index) {
                        same = false
                        break
                    }
                    match_index = match_index + 1
                }
                if same {
                    return true
                }
            }
            run_start_scalar = -1
        }
        if byte_index >= byte_length {
            break
        }
        let width: usize = ty.char_width_at(byte_index)
        if width == 0 {
            byte_index = byte_index + 1
        }
        else {
            byte_index = byte_index + width
        }
        scalar_index = scalar_index + 1
    }
    return false
}

# 仅在存在 `::` 时归一化为 `.`，常见点分路径直接复用原文本避免分配。
micro valkyrie_normalize_separators(text: utf8) -> utf8 {
    let bytes: usize = text.byte_length()
    let mut index: usize = 0
    while index + 1 < bytes {
        if text.byte_at(index) == 58 as u8 && text.byte_at(index + 1) == 58 as u8 {
            return text.replace("::", ".")
        }
        index = index + 1
    }
    return text
}

# 命名空间前缀判定：`prefix` 为 `path` 的完整段前缀（`.`/`::` 等价）。
micro valkyrie_namespace_is_prefix(prefix: utf8, path: utf8) -> bool {
    let prefix_bytes: usize = prefix.byte_length()
    if prefix_bytes == 0 {
        return true
    }
    let path_bytes: usize = path.byte_length()
    let mut i: usize = 0
    let mut j: usize = 0
    while i < prefix_bytes {
        while i < prefix_bytes && (prefix.byte_at(i) == 46 as u8 || prefix.byte_at(i) == 58 as u8) {
            i = i + 1
        }
        if i >= prefix_bytes {
            break
        }
        while j < path_bytes && (path.byte_at(j) == 46 as u8 || path.byte_at(j) == 58 as u8) {
            j = j + 1
        }
        if j >= path_bytes {
            return false
        }
        if prefix.byte_at(i) != path.byte_at(j) {
            return false
        }
        i = i + 1
        j = j + 1
    }
    # 前缀必须停在段边界：路径结束或下一字节是分隔符，不能截断同一段名。
    if j >= path_bytes {
        return true
    }
    let next: u8 = path.byte_at(j)
    return next == 46 as u8 || next == 58 as u8
}

# 命名空间路径比较：`.` 与 `::` 等价，按字节扫描不分配临时字符串。
micro valkyrie_namespace_path_equal(left: utf8, right: utf8) -> bool {
    let left_bytes: usize = left.byte_length()
    let right_bytes: usize = right.byte_length()
    let mut i: usize = 0
    let mut j: usize = 0
    while true {
        while i < left_bytes {
            let c: u8 = left.byte_at(i)
            if c == 46 as u8 {
                i = i + 1
                continue
            }
            if c == 58 as u8 && i + 1 < left_bytes && left.byte_at(i + 1) == 58 as u8 {
                i = i + 2
                continue
            }
            break
        }
        while j < right_bytes {
            let c: u8 = right.byte_at(j)
            if c == 46 as u8 {
                j = j + 1
                continue
            }
            if c == 58 as u8 && j + 1 < right_bytes && right.byte_at(j + 1) == 58 as u8 {
                j = j + 2
                continue
            }
            break
        }
        if i >= left_bytes || j >= right_bytes {
            break
        }
        let lc: u8 = left.byte_at(i)
        let rc: u8 = right.byte_at(j)
        if lc == 46 as u8 || lc == 58 as u8 || rc == 46 as u8 || rc == 58 as u8 {
            return false
        }
        if lc != rc {
            return false
        }
        i = i + 1
        j = j + 1
    }
    return i >= left_bytes && j >= right_bytes
}

micro valkyrie_owner_type_parameters(owner_type: utf8) -> [utf8] {
    let trimmed: utf8 = valkyrie_trim_type_text(owner_type)
    if trimmed.starts_with("(") && trimmed.ends_with(")") && trimmed.length() >= 3 {
        return valkyrie_split_type_list(trimmed.slice(1, trimmed.length() - 2))
    }
    return valkyrie_split_type_list(valkyrie_generic_inner(owner_type))
}

micro valkyrie_type_has_generic_args(ty: utf8) -> bool {
    let bytes: usize = ty.byte_length()
    let mut index: usize = 0
    while index < bytes {
        let byte: u8 = ty.byte_at(index)
        if byte == 60 as u8 {
            return true
        }
        if byte == 0xE2 as u8 && index + 2 < bytes && ty.byte_at(index + 1) == 0x9F as u8 && ty.byte_at(index + 2) == 0xA8 as u8 {
            return true
        }
        index = index + 1
    }
    return false
}

# 保守判定：复合类型（如 [Self]、Option<Self>、&Self）中出现 Self 也视为提及，
# 使调用解析回退到完整替换路径，避免快速路径漏代入。
micro valkyrie_type_mentions_self(ty: utf8) -> bool {
    return ty.contains("Self")
}

micro valkyrie_type_arguments(type_name: utf8) -> [utf8] {
    let trimmed: utf8 = valkyrie_trim_type_text(type_name)
    if trimmed.starts_with("(") && trimmed.ends_with(")") && trimmed.length() >= 3 {
        return valkyrie_split_type_list(trimmed.slice(1, trimmed.length() - 2))
    }
    if !valkyrie_type_has_generic_args(trimmed) {
        return []
    }
    return valkyrie_split_type_list(valkyrie_generic_inner(type_name))
}


micro valkyrie_has_integer_suffix(text: utf8) -> bool {
    let trimmed: utf8 = text.trim()
    if trimmed.starts_with("0x") || trimmed.starts_with("0X")
        || trimmed.starts_with("0b") || trimmed.starts_with("0B")
        || trimmed.starts_with("0o") || trimmed.starts_with("0O") {
        return false
    }
    let suffixes: [utf8] = ["i8", "i16", "i32", "i64", "u8", "u16", "u32", "u64", "isize", "usize", "f32", "f64"]
    let mut index: usize = 0
    while index < suffixes.length() {
        if trimmed.ends_with(suffixes⁅index⁆) {
            return true
        }
        index = index + 1
    }
    return false
}

micro valkyrie_integer_literal_type(text: utf8) -> utf8 {
    let text_trimmed: utf8 = text.trim()
    let trimmed_bytes: usize = text_trimmed.byte_length()
    if trimmed_bytes == 0 {
        return "i64"
    }
    if text_trimmed.ends_with("l") {
        return "i64"
    }
    let mut suffixes: [utf8] = ["i8", "i16", "i32", "i64", "u8", "u16", "u32", "u64", "isize", "usize"]
    let mut index: usize = 0
    while index < suffixes.length() {
        let suffix: utf8 = suffixes⁅index⁆
        if trimmed_bytes > suffix.byte_length() && text_trimmed.ends_with(suffix) {
            return suffix
        }
        index = index + 1
    }
    return "i64"
}

micro valkyrie_flags_digit(ch: utf8, radix: i64) -> i64 {
    if ch == "0" { return 0 }
    if ch == "1" { return 1 }
    if ch == "2" { return 2 }
    if ch == "3" { return 3 }
    if ch == "4" { return 4 }
    if ch == "5" { return 5 }
    if ch == "6" { return 6 }
    if ch == "7" { return 7 }
    if ch == "8" { return 8 }
    if ch == "9" { return 9 }
    if radix == 16 {
        if ch == "a" || ch == "A" { return 10 }
        if ch == "b" || ch == "B" { return 11 }
        if ch == "c" || ch == "C" { return 12 }
        if ch == "d" || ch == "D" { return 13 }
        if ch == "e" || ch == "E" { return 14 }
        if ch == "f" || ch == "F" { return 15 }
    }
    return -1
}

micro valkyrie_flags_parse_int(text: utf8) -> i64 {
    let trimmed: utf8 = text.trim()
    if trimmed.length() == 0 {
        return -1
    }
    let mut start: usize = 0
    let mut radix: i64 = 10
    if trimmed.length() >= 2 {
        let prefix: utf8 = trimmed.slice(0, 2)
        if prefix == "0x" || prefix == "0X" {
            radix = 16
            start = 2
        }
        else if prefix == "0b" || prefix == "0B" {
            radix = 2
            start = 2
        }
        else if prefix == "0o" || prefix == "0O" {
            radix = 8
            start = 2
        }
    }
    if start >= trimmed.length() {
        return -1
    }
    let max_value: i64 = ((1 as i64) << 62) - (1 as i64) + ((1 as i64) << 62)
    let mut value: i64 = 0
    let mut index: usize = start
    while index < trimmed.length() {
        let digit: i64 = valkyrie_flags_digit(trimmed.slice(index, 1), radix)
        if digit < 0 || digit >= radix {
            return -1
        }
        if value > (max_value - digit) / radix {
            return -1
        }
        value = value * radix + digit
        index = index + 1
    }
    return value
}

micro valkyrie_flags_eval(module: ValkyrieModule, flags_decl: ValkyrieFlags, expr_id: i32, depth: i32) -> i64 {
    if expr_id < 0 || expr_id as usize >= module.expressions.length() || depth > 16 {
        return -1
    }
    let expr: ValkyrieExpression = module.expressions⁅expr_id as usize⁆
    match expr.kind {
        case IntegerLiteral { value }:
            return valkyrie_flags_parse_int(value)
        case Unary { op, operand }:
            let operand_value: i64 = valkyrie_flags_eval(module, flags_decl, operand, depth + 1)
            if operand_value < 0 {
                return -1
            }
            match op {
                case Negate:
                    return -operand_value
                else:
                    return -1
            }
        case Binary { op, left, right }:
            let left_value: i64 = valkyrie_flags_eval(module, flags_decl, left, depth + 1)
            let right_value: i64 = valkyrie_flags_eval(module, flags_decl, right, depth + 1)
            if left_value < 0 || right_value < 0 {
                return -1
            }
            match op {
                case BitOr:
                    return left_value | right_value
                case BitAnd:
                    return left_value & right_value
                case BitXor:
                    return left_value ^ right_value
                case ShiftLeft:
                    return left_value << right_value
                case ShiftRight:
                    return left_value >> right_value
                else:
                    return -1
            }
        case Name { path }:
            let normalized: utf8 = path.replace("::", ".")
            let sep: i32 = valkyrie_last_separator_index(normalized)
            if sep >= 0 {
                let prefix: utf8 = normalized.slice(0, sep as usize)
                let short_prefix: utf8 = flags_decl.name.name
                let qualified_prefix: utf8 = valkyrie_normalize_separators(module.namespace_path) ++ "." ++ short_prefix
                if prefix != short_prefix && prefix != qualified_prefix {
                    return -1
                }
            }
            let member_name: utf8 = valkyrie_type_last_segment(normalized)
            let mut index: usize = 0
            while index < flags_decl.members.length() {
                let member: ValkyrieFlagMember = flags_decl.members⁅index⁆
                if member.name == member_name {
                    if member.value_expr < 0 {
                        return -1
                    }
                    return valkyrie_flags_eval(module, flags_decl, member.value_expr, depth + 1)
                }
                index = index + 1
            }
            return -1
        else:
            return -1
    }
}


# 目标适配器源码标注 `[x86_64_operator("<目标>")]` 的作者拼写到结构化操作的唯一映射点。
# 只在符号登记期调用（源串→结构是合法的边界转换），解析结果缓存到
# `ValkyrieFunctionSymbol.provider_operation`；HIR/MIR 与目标编码器只读缓存，不再按名反查。
micro x64_provider_operation(target: utf8) -> ProviderOperation {
    if target == "reference.compare_equal" {
        return ReferenceCompareEqual
    }
    if target == "integer.add" || target == "long.add" {
        return IntegerAdd
    }
    if target == "integer.subtract" || target == "long.subtract" {
        return IntegerSubtract
    }
    if target == "integer.multiply" || target == "long.multiply" {
        return IntegerMultiply
    }
    if target == "integer.divide" || target == "long.divide" {
        return IntegerDivide
    }
    if target == "integer.divide_unsigned" || target == "long.divide_unsigned" {
        return IntegerDivideUnsigned
    }
    if target == "integer.remainder" || target == "long.remainder" {
        return IntegerRemainder
    }
    if target == "integer.remainder_unsigned" || target == "long.remainder_unsigned" {
        return IntegerRemainderUnsigned
    }
    if target == "integer.negate" || target == "long.negate" {
        return IntegerNegate
    }
    if target == "integer.and" || target == "long.and" {
        return IntegerAnd
    }
    if target == "integer.or" || target == "long.or" {
        return IntegerOr
    }
    if target == "integer.xor" || target == "long.xor" {
        return IntegerXor
    }
    if target == "integer.shift_left" || target == "long.shift_left" {
        return IntegerShiftLeft
    }
    if target == "integer.shift_right" || target == "long.shift_right" {
        return IntegerShiftRight
    }
    if target == "integer.shift_right_unsigned" || target == "long.shift_right_unsigned" {
        return IntegerShiftRightUnsigned
    }
    if target == "integer.compare_equal" || target == "long.compare_equal" {
        return IntegerCompareEqual
    }
    if target == "integer.compare_less_than" || target == "long.compare_less_than" {
        return IntegerCompareLessThan
    }
    if target == "integer.compare_less_than_unsigned" || target == "long.compare_less_than_unsigned" {
        return IntegerCompareLessThanUnsigned
    }
    if target == "array.new" {
        return ArrayNew
    }
    if target == "array.length" {
        return ArrayLength
    }
    if target == "array.get" {
        return ArrayGet
    }
    if target == "array.set" {
        return ArraySet
    }
    return NoProvider
}

imply ValkyrieAnalyzer {
    # 引用展开：逐层剥掉 Reference 构造，形状从驻留 TypeId 的 TypeConstructor 取。
    micro valkyrie_unwrap_reference(self, ty: utf8) -> utf8 {
        let mut text: utf8 = valkyrie_trim_type_text(ty)
        let mut guard: i32 = 0
        while guard < 8 {
            if !self.type_shape_is_reference(text) {
                break
            }
            text = self.type_inner_text(text)
            guard = guard + 1
        }
        return text
    }

    # 可选糖规范化：`T?` → `Option<T>`，形状由驻留 TypeId 判定。
    micro valkyrie_normalize_optional(self, ty: utf8) -> utf8 {
        let text: utf8 = valkyrie_trim_type_text(ty)
        if self.type_shape_is_optional(text) {
            let inner: utf8 = self.type_inner_text(text)
            if inner.length() > 0 {
                return "Option<" ++ inner ++ ">"
            }
        }
        return text
    }

    # 泛型代入：形状判定读驻留 TypeId 的构造子与子类型，不在显示文本上做前缀探测。
    micro valkyrie_substitute_type(self, ty: utf8, params: [utf8], args: [utf8]) -> utf8 {
        let trimmed: utf8 = valkyrie_trim_type_text(ty)
        if trimmed.length() == 0 {
            return trimmed
        }
        let slot: i32 = valkan_string_list_index(params, trimmed)
        if slot >= 0 && slot < args.length() as i32 {
            return args⁅slot as usize⁆
        }
        if self.type_shape_is_function(trimmed) {
            let mut result: utf8 = "fn("
            if trimmed.starts_with("micro(") {
                result = "micro("
            }
            let param_count: usize = self.type_parameter_count(trimmed)
            let mut part_index: usize = 0
            while part_index < param_count {
                if part_index > 0 {
                    result = result ++ ","
                }
                result = result ++ self.valkyrie_substitute_type(valkyrie_strip_mut_prefix(self.type_parameter_text(trimmed, part_index)), params, args)
                part_index = part_index + 1
            }
            result = result ++ ")"
            result = result ++ "->" ++ self.valkyrie_substitute_type(self.type_return_text(trimmed), params, args)
            return result
        }
        if self.type_shape_is_array(trimmed) {
            let inner: utf8 = self.valkyrie_substitute_type(self.type_inner_text(trimmed), params, args)
            return "[" ++ inner ++ "]"
        }
        if self.type_shape_is_tuple(trimmed) && self.type_parameter_count(trimmed) > 0 {
            let part_count: usize = self.type_parameter_count(trimmed)
            let mut result: utf8 = "("
            let mut index: usize = 0
            while index < part_count {
                if index > 0 {
                    result = result ++ ","
                }
                result = result ++ self.valkyrie_substitute_type(self.type_parameter_text(trimmed, index), params, args)
                index = index + 1
            }
            if part_count == 1 {
                let inside_text: utf8 = valkyrie_trim_type_text(trimmed.slice(1, trimmed.length() - 2))
                if valkyrie_type_has_top_level_comma(inside_text) {
                    result = result ++ ","
                }
            }
            result = result ++ ")"
            return result
        }
        let base: utf8 = valkyrie_type_base(trimmed)
        let generic_args: [utf8] = valkyrie_type_arguments(trimmed)
        if generic_args.length() > 0 {
            let mut result: utf8 = base ++ "<"
            let mut index: usize = 0
            while index < generic_args.length() {
                if index > 0 {
                    result = result ++ ","
                }
                result = result ++ self.valkyrie_substitute_type(generic_args⁅index⁆, params, args)
                index = index + 1
            }
            result = result ++ ">"
            return result
        }
        return trimmed
    }
}
