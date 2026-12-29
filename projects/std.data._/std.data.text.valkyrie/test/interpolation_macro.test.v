namespace std.data.text.valkyrie.test;

using std.data.text.valkyrie;

[test]
micro interpolation_hole_uses_full_expression_rules() -> unit {
    let source: utf8 = """namespace sample;
micro choose(flag: bool, a: i32, b: i32) -> i32 {
    return "value: \\{ if flag { a + b } else { a - b } }"
}
"""
    match test_parse_valkyrie_source(source) {
        case Fine(module):
            if module.functions.length() != 1 {
                std::types::panic("interpolation fixture must parse as one function")
            }
        case Fail(diagnostic):
            std::types::panic(diagnostic.message)
    }
}

[test]
micro interpolation_hole_ignores_braces_inside_nested_string_and_comment() -> unit {
    let source: utf8 = """namespace sample;
micro render(a: i32) -> utf8 {
    return "value: \\{ "not a brace }" ++ # comment with }
        "x" ++ "}" }"
}
"""
    match test_parse_valkyrie_source(source) {
        case Fine(module):
            if module.functions.length() != 1 {
                std::types::panic("nested brace fixture must parse as one function")
            }
        case Fail(diagnostic):
            std::types::panic(diagnostic.message)
    }
}

[test]
micro macro_declaration_call_and_insertion_point_are_structural_nodes() -> unit {
    let source: utf8 = """namespace sample;
macro @with_trace(macro body: i32) -> i32 {
    return body
}
micro caller() -> i32 {
    return @with_trace(1)
}
<% match target %>
"""
    match test_parse_valkyrie_source(source) {
        case Fine(module):
            if module.functions.length() != 2 {
                std::types::panic("macro and caller must be indexed as declarations")
            }
        case Fail(diagnostic):
            std::types::panic(diagnostic.message)
    }
}