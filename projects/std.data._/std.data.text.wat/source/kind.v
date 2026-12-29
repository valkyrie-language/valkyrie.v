namespace std.data.text.wat;

# 词法类别 `K`：只做分类，不携带词素文本；拼写按 token span 从 `TextSource` 切回。
# 结构类别 `N`：CST 容器节点类，与词法类别分开登记。
[tag(WatTokenKindTag)]
unite WatTokenKind {
    EndOfFile
    Keyword
    Identifier
    Number
    String
    Comment
    Opcode
    Punctuation
    Space
}

[tag(WatNodeKindTag)]
unite WatNodeKind {
    NodeModule
    NodeFunction
    NodeImport
    NodeExport
    NodeMemory
    NodeTable
    NodeGlobal
    NodeData
    NodeTypeDef
    NodeInstruction
}

micro wat_kind_is_trivia(kind: WatTokenKind) -> bool {
    match kind {
        case Space:
            return true
        case Comment:
            return true
        else:
            return false
    }
}

micro wat_kind_is_keyword(kind: WatTokenKind) -> bool {
    match kind {
        case Keyword:
            return true
        else:
            return false
    }
}

micro wat_kind_is_identifier(kind: WatTokenKind) -> bool {
    match kind {
        case Identifier:
            return true
        else:
            return false
    }
}

micro wat_kind_is_string(kind: WatTokenKind) -> bool {
    match kind {
        case String:
            return true
        else:
            return false
    }
}

micro wat_kind_is_opcode(kind: WatTokenKind) -> bool {
    match kind {
        case Opcode:
            return true
        else:
            return false
    }
}

micro wat_kind_is_punctuation(kind: WatTokenKind) -> bool {
    match kind {
        case Punctuation:
            return true
        else:
            return false
    }
}

micro is_wat_keyword(word: utf8) -> bool {
    return word == "module" || word == "func" || word == "import" || word == "export"
        || word == "memory" || word == "table" || word == "global" || word == "data"
        || word == "type" || word == "param" || word == "result" || word == "local"
        || word == "block" || word == "loop" || word == "if" || word == "then"
        || word == "else" || word == "end" || word == "start" || word == "elem"
        || word == "offset" || word == "item" || word == "mut"
}

micro is_wat_value_type(word: utf8) -> bool {
    return word == "i32" || word == "i64" || word == "f32" || word == "f64"
        || word == "funcref" || word == "externref" || word == "v128"
}

micro is_wat_plain_opcode(word: utf8) -> bool {
    return word == "call" || word == "call_indirect" || word == "nop"
        || word == "drop" || word == "select" || word == "return"
        || word == "unreachable" || word == "br" || word == "br_if"
        || word == "br_table"
}

micro is_wat_dotted_opcode(word: utf8) -> bool {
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
    return first != '.' as u8 && ((first >= 'a' as u8 && first <= 'z' as u8) || (first >= 'A' as u8 && first <= 'Z' as u8))
}
