namespace std.data.text.valkyrie;

using std.data.text.valkyrie;
using std.data.text.{SyntaxInputView, new_syntax_input_view};

# Valkyrie 词法事实到公共 SyntaxInputView 的绑定；公共执行器只按这里的
# 角色查询 token，不识别具体语言类别。
micro valkyrie_token_kind_of(token: ValkyrieToken) -> ValkyrieTokenKind {
    return token.kind
}

micro valkyrie_token_kind_is_trivia(kind: ValkyrieTokenKind) -> bool {
    match kind {
        case Whitespace: return true
        case LineComment: return true
        case BlockComment: return true
        else: return false
    }
}

micro valkyrie_token_kind_is_error(kind: ValkyrieTokenKind) -> bool {
    match kind {
        case Invalid: return true
        else: return false
    }
}

micro valkyrie_token_kind_is_eof(kind: ValkyrieTokenKind) -> bool {
    match kind {
        case EndOfFile: return true
        else: return false
    }
}

micro valkyrie_token_is_word(token: ValkyrieToken) -> bool {
    return valkyrie_token_is_identifier(token) || valkyrie_token_is_keyword(token)
}

micro valkyrie_token_spelling(token: ValkyrieToken) -> utf8 {
    return valkyrie_token_text(token)
}

micro valkyrie_token_text_length(token: ValkyrieToken) -> usize {
    return token.span.stop - token.span.start
}

micro valkyrie_token_line(token: ValkyrieToken) -> usize {
    return token.line
}

micro valkyrie_token_column(token: ValkyrieToken) -> usize {
    return token.column
}

micro valkyrie_syntax_input_view() -> SyntaxInputView<ValkyrieToken, ValkyrieTokenKind> {
    return new_syntax_input_view::<ValkyrieToken, ValkyrieTokenKind>(
        valkyrie_token_kind_of,
        valkyrie_token_kind_is_trivia,
        valkyrie_token_kind_is_error,
        valkyrie_token_kind_is_eof,
        valkyrie_token_is_word,
        valkyrie_token_is_symbol,
        valkyrie_token_is_identifier,
        valkyrie_token_spelling,
        valkyrie_token_text_length,
        valkyrie_token_line,
        valkyrie_token_column
    )
}
