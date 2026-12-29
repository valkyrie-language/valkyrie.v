namespace std.data.text.valkyrie.test;

using std.data.text.valkyrie;

[test]
micro bare_nested_type_arguments_have_the_same_call_target_as_explicit_arguments() -> unit {
    let source: utf8 = r"micro bare(value: i64) -> i64 { return select<Box<Box<i64>>, i64>(value) } micro explicit(value: i64) -> i64 { return select::<Box<Box<i64>>, i64>(value) }"
    match test_parse_valkyrie_source(source) {
        case Fine(module):
            let mut function_index: usize = 0
            while function_index < module.functions.length() {
                let body: ValkyrieBlock = module.blocks⁅module.functions⁅function_index⁆.body_block as usize⁆
                match module.statements⁅body.statements⁅0⁆ as usize⁆.kind {
                    case Return { has_value, value }:
                        match module.expressions⁅value as usize⁆.kind {
                            case Call { callee, arguments }:
                                let target: ValkyrieExpression = module.expressions⁅callee as usize⁆
                                match target.kind {
                                    case Name { path, applied_types }:
                                        if path != "select" || applied_types.length() != 2 { std::types::panic("type arguments changed the call target") }
                                        if applied_types⁅0⁆.text != "Box<Box<i64>>" || applied_types⁅1⁆.text != "i64" || applied_types⁅0⁆.syntax < 0 || applied_types⁅1⁆.syntax < 0 {
                                            std::types::panic("missing type argument syntax")
                                        }
                                        if target.span.stop + "(value)".length() != module.expressions⁅value as usize⁆.span.stop {
                                            std::types::panic("target span must end before the call arguments")
                                        }
                                    else: std::types::panic("expected a name")
                                }
                            else: std::types::panic("expected a call")
                        }
                    else: std::types::panic("expected a return")
                }
                function_index = function_index + 1
            }
        case Fail(error): std::types::panic(error.code)
    }
}
