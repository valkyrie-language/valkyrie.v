namespace std.data.protocol.jsonrpc;

# JSON-RPC 2.0 协议层（消息信封、成员约束、ID 关联与批量语义）。
#
# 边界：
# - JSON 包负责值的语法与编码（`std.data.text.json`）；本包只消费已解析的
#   `JsonValue` 或由调用方定界的文本，不重新实现 JSON 词法。
# - 本包不规定传输分隔：消息边界由 HTTP 实体、WebSocket 消息、内存帧或其它
#   已定界输入提供；不打开 socket、不等待时钟、不实现方法路由/鉴权/业务。
# - `params` 与 `result` 保持结构化 `JsonValue`，编码时由 JSON writer 一次
#   编码；不得先编码成 JSON 字符串再塞回信封。
# - 严格子集：信封重复成员拒绝；`jsonrpc` 必须为字符串 "2.0"；调用必须有
#   非空字符串 `method`；`id` 缺省为通知、`id: null` 为请求（两者不等价）；
#   响应必须有 `id` 且 `result`/`error` 恰好一个。