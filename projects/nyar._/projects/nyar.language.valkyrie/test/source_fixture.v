namespace nyar.language.valkyrie.test;

using std.data.{new_data_source_identity};
using std.data.text.{TextSource, text_source_new};
using std.data.text.valkyrie::{
    parse_valkyrie_document,
    ValkyrieModule,
    ValkyrieParseResult
};

micro test_text_source(text: utf8) -> TextSource {
    return text_source_new(new_data_source_identity(902, "valkyrie-language-test"), 0, text)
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