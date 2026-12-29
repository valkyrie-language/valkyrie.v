namespace std.data.text.json5;

using std.data.{new_data_source_identity, data_outcome_value_or, data_outcome_has_errors};
using std.data.text.{TextSource, text_source_new};
using std.data.text.json.{JsonObject, JsonNumber};

[test]
micro test_json5_single_quotes_identifier_keys_hex_and_infinity() -> unit {
    let source: TextSource = text_source_new(new_data_source_identity(74, "sample.json5"), 0, "{ key: 0x10, loose: .5, big: Infinity }")
    let outcome = parse_json5(source)
    if data_outcome_has_errors(outcome) {
        panic("JSON5 identifier keys, hex and Infinity must parse")
    }
    let root = data_outcome_value_or(outcome, std.data.text.json.JsonNull)
    match root {
        case JsonObject { members, span: _ }:
            if members.length() != 3 {
                panic("three retained members expected")
            }
        case _: panic("root must be object")
    }
}

