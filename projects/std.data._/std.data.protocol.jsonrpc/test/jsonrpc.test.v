namespace std.data.protocol.jsonrpc;

using std.data.{new_data_source_identity, DataOutcome, data_outcome_value_or, data_outcome_has_errors};
using std.data.text.{TextSource, text_source_new};
using std.data.text.json.{JsonValue, JsonNull, parse_json, json_object_member_by_key};
using std.types.{Result, Fine, Fail, Option, Some, None};

private micro jsonrpc_test_source(text: utf8) -> TextSource {
    return text_source_new(new_data_source_identity(901, "jsonrpc.json"), 0, text)
}

[test]
micro test_jsonrpc_request_and_notification_distinguish_missing_id_from_null_id() -> unit {
    let request_source: TextSource = jsonrpc_test_source("""{"jsonrpc":"2.0","method":"add","params":[1,2],"id":7}""")
    match jsonrpc_decode_text(request_source) {
        case Fine(envelope):
            match envelope {
                case Single { message }:
                    match message {
                        case Call { value }:
                            match value {
                                case Request { id: _, method, params_present, params: _ }:
                                    if method != "add" || !params_present {
                                        panic("request fields must be retained")
                                    }
                                case Notification { method: _, params_present: _, params: _ }:
                                    panic("id member marks a request")
                            }
                        case Reply { value: _ }: panic("call expected")
                    }
                case Batch { messages: _ }: panic("single envelope expected")
            }
        case Partial { value: _, diagnostics: _ }: panic("valid envelope must not be partial")
        case Failed { diagnostics: _ }: panic("valid envelope must decode")
    }
    let notification_source: TextSource = jsonrpc_test_source("""{"jsonrpc":"2.0","method":"note"}""")
    match jsonrpc_decode_text(notification_source) {
        case Fine(envelope):
            if jsonrpc_envelope_requires_response(envelope) {
                panic("notification must not require a response")
            }
        case Partial { value: _, diagnostics: _ }: panic("valid notification must not be partial")
        case Failed { diagnostics: _ }: panic("valid notification must decode")
    }
    let null_id_source: TextSource = jsonrpc_test_source("""{"jsonrpc":"2.0","method":"note","id":null}""")
    match jsonrpc_decode_text(null_id_source) {
        case Fine(envelope):
            if !jsonrpc_envelope_requires_response(envelope) {
                panic("id null is a request and requires a response")
            }
            match envelope {
                case Single { message }:
                    match message {
                        case Call { value }:
                            if !jsonrpc_call_is_request(value) {
                                panic("id null must be Request")
                            }
                        case Reply { value: _ }: panic("call expected")
                    }
                case Batch { messages: _ }: panic("single envelope expected")
            }
        case Partial { value: _, diagnostics: _ }: panic("id null request must not be partial")
        case Failed { diagnostics: _ }: panic("id null request must decode")
    }
}

[test]
micro test_jsonrpc_batch_and_reply_validation() -> unit {
    let batch_source: TextSource = jsonrpc_test_source("""[{"jsonrpc":"2.0","method":"a","id":1},{"jsonrpc":"2.0","method":"b"}]""")
    match jsonrpc_decode_text(batch_source) {
        case Fine(envelope):
            match envelope {
                case Single { message: _ }: panic("batch expected")
                case Batch { messages }:
                    if messages.length() != 2 {
                        panic("two batch entries expected")
                    }
            }
        case Partial { value: _, diagnostics: _ }: panic("valid batch must not be partial")
        case Failed { diagnostics: _ }: panic("valid batch must decode")
    }
    let bad_source: TextSource = jsonrpc_test_source("""{"jsonrpc":"2.0","method":"x","id":1,"result":2}""")
    if !data_outcome_has_errors(jsonrpc_decode_text(bad_source)) {
        panic("call with result member and no error must be rejected")
    }
    let reply_source: TextSource = jsonrpc_test_source("""{"jsonrpc":"2.0","id":1,"result":{"ok":true}}""")
    match jsonrpc_decode_text(reply_source) {
        case Fine(envelope):
            match envelope {
                case Single { message }:
                    match message {
                        case Reply { value }:
                            if !jsonrpc_reply_correlates(value, jsonrpc_request_id_for_test()) {
                                panic("reply id must correlate with request id")
                            }
                        case Call { value: _ }: panic("reply expected")
                    }
                case Batch { messages: _ }: panic("single envelope expected")
            }
        case Partial { value: _, diagnostics: _ }: panic("valid reply must not be partial")
        case Failed { diagnostics: _ }: panic("valid reply must decode")
    }
}

private micro jsonrpc_request_id_for_test() -> JsonValue {
    return jsonrpc_number_value("1")
}