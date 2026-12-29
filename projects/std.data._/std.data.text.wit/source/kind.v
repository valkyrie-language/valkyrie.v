namespace std.data.text.wit;

# 词法类别 `K`：只做分类，不携带词素文本；拼写按 token span 从 `TextSource` 切回。
# 结构类别 `N`：CST 容器节点类，与词法类别分开登记。
[tag(WitTokenKindTag)]
unite WitTokenKind {
    EndOfFile
    Keyword
    Identifier
    TypeName
    Number
    String
    Comment
    Punctuation
    PackageRef
    Space
}

[tag(WitNodeKindTag)]
unite WitNodeKind {
    NodeDocument
    NodeInterface
    NodeWorld
    NodeTypeDef
    NodeUse
    NodeInclude
    NodeFunction
}

# 词法类别谓词：跨变体判定按根包合同用 match，不做 `==` 比较。
micro wit_kind_is_space(kind: WitTokenKind) -> bool {
    match kind {
        case Space:
            return true
        else:
            return false
    }
}

micro wit_kind_is_trivia(kind: WitTokenKind) -> bool {
    match kind {
        case Space:
            return true
        case Comment:
            return true
        else:
            return false
    }
}

micro wit_kind_is_keyword(kind: WitTokenKind) -> bool {
    match kind {
        case Keyword:
            return true
        else:
            return false
    }
}

micro wit_kind_is_identifier(kind: WitTokenKind) -> bool {
    match kind {
        case Identifier:
            return true
        else:
            return false
    }
}

micro wit_kind_is_string(kind: WitTokenKind) -> bool {
    match kind {
        case String:
            return true
        else:
            return false
    }
}

micro wit_kind_is_type_name(kind: WitTokenKind) -> bool {
    match kind {
        case TypeName:
            return true
        else:
            return false
    }
}

micro wit_kind_is_package_ref(kind: WitTokenKind) -> bool {
    match kind {
        case PackageRef:
            return true
        else:
            return false
    }
}

micro wit_kind_is_punctuation(kind: WitTokenKind) -> bool {
    match kind {
        case Punctuation:
            return true
        else:
            return false
    }
}

micro is_wit_keyword(word: utf8) -> bool {
    return word == "interface" || word == "world" || word == "record" || word == "variant"
        || word == "enum" || word == "flags" || word == "use" || word == "type"
        || word == "resource" || word == "func" || word == "import" || word == "export"
        || word == "include" || word == "default" || word == "static" || word == "constructor"
        || word == "with" || word == "as"
}

micro is_wit_type_name(word: utf8) -> bool {
    return word == "u8" || word == "u16" || word == "u32" || word == "u64"
        || word == "s8" || word == "s16" || word == "s32" || word == "s64"
        || word == "float32" || word == "float64" || word == "char" || word == "bool"
        || word == "string" || word == "list" || word == "option" || word == "result"
        || word == "tuple" || word == "future" || word == "stream"
}
