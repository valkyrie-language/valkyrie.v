namespace std.data.protocol.http;

# std.data.protocol.http：HTTP/1.1 报文模型、协议分帧裁决与严格子集。
#
# 边界：
# - `protocol.v` 拥有报文结构、起始行/头部规则、`validate_framing`、`frame_body`
#   及读/写报文入口；只依赖 `std.io` 的 Reader/Writer 抽象，不认识 socket、
#   TLS、fd、URL 或业务对象。
# - `driver.v` 是同包可选 I/O 驱动适配（`exchange`/`get`/`post`/`put`/`delete`），
#   由调用方提供连接对象并负责生命周期；协议状态与分帧裁决不依赖该驱动。
# - 实体是不透明字节，JSON/文本/对象恢复是调用方在字节之上的显式选择。
# - 严格子集：重复 `Content-Length` 拒绝、未支持的 `Transfer-Encoding` 拒绝、
#   调用方不得私设分帧头、头名/值含 CR/LF 拒绝；HEAD 与 1xx/204/304 响应可带
#   合法表示长度但不读实体；`want_body` 时缺 `Content-Length` 无法确认边界即
#   失败，不得按零长度继续复用连接。
# - 本包不拥有真实网络与连接建立；连接建立、缓冲与资源关闭留在 I/O 侧。