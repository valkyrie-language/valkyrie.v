namespace std.data.text.valkyrie.test;

using std.data.{new_data_source_identity};
using std.data.text.{TextSource, text_source_new};
using std.data.text.valkyrie::{
    parse_valkyrie_document,
    ValkyrieDocumentParseResult,
    ValkyrieLexResult,
    ValkyrieModule,
    ValkyrieParseResult,
    ValkyrieToken,
    lex_valkyrie_lossless,
    lex_valkyrie_significant
};

# 测试夹具：每个测试只把同一份文本快照交给解析器，不参与跨源身份比较。
micro test_text_source(text: utf8) -> TextSource {
    return text_source_new(new_data_source_identity(901, "valkyrie-test"), 0, text)
}

micro test_parse_valkyrie(path: utf8, text: utf8) -> ValkyrieParseResult<ValkyrieModule> {
    match parse_valkyrie_document(path, test_text_source(text)) {
        case Fine(document):
            return Fine(document.module)
        case Partial(document):
            return Fail(document.diagnostics⁅0⁆)
        case Failed(diagnostics):
            return Fail(diagnostics⁅0⁆)
    }
}

micro test_parse_valkyrie_source(text: utf8) -> ValkyrieParseResult<ValkyrieModule> {
    return test_parse_valkyrie("<source>", text)
}

micro test_lex_lossless(text: utf8) -> ValkyrieLexResult {
    return lex_valkyrie_lossless(test_text_source(text))
}

micro test_lex_valkyrie_stream(text: utf8) -> ValkyrieLexResult {
    return test_lex_lossless(text)
}

micro test_lex_valkyrie(text: utf8) -> ValkyrieParseResult<[ValkyrieToken]> {
    let lexed: ValkyrieLexResult = test_lex_lossless(text)
    if lexed.diagnostics.length() > 0 {
        return Fail(lexed.diagnostics⁅0⁆)
    }
    return Fine(lex_valkyrie_significant(lexed))
}