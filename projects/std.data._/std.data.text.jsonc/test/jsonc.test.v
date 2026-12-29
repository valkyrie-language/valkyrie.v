namespace std.data.text.jsonc;

using std.data.{new_data_source_identity, data_outcome_value_or, data_outcome_has_errors};
using std.data.text.{TextSource, text_source_new};
using std.data.text.json.{JsonObject, JsonArray};

[test]
micro test_jsonc_comments_and_trailing_comma() -> unit {
    let source: TextSource = text_source_new(new_data_source_identity(73, "sample.jsonc"), 0, """// note\n{ "a": [1, 2, ], }""")
    let outcome = parse_jsonc(source)
    if data_outcome_has_errors(outcome) {
        panic("JSONC comments and trailing commas must parse")
    }
    let root = data_outcome_value_or(outcome, std.data.text.json.JsonNull)
    match root {
        case JsonObject { members, span: _ }:
            if members.length() != 1 {
                panic("one retained member expected")
            }
        case _: panic("root must be object")
    }
}


