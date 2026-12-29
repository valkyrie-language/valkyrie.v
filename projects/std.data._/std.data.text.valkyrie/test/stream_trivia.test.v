namespace std.data.text.valkyrie.test;

using std.data.text.valkyrie;
using std.data.text.{TokenStream, TextSource};
using std.data.text.valkyrie::{lex_valkyrie_lossless, valkyrie_build_module_ast, ValkyrieAstBuildResult, ValkyrieModule};

[test]
micro parser_consumes_stream_and_keeps_trivia() -> unit {
    let source: utf8 = r"# lead" ++ "\n" ++ r"micro run() -> i32 {" ++ "\n    # inside\n    return 1 # tail\n" ++ r"}" ++ "\n"
    let source_doc: TextSource = test_text_source(source)
    let lexed: ValkyrieLexResult = lex_valkyrie_lossless(source_doc)
    if lexed.diagnostics.length() != 0 || !valkyrie_stream_is_partitioned(lexed) {
        std::types::panic("parser input must be a partitioned lossless stream")
    }
    let mut parser: ValkyrieParser = ValkyrieParser::new_with_source("stream.v", source_doc, lexed)
    parser.parse_module()
    let module: ValkyrieModule = match parser.builder_tree() {
        case Some(tree):
            let built: ValkyrieAstBuildResult = valkyrie_build_module_ast("stream.v", tree, source_doc)
            if built.diagnostics.length() != 0 {
                std::types::panic("builder must accept parser CST")
            } else {
                built.module
            }
        case None:
            std::types::panic("parser must produce a bound syntax tree")
    }
    if parser.failed() || module.functions.length() != 1 || module.functions⁅0⁆.name.name != "run" {
        std::types::panic("parser must consume the significant channel of the stream")
    }
    let stream: TokenStream<ValkyrieTokenKind> = parser.token_stream()
    if stream.significant_slots.length() + stream.trivia_slots.length() != parser.rich_token_count() {
        std::types::panic("parser must retain both stream channels")
    }
    let trivia: [ValkyrieToken] = parser.trivia_tokens()
    if trivia.length() == 0 || valkyrie_token_text(trivia⁅0⁆) != "# lead" {
        std::types::panic("parser must keep leading trivia available for CST construction")
    }
}

