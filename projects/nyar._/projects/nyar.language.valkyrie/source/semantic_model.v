namespace nyar.language.valkyrie;

using nyar.language.valkyrie;

using std.collection::{ArrayList, HashMap};
using std.types.{Option};
using std.data.text.valkyrie;
using nyar.language.valkyrie.hir;
using nyar.language.valkyrie.type_table;

# Valkyrie 语义分析：跨包符号绑定、泛型实例化、类型检查与 HIR 构造。
# 每个失败仅记录首个诊断；调用方按 stage 判断失败归因。

structure ValkyriePackageEdge {
    from_id: utf8
    local_name: utf8
    to_id: utf8
}

structure ProviderCandidate {
    representations: [ProviderSlotRepresentation]
    contract: i32
    implementation: i32
    origin: ValkyrieSpan
}

structure ValkyrieFunctionSymbol {
    # Abstract members have a signature but no execution source.
    implementation: Option<CallableSource>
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
}

# A checked projection may have no spelling in the caller (for example,
# a type argument inside a generic receiver). Its syntax is diagnostic only.
structure ValkyrieCheckedType {
    syntax: utf8
    identity: Option<TypeId>
}

structure ValkyrieLocal {
    local: LocalId
    depth: usize
    name: utf8
    ty: ValkyrieCheckedType
    is_mutable: bool
}

unite ValkyrieProjection {
    NominalField { field: TypeFieldId }
    TuplePosition { index: u32 }
}

structure ValkyrieBoundField {
    identity: TypeFieldId
    field_type: ValkyrieCheckedType
}

structure ValkyrieLoopBinding {
    into_iterator: DeclarationId
    next: DeclarationId
    iterator_type: TypeId
    option_type: TypeId
    item_type: TypeId
    condition_type: TypeId
    success: TypeVariantId
    payload: VariantFieldId
}

structure ValkyrieModuleAnnotation {
    flags: [FlagFacts]
    flag_reads: Option<HashMap<i32, FlagMemberId>>
    locals: ValkyrieLocalBindings
    writes: Option<HashMap<i32, i32>>
    loop_bindings: [Option<ValkyrieLoopBinding>]
    field_projections: Option<HashMap<i32, ValkyrieProjection>>
    expr_types: [ValkyrieCheckedType]
    literals: LiteralFacts
    bound_signatures: [Option<OpenSignature>]
    # A declaration is present only after the binder selects it.
    call_declarations: [Option<DeclarationId>]
    function_value_declarations: [Option<DeclarationId>]
    indirect_calls: [bool]
    constructions: Option<HashMap<i32, BoundConstruction>>
    pattern_variants: [Option<BoundVariantPattern>]
    exhaustive_matches: Option<HashMap<i32, bool>>
    non_fallthrough_loops: Option<HashMap<i32, bool>>
    pattern_literals: [Option<HirPatternValue>]
    method_receivers: [i32]
}

structure BoundVariantPattern {
    variant: TypeVariantId
    condition_type: TypeId
    bindings: [HirPatternBinding]
}

structure ValkyrieMemberBinding {
    declaration: DeclarationId
    result_type: ValkyrieCheckedType
}

structure ValkyrieCandidateMatch {
    ok: bool
    arguments: [TypeId]
    result_identity: Option<TypeId>
    owner_identity: Option<TypeId>
    proofs: [ValkyrieConstraintEvidence]
    return_type: utf8
}

# trait 实现索引项：所有者键到模块与实现位置的映射，避免派发时全模块扫描。
structure ValkyrieTraitImplIndexEntry {
    module_index: usize
    impl_index: usize
}

# Open patterns belong to the analysis type table, not to exported evidence.
structure IndexedImplementation {
    origin: ValkyrieTraitImplIndexEntry
    protocol: Option<TypeDeclId>
    parameters: [utf8]
    owner: TypeId
}

structure IndexedMethod {
    declaration: DeclarationId
    owner: TypeId
}

# Field positions correspond to source evaluation order.
unite BoundConstruction {
    Member { variant: TypeVariantId }
    Payload { variant: TypeVariantId, fields: [VariantFieldId], values: [i32] }
    Record { declaration: TypeDeclId, fields: [TypeFieldId], values: [i32] }
}

enums VariantSyntax {
    BareMember
    PositionalVariant
    NamedVariant
}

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
    labels: [utf8]
    display: utf8
}

# 类型驻留表：类型身份是记录下标 TypeId，显示文本不是身份。
structure ValkyrieTypeStore {
    records: ArrayList<ValkyrieTypeRecord>
    text_index: ValkyrieNameTable
    buckets: ArrayList<i64>
    next_entries: ArrayList<i64>
}

# 有效导入索引项：每个文件的 `using` 导入在收集阶段规范化一次，
# 保留目标路径、别名/短名与选择集，候选可见性查询直接按索引命中，
# 不再为每个候选重扫导入并重复替换、切分路径文本。
structure ValkyrieImportIndexEntry {
    target: ImportTarget
    path: utf8
    short_name: utf8
    glob: bool
    bindings: [utf8]
}

# 约束证据：泛型形参位置 + 规范 trait 身份 + 实际选中的实现声明坐标。
# 实例身份必须区分相同声明/实参下不同的实现证据，不能在键里只保留 trait 显示名。
structure ValkyrieConstraintEvidence {
    parameter_index: i32
    trait_declaration: TypeDeclId
    implementation: ValkyrieTraitImplIndexEntry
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
            if current.byte_length() == 0 {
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
            if current.byte_length() == 0 || current == key {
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
            if existing_key.byte_length() > 0 {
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
        if items⁅index⁆ == value {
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

# A separator is significant: a.bc and ab.c identify different scopes.
micro valkyrie_namespace_is_prefix(prefix: utf8, path: utf8) -> bool {
    if prefix.length() == 0 { return true }
    let head: utf8 = valkyrie_normalize_separators(prefix)
    let full: utf8 = valkyrie_normalize_separators(path)
    return full == head || full.starts_with(head ++ ".")
}

micro valkyrie_namespace_path_equal(left: utf8, right: utf8) -> bool {
    return valkyrie_normalize_separators(left) == valkyrie_normalize_separators(right)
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

imply ValkyrieAnalyzer {
    # Optional is an idempotent union. Normalize the type itself; this never
    # unwraps an optional value or admits a null or T where T? is required.
    micro canonical_bound_type(mut self, raw: utf8, scope: usize) -> utf8 {
        let mut ty: utf8 = self.resolve_alias_in(valkyrie_type_canonical(raw), scope)
        if !self.type_shape_is_optional(ty) { return ty }
        while self.type_shape_is_optional(ty) {
            ty = self.resolve_alias_in(self.type_inner_text(ty), scope)
        }
        if self.declared_null_identity(ty, scope) { return ty }
        return valkyrie_type_canonical(ty) ++ "?"
    }

    micro resolve_receiver_type(mut self, raw: utf8) -> utf8 {
        if valkan_string_list_contains(self._current_type_parameters, raw) { return raw }
        if self.body_type_argument(raw).is_some() { return raw }
        return self.canonical_bound_type(raw, self._current_module)
    }

    # 泛型代入：形状判定读驻留 TypeId 的构造子与子类型，不在显示文本上做前缀探测。
    micro valkyrie_substitute_type(mut self, ty: utf8, params: [utf8], args: [utf8]) -> utf8 {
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
                let param: utf8 = self.type_parameter_text(trimmed, part_index)
                let ty: utf8 = valkyrie_strip_mut_prefix(param)
                if ty != param { result = result ++ "mut " }
                result = result ++ self.valkyrie_substitute_type(ty, params, args)
                part_index = part_index + 1
            }
            result = result ++ ")"
            result = result ++ "->" ++ self.valkyrie_substitute_type(self.type_return_text(trimmed), params, args)
            return result
        }
        if self.type_shape_is_optional(trimmed) {
            return self.valkyrie_substitute_type(self.type_inner_text(trimmed), params, args) ++ "?"
        }
        if self.type_shape_is_pointer(trimmed) {
            let pointer: utf8 = if self.type_mutable_of(trimmed) { "◆" } else { "◇" }
            return pointer ++ self.valkyrie_substitute_type(self.type_inner_text(trimmed), params, args)
        }
        if self.type_shape_is_reference(trimmed) {
            let prefix: utf8 = if self.type_mutable_of(trimmed) { "&mut " } else { "&" }
            return prefix ++ self.valkyrie_substitute_type(self.type_inner_text(trimmed), params, args)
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
