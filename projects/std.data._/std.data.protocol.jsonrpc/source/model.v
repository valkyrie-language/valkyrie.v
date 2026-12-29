namespace std.data.protocol.jsonrpc;

using std.data.text.json.{JsonValue};

# 协议违规种类：只表达信封结构约束，不折叠 JSON 语法错误（后者由 JSON 包报告）
# 或传输失败（后者由驱动报告）。
enums JsonRpcViolation {
    NotObject
    UnsupportedVersion
    DuplicateMember
    UnknownMember
    MissingMethod
    InvalidMethod
    InvalidId
    InvalidParams
    ResultAndError
    MissingResultOrError
    InvalidError
    InvalidBatch
    EmptyBatch
}

structure JsonRpcDiagnostic {
    violation: JsonRpcViolation
    detail: utf8
}

micro jsonrpc_diagnostic(violation: JsonRpcViolation, detail: utf8) -> JsonRpcDiagnostic {
    return JsonRpcDiagnostic {
        violation: violation,
        detail: detail
    }
}

# 调用：有 `id` 成员为请求（`id` 可以是 null），无 `id` 成员为通知。通知绝不
# 产生响应；缺 id 与 id=null 由类型结构区分，不共用一个空值标记。
[tag(JsonRpcCallTag)]
unite JsonRpcCall {
    Request { id: JsonValue, method: utf8, params_present: bool, params: JsonValue }
    Notification { method: utf8, params_present: bool, params: JsonValue }
}

# 错误对象：`code` 以原始整数拼写保留，不在协议层做业务解释。
structure JsonRpcFailure {
    code_raw: utf8
    message: utf8
    data_present: bool
    data: JsonValue
}

# 响应：`result` 与 `error` 互斥且恰有一个。
[tag(JsonRpcReplyTag)]
unite JsonRpcReply {
    Result { id: JsonValue, result: JsonValue }
    Error { id: JsonValue, error: JsonRpcFailure }
}

[tag(JsonRpcMessageTag)]
unite JsonRpcMessage {
    Call { value: JsonRpcCall }
    Reply { value: JsonRpcReply }
}

# 信封：单条消息或非空批量数组（批量内每项均为合法调用或响应）。
[tag(JsonRpcEnvelopeTag)]
unite JsonRpcEnvelope {
    Single { message: JsonRpcMessage }
    Batch { messages: [JsonRpcMessage] }
}