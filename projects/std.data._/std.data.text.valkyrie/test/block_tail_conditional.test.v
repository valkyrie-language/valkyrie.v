namespace std.data.text.valkyrie.test;

using std.data.text.valkyrie;

[test]
micro block_tail_without_a_final_else_is_a_statement() -> unit {
    let source: utf8 = r"micro update(value: bool) -> unit { if value { 1 } else if false { 2 } } micro choose(value: bool) -> i64 { if value { 1 } else { 2 } }"
    match test_parse_valkyrie_source(source) {
        case Fine(module):
            let statement_body: ValkyrieBlock = module.blocks⁅module.functions⁅0⁆.body_block as usize⁆
            if statement_body.has_tail || statement_body.statements.length() != 1 {
                std::types::panic("incomplete conditional chain must be a statement")
            }
            match module.statements⁅statement_body.statements⁅0⁆ as usize⁆.kind {
                case If { condition, then_block, has_else, else_block }:
                    if !has_else { std::types::panic("statement lost its else-if branch") }
                else: std::types::panic("expected a conditional statement")
            }
            let expression_body: ValkyrieBlock = module.blocks⁅module.functions⁅1⁆.body_block as usize⁆
            if !expression_body.has_tail { std::types::panic("complete conditional lost its value") }
            match module.expressions⁅expression_body.tail as usize⁆.kind {
                case IfExpr { condition, then_block, has_else, else_block }:
                    if !has_else { std::types::panic("expression lost its else branch") }
                else: std::types::panic("expected a conditional expression")
            }
        case Fail(error): std::types::panic(error.code)
    }
}
