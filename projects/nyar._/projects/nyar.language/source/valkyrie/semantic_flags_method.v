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

