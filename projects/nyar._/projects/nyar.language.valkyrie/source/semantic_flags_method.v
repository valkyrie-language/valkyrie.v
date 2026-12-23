namespace nyar.language.valkyrie;

using nyar.language.valkyrie;

using std.data.text.valkyrie;
using nyar.language.valkyrie.hir;

enums ValkyrieFlagsMethod {
    Contains
    Intersects
    Insert
    Remove
    IsEmpty
    Bits
    Unknown
}

micro parse_valkyrie_flags_method(name: utf8) -> ValkyrieFlagsMethod {
    if name == "contains" {
        return Contains
    }
    if name == "intersects" {
        return Intersects
    }
    if name == "insert" {
        return Insert
    }
    if name == "remove" {
        return Remove
    }
    if name == "is_empty" {
        return IsEmpty
    }
    if name == "bits" {
        return Bits
    }
    return Unknown
}

# 已解析的 flags 类别变体到结构化调用的目标操作映射：语言层按变体结算，不再回填 `__flags.*` 伪符号文本。
micro flags_provider_operation(method: ValkyrieFlagsMethod) -> ProviderOperation {
    if method == Contains {
        return FlagsContains
    }
    if method == Intersects {
        return FlagsIntersects
    }
    if method == Insert {
        return FlagsInsert
    }
    if method == Remove {
        return FlagsRemove
    }
    if method == IsEmpty {
        return FlagsIsEmpty
    }
    if method == Bits {
        return FlagsBits
    }
    return NoProvider
}


