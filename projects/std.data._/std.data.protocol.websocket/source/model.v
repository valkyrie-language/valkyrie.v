namespace std.data.protocol.websocket;

using std.text.{utf8};

enums WebSocketOpcode {
    Continuation
    Text
    Binary
    Close
    Ping
    Pong
    Unknown
}

enums WebSocketViolation {
    UnsupportedExtension
    UnknownOpcode
    MaskDirection
    NonMinimalLength
    LimitExceeded
    MalformedControlFrame
    ControlPayloadTooLarge
    UnexpectedContinuation
    InterleavedDataFrame
    InvalidCloseLength
    InvalidCloseCode
    InvalidUtf8
    InvalidMaskKey
}

structure WebSocketError {
    violation: WebSocketViolation
    detail: utf8
}

micro websocket_error(violation: WebSocketViolation, detail: utf8) -> WebSocketError {
    return WebSocketError {
        violation: violation,
        detail: detail
    }
}

micro websocket_opcode_code(op: WebSocketOpcode) -> u8 {
    match op {
        case Continuation: return 0
        case Text: return 1
        case Binary: return 2
        case Close: return 8
        case Ping: return 9
        case Pong: return 10
        case Unknown: return 15
    }
}

micro websocket_opcode_from_code(code: u8) -> WebSocketOpcode {
    if code == 0 { return Continuation }
    if code == 1 { return Text }
    if code == 2 { return Binary }
    if code == 8 { return Close }
    if code == 9 { return Ping }
    if code == 10 { return Pong }
    return Unknown
}

micro close_normal(): i32 { return 1000 }
micro close_going_away(): i32 { return 1001 }
micro close_protocol_error(): i32 { return 1002 }

# 编码后的帧字节；用命名记录承载 [u8] 作为返回类型实参。
structure WebSocketBytes {
    bytes: [u8]
}

# 消息/控制事件：只有完整消息或完整控制帧才提交事件；Text 仅在完整消息
# UTF-8 合法后交付。
[tag(WebSocketEventTag)]
unite WebSocketEvent {
    Text { message: utf8 }
    Binary { payload: [u8] }
    Ping { payload: [u8] }
    Pong { payload: [u8] }
    Close { code: i32, reason: utf8 }
}