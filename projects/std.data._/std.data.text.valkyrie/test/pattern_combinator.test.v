namespace std.data.text.valkyrie.test;

using std.data.text.valkyrie;

[test]
micro pattern_combinator_preserves_bindings_and_source() -> unit {
    let source: utf8 = r"micro run() { match true { case Some { field: renamed, }: 3; case 4: 5; else: 6; } }"
    match test_parse_valkyrie_source(source) {
        case Fine(module):
            if module.patterns.length() != 2 {
                std::types::panic("expected the record and literal patterns")
            }
            let pattern: ValkyriePattern = module.patterns⁅0⁆
            if pattern.text != "Some" || pattern.bindings.length() != 1 || pattern.binding_fields.length() != 1 {
                std::types::panic("record pattern lost its name or binding")
            }
            if pattern.bindings⁅0⁆ != "renamed" || pattern.binding_fields⁅0⁆ != "field" {
                std::types::panic("record binding must preserve both names")
            }
            if source.slice(pattern.span.start, pattern.span.stop - pattern.span.start) != r"Some { field: renamed, }" {
                std::types::panic("record pattern must refer to its original spelling")
            }
            if module.patterns⁅1⁆.text != "4" {
                std::types::panic("literal pattern following a record must be kept")
            }
        case Fail(diagnostic):
            std::types::panic(diagnostic.code)
    }
}
