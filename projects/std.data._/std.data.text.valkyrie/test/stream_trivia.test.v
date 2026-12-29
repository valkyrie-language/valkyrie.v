namespace std.data.text.valkyrie.test;

using std.data.text.valkyrie;
using std.data.text.{TokenStream};

[test]
micro parser_consumes_stream_and_keeps_trivia() -> unit {
    let source: utf8 = r"# lead" ++ "\n" ++ r"micro run() -> i32 {" ++ "\n    # inside\n    return 1 # tail\n" ++ r"}" ++ "\n"
    let lexed: ValkyrieLexResult = test_lex_valkyrie_stream(source)
    if lexed.diagnostics.length() != 0 || !valkyrie_stream_is_partitioned(lexed) {
        std::types::panic("parser input must be a partitioned lossless stream")
    }
    let mut parser: ValkyrieParser = ValkyrieParser::new("stream.v", source, lexed)
    let module: ValkyrieModule = parser.parse_module()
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

