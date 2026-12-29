namespace std.data.text.json;

using std.data.{new_data_source_identity, data_outcome_value_or, data_outcome_has_errors};
using std.data.text.{TextSource, text_source_new};
using std.diagnostic.{new_span};

[test]
micro test_json_object_member_order_and_query() -> unit {
    let source: TextSource = text_source_new(new_data_source_identity(71, "object.json"), 0, """{"a": 1, "b": [true, null]}""")
    let outcome = parse_json(source)
    if data_outcome_has_errors(outcome) {
        panic("strict JSON object must parse")
    }
    let root: JsonValue = data_outcome_value_or(outcome, JsonNull)
    if json_object_member_count(root) != 2 {
        panic("two retained members expected")
    }
    match json_object_member_by_key(root, "a") {
        case Some(member):
            match member.value {
                case JsonNumber { raw: "1", span: _ }: ()
                case _: panic("member a must be number 1")
            }
        case None: panic("member a must be present")
    }
    match json_object_member_by_key(root, "b") {
        case Some(member):
            match json_array_at(member.value, 0) {
                case Some(JsonBoolean { value: true, span: _ }): ()
                case _: panic("first array element must be true")
            }
        case None: panic("member b must be present")
    }
}

[test]
micro test_json_duplicate_keys_are_retained() -> unit {
    let source: TextSource = text_source_new(new_data_source_identity(72, "dup.json"), 0, """{"x": 1, "x": 2}""")
    let outcome = parse_json(source)
    if data_outcome_has_errors(outcome) {
        panic("duplicate keys are retained, not rejected by parsing")
    }
    let root: JsonValue = data_outcome_value_or(outcome, JsonNull)
    if json_object_member_count(root) != 2 {
        panic("duplicate members must both be retained")
    }
    match json_object_fold(root, LastWins) {
        case Fine(folded):
            if folded.length() != 1 || folded⁅0⁆.key != "x" {
                panic("LastWins must keep one x entry")
            }
        case Fail(_): panic("LastWins must fold without defect")
    }
    match json_object_fold(root, Reject) {
        case Fine(_): panic("Reject must reject duplicate keys")
        case Fail(_): ()
    }
}

[test]
micro test_json_encode_rejects_non_finite_number() -> unit {
    let value: JsonValue = JsonNumber { raw: "NaN", span: new_span(0, 3) }
    match json_encode(value) {
        case Fine(_): panic("NaN must not encode as JSON")
        case Fail(_): ()
    }
}


