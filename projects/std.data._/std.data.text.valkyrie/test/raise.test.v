namespace std.data.text.valkyrie.test;

using std.data.text.valkyrie;

micro raise_payload_arity(module: ValkyrieModule, statement: i32) -> i32 {
    match module.statements⁅statement as usize⁆.kind {
        case Raise { value }:
            match module.expressions⁅value as usize⁆.kind {
                case UnitLiteral: return 0
                case TupleLiteral { elements }: return elements.length() as i32
                else: return -1
            }
        else: return -1
    }
}

micro first_raise_payload_arity(source: utf8) -> i32 {
    match test_parse_valkyrie_source(source) {
        case Fine(module): return raise_payload_arity(module, 0)
        case Fail(error): return -1
    }
}

[test]
micro raise_parentheses_are_tuple_payloads() -> unit {
    if first_raise_payload_arity(r"micro run() { raise() }") != 0 { std::types::panic("empty tuple") }
    if first_raise_payload_arity(r"micro run() { raise(1) }") != 1 { std::types::panic("single element") }
    if first_raise_payload_arity(r"micro run() { raise(1,) }") != 1 { std::types::panic("trailing comma") }
    if first_raise_payload_arity(r"micro run() { raise(1, 2) }") != 2 { std::types::panic("two elements") }
    if first_raise_payload_arity(r"micro run() { match true { case true: raise(3); else: raise(); } }") != 1 {
        std::types::panic("match arm raise")
    }
}

[test]
micro raw_raise_bypasses_keyword_classification() -> unit {
    let source: utf8 = r"micro `raise`(value: i32) -> i32 { return value } micro run() -> i32 { return `raise`((7)) }"
    match test_parse_valkyrie_source(source) {
        case Fine(module):
            if module.functions⁅0⁆.name.name != "raise" { std::types::panic("raw name was changed") }
            let body: ValkyrieBlock = module.blocks⁅module.functions⁅1⁆.body_block as usize⁆
            match module.statements⁅body.statements⁅0⁆ as usize⁆.kind {
                case Return { has_value, value }:
                    match module.expressions⁅value as usize⁆.kind {
                        case Call { callee, arguments }:
                            match module.expressions⁅callee as usize⁆.kind {
                                case Name { path, applied_types }: if path != "raise" { std::types::panic("call target changed") }
                                else: std::types::panic("expected a name")
                            }
                        else: std::types::panic("raw name must remain a call")
                    }
                else: std::types::panic("expected a return statement")
            }
        case Fail(error): std::types::panic(error.code)
    }
}

[test]
micro bare_raise_cannot_be_named_or_take_a_scalar() -> unit {
    let invalid_sources: [utf8] = [r"micro run() { raise 7 }", r"micro raise() {}", r"micro run() { let value = raise() }"]
    let mut i: usize = 0
    while i < invalid_sources.length() {
        match test_parse_valkyrie_source(invalid_sources⁅i⁆) {
            case Fine(module): std::types::panic("invalid bare raise was accepted")
            case Fail(error):
                if i == 0 && error.code != "valkyrie.parse.raise_tuple" { std::types::panic(error.code) }
        }
        i = i + 1
    }
}
