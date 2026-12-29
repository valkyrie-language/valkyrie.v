namespace std.data.text.json;

using std.data.{new_data_source_identity, data_outcome_value_or, data_outcome_has_errors};
using std.data.text.{TextSource, text_source_new};
using std.diagnostic.{new_span};
using std.text.{Utf8Builder};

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
micro test_json_non_ascii_string_is_sliced_by_utf8_bytes() -> unit {
    let source: TextSource = text_source_new(new_data_source_identity(73, "unicode.json"), 0, """{"k":"中文😀"}""")
    let outcome = parse_json(source)
    if data_outcome_has_errors(outcome) {
        panic("non-ASCII JSON string must parse")
    }
    let root: JsonValue = data_outcome_value_or(outcome, JsonNull)
    match json_object_member_by_key(root, "k") {
        case Some(member):
            match member.value {
                case JsonString { raw: _, decoded, span: _ }:
                    if decoded != "中文😀" {
                        panic("decoded non-ASCII JSON string must preserve all scalars")
                    }
                case _: panic("member k must be a string")
            }
        case None: panic("member k must be present")
    }
}

[test]
micro test_json_encode_preserves_non_ascii_string() -> unit {
    let mut quoted_builder: Utf8Builder = Utf8Builder::new(12)
    quoted_builder.append('"')
    quoted_builder.append("中文😀")
    quoted_builder.append('"')
    let quoted: utf8 = quoted_builder.build()
    let value: JsonValue = JsonString { raw: quoted, decoded: "中文😀", span: new_span(0, 8) }
    match json_encode(value) {
        case Fine(text):
            if text != quoted {
                panic("encoded non-ASCII JSON string must keep UTF-8 scalars intact")
            }
        case Fail(_): panic("non-ASCII JSON string must encode")
    }
}

[test]
micro test_json_encode_rejects_non_json_number_spelling() -> unit {
    let value: JsonValue = JsonNumber { raw: "0x10", span: new_span(0, 4) }
    match json_encode(value) {
        case Fine(_): panic("hexadecimal spelling must not encode as strict JSON")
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


