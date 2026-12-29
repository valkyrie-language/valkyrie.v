namespace std.data.text.msil;

# 词法类别 `K`：只做分类，不携带词素文本；拼写按 token span 从 `TextSource` 切回。
# 结构类别 `N`：CST 容器节点类，与词法类别分开登记。
[tag(MsilTokenKindTag)]
unite MsilTokenKind {
    EndOfFile
    Directive
    Keyword
    Identifier
    TypeReference
    Number
    String
    IllLabel
    Comment
    Opcode
    Punctuation
    Space
}

[tag(MsilNodeKindTag)]
unite MsilNodeKind {
    NodeAssembly
    NodeType
    NodeMethod
    NodeField
    NodeProperty
    NodeEvent
    NodeInstruction
    NodeMember
}

micro msil_kind_is_trivia(kind: MsilTokenKind) -> bool {
    match kind {
        case Space:
            return true
        case Comment:
            return true
        else:
            return false
    }
}

micro msil_kind_is_directive(kind: MsilTokenKind) -> bool {
    match kind {
        case Directive:
            return true
        else:
            return false
    }
}

micro msil_kind_is_keyword(kind: MsilTokenKind) -> bool {
    match kind {
        case Keyword:
            return true
        else:
            return false
    }
}

micro msil_kind_is_identifier(kind: MsilTokenKind) -> bool {
    match kind {
        case Identifier:
            return true
        else:
            return false
    }
}

micro msil_kind_is_type_reference(kind: MsilTokenKind) -> bool {
    match kind {
        case TypeReference:
            return true
        else:
            return false
    }
}

micro msil_kind_is_string(kind: MsilTokenKind) -> bool {
    match kind {
        case String:
            return true
        else:
            return false
    }
}

micro msil_kind_is_opcode(kind: MsilTokenKind) -> bool {
    match kind {
        case Opcode:
            return true
        else:
            return false
    }
}

micro msil_kind_is_punctuation(kind: MsilTokenKind) -> bool {
    match kind {
        case Punctuation:
            return true
        else:
            return false
    }
}

micro is_msil_directive(word: utf8) -> bool {
    return word == ".assembly" || word == ".module" || word == ".class" || word == ".override"
        || word == ".permission" || word == ".permissionset" || word == ".hash" || word == ".ver"
        || word == ".locale" || word == ".publickey" || word == ".custom" || word == ".pack"
        || word == ".size" || word == ".field" || word == ".method" || word == ".property"
        || word == ".event" || word == ".maxstack" || word == ".locals" || word == ".try"
        || word == ".line" || word == ".language" || word == ".entrypoint" || word == ".get"
        || word == ".set" || word == ".addon" || word == ".removeon" || word == ".fire"
        || word == ".pinvokeimpl"
}

micro is_msil_keyword(word: utf8) -> bool {
    return word == "extends" || word == "implements" || word == "catch" || word == "filter"
        || word == "finally" || word == "fault" || word == "init" || word == "default"
        || word == "vararg" || word == "at" || word == "as" || word == "cil" || word == "managed"
}

micro is_msil_type_ref(word: utf8) -> bool {
    return word == "void" || word == "bool" || word == "int8" || word == "int16"
        || word == "int32" || word == "int64" || word == "unsigned.int8"
        || word == "unsigned.int16" || word == "unsigned.int32" || word == "unsigned.int64"
        || word == "float32" || word == "float64" || word == "string"
        || word == "object" || word == "native" || word == "typedref"
}

micro is_msil_opcode(word: utf8) -> bool {
    if word.byte_length() == 0 {
        return false
    }
    if word.byte_at(0) == '.' as u8 {
        return false
    }
    let mut has_dot: bool = false
    let mut index: usize = 0
    let length: usize = word.byte_length()
    while index < length {
        if word.byte_at(index) == '.' as u8 {
            has_dot = true
            break
        }
        index = index + 1
    }
    if !has_dot {
        return false
    }
    let first: u8 = word.byte_at(0)
    return (first >= 'a' as u8 && first <= 'z' as u8) || (first >= 'A' as u8 && first <= 'Z' as u8)
}

micro is_msil_modifier_text(word: utf8) -> bool {
    return word == "public" || word == "private" || word == "family" || word == "assembly"
        || word == "famandassem" || word == "famorassem" || word == "privatescope"
        || word == "static" || word == "instance" || word == "virtual" || word == "abstract"
        || word == "sealed" || word == "final" || word == "specialname" || word == "rtspecialname"
        || word == "initonly" || word == "literal" || word == "notserialized"
        || word == "value" || word == "enum" || word == "interface"
        || word == "sequential" || word == "auto" || word == "explicit"
        || word == "ansi" || word == "unicode" || word == "autochar"
        || word == "beforefieldinit" || word == "forwardref" || word == "preservesig"
        || word == "internalcall" || word == "synchronized" || word == "noinlining"
        || word == "aggressiveinlining" || word == "optil" || word == "nooptimization"
}
