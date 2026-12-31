namespace std.data.text.valkyrie.test;

using std.data.text.{SyntaxNode};
using std.data.text.valkyrie;

micro count_block_tails(node: SyntaxNode<ValkyrieTokenKind, ValkyrieSyntaxKind>) -> i32 {
    match node {
        case Node(kind, text_length, children):
            let mut count: i32 = 0
            match kind {
                case BlockTail: count = 1
                else: ()
            }
            let mut index: usize = 0
            while index < children.length() {
                count = count + count_block_tails(children⁅index⁆)
                index = index + 1
            }
            return count
        else: return 0
    }
}

[test]
micro only_final_unterminated_expression_is_the_block_tail() -> unit {
    let text: utf8 = r"micro explicit() -> i64 {
        first()
        second()
        return 30
    }
    micro implicit() -> i64 {
        first()
        second()
        third(if true { first(); 31 } else { 32 })
    }
    micro terminated() -> unit {
        first();
    }
    micro choose(value: i64) -> i64 {
        match value {
            case 1:
                first()
                41
            else:
                second()
                42
        }
    }"
    let source = test_text_source(text)
    let parsed: ValkyrieCstParseOutput = valkyrie_parse_cst_document("block-tails.v", source)
    if parsed.diagnostics.length() != 0 {
        std::types::panic("source must parse independently of the AST Builder")
    }
    # The implicit function and the match function each contribute three tails.
    if count_block_tails(parsed.cst.root) != 6 {
        std::types::panic("CST must mark tails at the appropriate block and arm boundaries")
    }
    let built: ValkyrieAstBuildResult = valkyrie_build_module_ast("block-tails.v", parsed.cst, source)
    let module: ValkyrieModule = built.module
    if built.diagnostics.length() != 0 || module.functions.length() != 4 {
        std::types::panic("independent AST extraction must preserve the four functions")
    }
    let explicit_body: ValkyrieBlock = module.blocks⁅module.functions⁅0⁆.body_block as usize⁆
    if explicit_body.has_tail || explicit_body.statements.length() != 3 {
        std::types::panic("an explicit return must follow both expression statements")
    }
    let implicit_body: ValkyrieBlock = module.blocks⁅module.functions⁅1⁆.body_block as usize⁆
    if !implicit_body.has_tail || implicit_body.statements.length() != 2 {
        std::types::panic("a nested semicolon must not terminate the outer tail call")
    }
    let terminated_body: ValkyrieBlock = module.blocks⁅module.functions⁅2⁆.body_block as usize⁆
    if terminated_body.has_tail || terminated_body.statements.length() != 1 {
        std::types::panic("a trailing semicolon leaves an expression statement")
    }
    let match_body: ValkyrieBlock = module.blocks⁅module.functions⁅3⁆.body_block as usize⁆
    if !match_body.has_tail || match_body.statements.length() != 0 {
        std::types::panic("the final match is a block tail")
    }
}
