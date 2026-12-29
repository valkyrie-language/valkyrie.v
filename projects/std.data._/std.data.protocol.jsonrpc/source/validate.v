namespace std.data.protocol.jsonrpc;

using std.collection.{ArrayList};

using std.data.{DataOutcome, data_outcome_of, data_outcome_partial, data_outcome_failed};

using std.data.text.{TextSource};

using std.data.text.json.{
    JsonValue,
    JsonMember,
    JsonObject,
    JsonArray,
    JsonString,
    JsonNumber,
    JsonNull,
    json_object_members,
    json_object_member_by_key,
    json_array_members,
    parse_json
};

using std.diagnostic.{Diagnostic, Error, new_span};

using std.types.{Result, Fine, Fail, Option, Some, None};

private micro jsonrpc_has_duplicate_key(members: [JsonMember]) -> bool {
    let mut i: usize = 0
    while i < members.length() {
        let mut j: usize = i + 1
        while j < members.length() {
            if members⁅i⁆.key == members⁅j⁆.key {
                return true
            }
            j = j + 1
        }
        i = i + 1
    }
    return false
}

private micro jsonrpc_object_members(value: JsonValue) -> Option<[JsonMember]> {
    match value {
        case JsonObject { members, span: _ }: return Some(members)
        case _: return None
    }
}

private micro jsonrpc_string_of(value: JsonValue) -> Option<utf8> {
    match value {
        case JsonString { raw: _, decoded, span: _ }: return Some(decoded)
        case _: return None
    }
}

private micro jsonrpc_number_raw(value: JsonValue) -> Option<utf8> {
    match value {
        case JsonNumber { raw, span: _ }: return Some(raw)
        case _: return None
    }
}

private micro jsonrpc_is_valid_id(value: JsonValue) -> bool {
    match value {
        case JsonNull: return true
        case JsonString { raw: _, decoded: _, span: _ }: return true
        case JsonNumber { raw: _, span: _ }: return true
        case _: return false
    }
}

private micro jsonrpc_is_valid_params(value: JsonValue) -> bool {
    match value {
        case JsonObject { members: _, span: _ }: return true
        case JsonArray { members: _, span: _ }: return true
        case _: return false
    }
}

private micro jsonrpc_is_integer_spelling(raw: utf8) -> bool {
    let length: usize = raw.byte_length()
    if length == 0 {
        return false
    }
    let mut i: usize = 0
    if raw.byte_at(i) == 0x2D {
        i = i + 1
        if i >= length {
            return false
        }
    }
    while i < length {
        let byte: u8 = raw.byte_at(i)
        if byte < 0x30 || byte > 0x39 {
            return false
        }
        i = i + 1
    }
    return true
}

private micro jsonrpc_version_is_two(value: JsonValue) -> bool {
    match jsonrpc_string_of(value) {
        case Some(text): return text == "2.0"
        case None: return false
    }
}

private micro jsonrpc_member_allowed(members: [JsonMember], key: utf8) -> bool {
    let mut i: usize = 0
    while i < members.length() {
        if members⁅i⁆.key == key {
            return true
        }
        i = i + 1
    }
    return false
}

private micro jsonrpc_all_members_allowed(members: [JsonMember], allowed: [utf8]) -> Option<utf8> {
    let mut i: usize = 0
    while i < members.length() {
        let key: utf8 = members⁅i⁆.key
        let mut ok: bool = false
        let mut j: usize = 0
        while j < allowed.length() {
            if allowed⁅j⁆ == key {
                ok = true
            }
            j = j + 1
        }
        if !ok {
            return Some(key)
        }
        i = i + 1
    }
    return None
}

# 校验调用信封。`method` 必须为非空字符串；`id` 存在（允许 null）即请求，
# 无 `id` 成员即通知。返回结构化调用或首个违规。
micro jsonrpc_validate_call(value: JsonValue) -> Result<JsonRpcCall, JsonRpcDiagnostic> {
    let members: [JsonMember] = match jsonrpc_object_members(value) {
        case Some(found): found
        case None: return Fail(jsonrpc_diagnostic(NotObject, "JSON-RPC call must be an object"))
    }
    if jsonrpc_has_duplicate_key(members) {
        return Fail(jsonrpc_diagnostic(DuplicateMember, "JSON-RPC call has duplicate members"))
    }
    let allowed_call: [utf8] = ["jsonrpc", "method", "params", "id"]
    match jsonrpc_all_members_allowed(members, allowed_call) {
        case Some(extra): return Fail(jsonrpc_diagnostic(UnknownMember, extra))
        case None: ()
    }
    match json_object_member_by_key(value, "jsonrpc") {
        case Some(version_member):
            if !jsonrpc_version_is_two(version_member.value) {
                return Fail(jsonrpc_diagnostic(UnsupportedVersion, "jsonrpc member must be the string 2.0"))
            }
        case None: return Fail(jsonrpc_diagnostic(UnsupportedVersion, "missing jsonrpc member"))
    }
    let method: utf8 = match json_object_member_by_key(value, "method") {
        case Some(method_member):
            match jsonrpc_string_of(method_member.value) {
                case Some(text):
                    if text.byte_length() == 0 {
                        return Fail(jsonrpc_diagnostic(InvalidMethod, "method must not be empty"))
                    }
                    text
                case None: return Fail(jsonrpc_diagnostic(InvalidMethod, "method must be a string"))
            }
        case None: return Fail(jsonrpc_diagnostic(MissingMethod, "JSON-RPC call requires method"))
    }
    let mut params_present: bool = false
    let mut params_value: JsonValue = JsonNull
    match json_object_member_by_key(value, "params") {
        case Some(params_member):
            if !jsonrpc_is_valid_params(params_member.value) {
                return Fail(jsonrpc_diagnostic(InvalidParams, "params must be an object or array"))
            }
            params_present = true
            params_value = params_member.value
        case None: ()
    }
    match json_object_member_by_key(value, "id") {
        case Some(id_member):
            if !jsonrpc_is_valid_id(id_member.value) {
                return Fail(jsonrpc_diagnostic(InvalidId, "id must be string, number or null"))
            }
            return Fine(Request {
                id: id_member.value,
                method: method,
                params_present: params_present,
                params: params_value
            })
        case None:
            return Fine(Notification {
                method: method,
                params_present: params_present,
                params: params_value
            })
    }
}

# 校验错误对象：必须为对象，允许成员 code/message/data；code 为整数拼写，
# message 为字符串；data 任意（仅记录是否出现）。
private micro jsonrpc_validate_error(value: JsonValue) -> Result<JsonRpcFailure, JsonRpcDiagnostic> {
    let members: [JsonMember] = match jsonrpc_object_members(value) {
        case Some(found): found
        case None: return Fail(jsonrpc_diagnostic(InvalidError, "error must be an object"))
    }
    if jsonrpc_has_duplicate_key(members) {
        return Fail(jsonrpc_diagnostic(DuplicateMember, "error object has duplicate members"))
    }
    let allowed_error: [utf8] = ["code", "message", "data"]
    match jsonrpc_all_members_allowed(members, allowed_error) {
        case Some(extra): return Fail(jsonrpc_diagnostic(UnknownMember, extra))
        case None: ()
    }
    let code_raw: utf8 = match json_object_member_by_key(value, "code") {
        case Some(code_member):
            match jsonrpc_number_raw(code_member.value) {
                case Some(raw):
                    if !jsonrpc_is_integer_spelling(raw) {
                        return Fail(jsonrpc_diagnostic(InvalidError, "error code must be an integer"))
                    }
                    raw
                case None: return Fail(jsonrpc_diagnostic(InvalidError, "error code must be a number"))
            }
        case None: return Fail(jsonrpc_diagnostic(InvalidError, "error object requires code"))
    }
    let message: utf8 = match json_object_member_by_key(value, "message") {
        case Some(message_member):
            match jsonrpc_string_of(message_member.value) {
                case Some(text): text
                case None: return Fail(jsonrpc_diagnostic(InvalidError, "error message must be a string"))
            }
        case None: return Fail(jsonrpc_diagnostic(InvalidError, "error object requires message"))
    }
    let mut data_present: bool = false
    let mut data_value: JsonValue = JsonNull
    match json_object_member_by_key(value, "data") {
        case Some(data_member):
            data_present = true
            data_value = data_member.value
        case None: ()
    }
    return Fine(JsonRpcFailure {
        code_raw: code_raw,
        message: message,
        data_present: data_present,
        data: data_value
    })
}

# 校验响应信封：必须有 id 且 result/error 恰有一个。
micro jsonrpc_validate_reply(value: JsonValue) -> Result<JsonRpcReply, JsonRpcDiagnostic> {
    let members: [JsonMember] = match jsonrpc_object_members(value) {
        case Some(found): found
        case None: return Fail(jsonrpc_diagnostic(NotObject, "JSON-RPC reply must be an object"))
    }
    if jsonrpc_has_duplicate_key(members) {
        return Fail(jsonrpc_diagnostic(DuplicateMember, "JSON-RPC reply has duplicate members"))
    }
    let allowed_reply: [utf8] = ["jsonrpc", "id", "result", "error"]
    match jsonrpc_all_members_allowed(members, allowed_reply) {
        case Some(extra): return Fail(jsonrpc_diagnostic(UnknownMember, extra))
        case None: ()
    }
    match json_object_member_by_key(value, "jsonrpc") {
        case Some(version_member):
            if !jsonrpc_version_is_two(version_member.value) {
                return Fail(jsonrpc_diagnostic(UnsupportedVersion, "jsonrpc member must be the string 2.0"))
            }
        case None: return Fail(jsonrpc_diagnostic(UnsupportedVersion, "missing jsonrpc member"))
    }
    let id: JsonValue = match json_object_member_by_key(value, "id") {
        case Some(id_member):
            if !jsonrpc_is_valid_id(id_member.value) {
                return Fail(jsonrpc_diagnostic(InvalidId, "id must be string, number or null"))
            }
            id_member.value
        case None: return Fail(jsonrpc_diagnostic(InvalidId, "JSON-RPC reply requires id"))
    }
    let result_member: Option<JsonMember> = json_object_member_by_key(value, "result")
    let error_member: Option<JsonMember> = json_object_member_by_key(value, "error")
    match result_member {
        case Some(result_found):
            match error_member {
                case Some(error_found):
                    return Fail(jsonrpc_diagnostic(ResultAndError, "reply must not carry both result and error"))
                case None: ()
            }
            return Fine(Result {
                id: id,
                result: result_found.value
            })
        case None:
            match error_member {
                case Some(error_found):
                    match jsonrpc_validate_error(error_found.value) {
                        case Fine(failure): return Fine(Error { id: id, error: failure })
                        case Fail(diagnostic): return Fail(diagnostic)
                    }
                case None: return Fail(jsonrpc_diagnostic(MissingResultOrError, "reply requires result or error"))
            }
    }
}

# 校验单条消息：带 method 成员按调用校验，否则按响应校验。
micro jsonrpc_validate_message(value: JsonValue) -> Result<JsonRpcMessage, JsonRpcDiagnostic> {
    match json_object_member_by_key(value, "method") {
        case Some(_method_member):
            match jsonrpc_validate_call(value) {
                case Fine(call): return Fine(Call { value: call })
                case Fail(diagnostic): return Fail(diagnostic)
            }
        case None:
            match jsonrpc_validate_reply(value) {
                case Fine(reply): return Fine(Reply { value: reply })
                case Fail(diagnostic): return Fail(diagnostic)
            }
    }
}

# 校验信封：对象为单条消息；数组为非空批量，每项均须独立合法。
micro jsonrpc_validate_envelope(value: JsonValue) -> Result<JsonRpcEnvelope, JsonRpcDiagnostic> {
    match value {
        case JsonObject { members: _, span: _ }:
            match jsonrpc_validate_message(value) {
                case Fine(message): return Fine(Single { message: message })
                case Fail(diagnostic): return Fail(diagnostic)
            }
        case JsonArray { members, span: _ }:
            if members.length() == 0 {
                return Fail(jsonrpc_diagnostic(EmptyBatch, "JSON-RPC batch must not be empty"))
            }
            let mut messages: ArrayList<JsonRpcMessage> = ArrayList::new(members.length())
            let mut index: usize = 0
            while index < members.length() {
                match jsonrpc_validate_message(members⁅index⁆) {
                    case Fine(message): messages.push(message)
                    case Fail(diagnostic): return Fail(diagnostic)
                }
                index = index + 1
            }
            return Fine(Batch { messages: messages.to_array() })
        case _: return Fail(jsonrpc_diagnostic(NotObject, "JSON-RPC envelope must be object or array"))
    }
}

private micro jsonrpc_protocol_diagnostic_row(diagnostic: JsonRpcDiagnostic) -> Diagnostic {
    let message: utf8 = match diagnostic.violation {
        case NotObject: "JSON-RPC message must be object or array"
        case UnsupportedVersion: "unsupported JSON-RPC version"
        case DuplicateMember: "duplicate JSON-RPC member"
        case UnknownMember: "unknown JSON-RPC member"
        case MissingMethod: "missing JSON-RPC method"
        case InvalidMethod: "invalid JSON-RPC method"
        case InvalidId: "invalid JSON-RPC id"
        case InvalidParams: "invalid JSON-RPC params"
        case ResultAndError: "JSON-RPC reply carries both result and error"
        case MissingResultOrError: "JSON-RPC reply lacks result and error"
        case InvalidError: "invalid JSON-RPC error object"
        case InvalidBatch: "invalid JSON-RPC batch entry"
        case EmptyBatch: "empty JSON-RPC batch"
    }
    return Diagnostic {
        code: "std.data.protocol.jsonrpc.violation",
        severity: Error,
        message: message,
        span: new_span(0, 0),
        related: new_span(0, 0)
    }
}

# 从已定界的文本解码信封：JSON 语法由 JSON 包负责，本层只做信封约束；
# 失败结果保留阶段区分（JSON 语法诊断或协议违规诊断）。
micro jsonrpc_decode_text(source: TextSource) -> DataOutcome<JsonRpcEnvelope> {
    let parsed: DataOutcome<JsonValue> = parse_json(source)
    match parsed {
        case Fine(value):
            match jsonrpc_validate_envelope(value) {
                case Fine(envelope): return data_outcome_of::<JsonRpcEnvelope>(envelope)
                case Fail(diagnostic): return data_outcome_failed::<JsonRpcEnvelope>([jsonrpc_protocol_diagnostic_row(diagnostic)])
            }
        case Partial(value, diagnostics):
            match jsonrpc_validate_envelope(value) {
                case Fine(envelope): return data_outcome_partial::<JsonRpcEnvelope>(envelope, diagnostics)
                case Fail(diagnostic):
                    let mut combined: ArrayList<Diagnostic> = ArrayList::new(diagnostics.length() + 1)
                    let mut index: usize = 0
                    while index < diagnostics.length() {
                        combined.push(diagnostics⁅index⁆)
                        index = index + 1
                    }
                    combined.push(jsonrpc_protocol_diagnostic_row(diagnostic))
                    return data_outcome_failed::<JsonRpcEnvelope>(combined.to_array())
            }
        case Failed(diagnostics):
            return data_outcome_failed::<JsonRpcEnvelope>(diagnostics)
    }
}