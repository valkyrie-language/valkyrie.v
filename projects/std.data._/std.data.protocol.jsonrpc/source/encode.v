namespace std.data.protocol.jsonrpc;

using std.collection.{ArrayList};

using std.data.text.json.{
    JsonValue,
    JsonMember,
    JsonNull,
    JsonNumber,
    JsonString,
    JsonObject,
    JsonArray,
    json_value_span,
    json_encode
};

using std.diagnostic.{Span, new_span};

using std.types.{Result, Fine, Fail, Option, Some, None};

micro jsonrpc_null_value() -> JsonValue {
    return JsonNull
}

micro jsonrpc_string_value(text: utf8) -> JsonValue {
    return JsonString {
        raw: text,
        decoded: text,
        span: new_span(0, 0)
    }
}

micro jsonrpc_number_value(raw: utf8) -> JsonValue {
    return JsonNumber {
        raw: raw,
        span: new_span(0, 0)
    }
}

private micro jsonrpc_member(key: utf8, value: JsonValue) -> JsonMember {
    return JsonMember {
        key: key,
        key_raw: key,
        key_span: new_span(0, 0),
        value: value,
        value_span: json_value_span(value)
    }
}

private micro jsonrpc_version_member() -> JsonMember {
    return jsonrpc_member("jsonrpc", jsonrpc_string_value("2.0"))
}

# 结构化值 `params` / `result` 直接作为 JSON 成员加入，不做字符串预编码。
micro jsonrpc_call_to_value(call: JsonRpcCall) -> JsonValue {
    match call {
        case Request { id: request_id, method, params_present, params }:
            let mut members: ArrayList<JsonMember> = ArrayList::new(4)
            members.push(jsonrpc_version_member())
            members.push(jsonrpc_member("method", jsonrpc_string_value(method)))
            if params_present {
                members.push(jsonrpc_member("params", params))
            }
            members.push(jsonrpc_member("id", request_id))
            return JsonObject {
                members: members.to_array(),
                span: new_span(0, 0)
            }
        case Notification { method, params_present, params }:
            let mut members: ArrayList<JsonMember> = ArrayList::new(3)
            members.push(jsonrpc_version_member())
            members.push(jsonrpc_member("method", jsonrpc_string_value(method)))
            if params_present {
                members.push(jsonrpc_member("params", params))
            }
            return JsonObject {
                members: members.to_array(),
                span: new_span(0, 0)
            }
    }
}

private micro jsonrpc_failure_to_value(failure: JsonRpcFailure) -> JsonValue {
    let mut members: ArrayList<JsonMember> = ArrayList::new(3)
    members.push(jsonrpc_member("code", jsonrpc_number_value(failure.code_raw)))
    members.push(jsonrpc_member("message", jsonrpc_string_value(failure.message)))
    if failure.data_present {
        members.push(jsonrpc_member("data", failure.data))
    }
    return JsonObject {
        members: members.to_array(),
        span: new_span(0, 0)
    }
}

micro jsonrpc_reply_to_value(reply: JsonRpcReply) -> JsonValue {
    match reply {
        case Result { id: reply_id, result }:
            let mut members: ArrayList<JsonMember> = ArrayList::new(3)
            members.push(jsonrpc_version_member())
            members.push(jsonrpc_member("id", reply_id))
            members.push(jsonrpc_member("result", result))
            return JsonObject {
                members: members.to_array(),
                span: new_span(0, 0)
            }
        case Error { id: reply_id, error }:
            let mut members: ArrayList<JsonMember> = ArrayList::new(3)
            members.push(jsonrpc_version_member())
            members.push(jsonrpc_member("id", reply_id))
            members.push(jsonrpc_member("error", jsonrpc_failure_to_value(error)))
            return JsonObject {
                members: members.to_array(),
                span: new_span(0, 0)
            }
    }
}

micro jsonrpc_message_to_value(message: JsonRpcMessage) -> JsonValue {
    match message {
        case Call { value }: return jsonrpc_call_to_value(value)
        case Reply { value }: return jsonrpc_reply_to_value(value)
    }
}

micro jsonrpc_envelope_to_value(envelope: JsonRpcEnvelope) -> JsonValue {
    match envelope {
        case Single { message }: return jsonrpc_message_to_value(message)
        case Batch { messages }:
            let mut entries: ArrayList<JsonValue> = ArrayList::new(messages.length())
            let mut index: usize = 0
            while index < messages.length() {
                entries.push(jsonrpc_message_to_value(messages⁅index⁆))
                index = index + 1
            }
            return JsonArray {
                members: entries.to_array(),
                span: new_span(0, 0)
            }
    }
}

# 信封编码只调用 JSON writer 一次；params/result 已是结构化值，不二次编码。
micro jsonrpc_envelope_encode(envelope: JsonRpcEnvelope) -> Result<utf8, utf8> {
    return json_encode(jsonrpc_envelope_to_value(envelope))
}

micro jsonrpc_call_encode(call: JsonRpcCall) -> Result<utf8, utf8> {
    return json_encode(jsonrpc_call_to_value(call))
}

micro jsonrpc_reply_encode(reply: JsonRpcReply) -> Result<utf8, utf8> {
    return json_encode(jsonrpc_reply_to_value(reply))
}

# id 相等判定：null 与 null、字符串按解码值、数字按原始拼写；类型不同不等价。
micro jsonrpc_id_equal(left: JsonValue, right: JsonValue) -> bool {
    match left {
        case JsonNull:
            match right {
                case JsonNull: return true
                case _: return false
            }
        case JsonString { raw: _, decoded: left_text, span: _ }:
            match right {
                case JsonString { raw: _, decoded: right_text, span: _ }: return left_text == right_text
                case _: return false
            }
        case JsonNumber { raw: left_raw, span: _ }:
            match right {
                case JsonNumber { raw: right_raw, span: _ }: return left_raw == right_raw
                case _: return false
            }
        case _: return false
    }
}

micro jsonrpc_reply_id(reply: JsonRpcReply) -> JsonValue {
    match reply {
        case Result { id: reply_id, result: _ }: return reply_id
        case Error { id: reply_id, error: _ }: return reply_id
    }
}

# 请求与响应的关联：响应 id 必须与未完成请求的 id 相等。乱序响应由调用方
# 用未完成请求表按本判定匹配，不按到达顺序猜测。
micro jsonrpc_reply_correlates(reply: JsonRpcReply, request_id: JsonValue) -> bool {
    return jsonrpc_id_equal(jsonrpc_reply_id(reply), request_id)
}

micro jsonrpc_call_is_request(call: JsonRpcCall) -> bool {
    match call {
        case Request { id: _, method: _, params_present: _, params: _ }: return true
        case Notification { method: _, params_present: _, params: _ }: return false
    }
}

# 只有携带请求的信封才需要响应；纯通知（含纯通知批量）绝不产生响应。
micro jsonrpc_envelope_requires_response(envelope: JsonRpcEnvelope) -> bool {
    match envelope {
        case Single { message }:
            match message {
                case Call { value }: return jsonrpc_call_is_request(value)
                case Reply { value: _ }: return false
            }
        case Batch { messages }:
            let mut index: usize = 0
            while index < messages.length() {
                match messages⁅index⁆ {
                    case Call { value }:
                        if jsonrpc_call_is_request(value) {
                            return true
                        }
                    case Reply { value: _ }: ()
                }
                index = index + 1
            }
            return false
    }
}