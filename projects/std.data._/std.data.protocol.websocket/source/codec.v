namespace std.data.protocol.websocket;

using std.collection.{ArrayList};

using std.text.{utf8};

using std.types.{Result, Fine, Fail};

private micro websocket_opcode_is_control(opcode: WebSocketOpcode) -> bool {
    match opcode {
        case Close: return true
        case Ping: return true
        case Pong: return true
        case _: return false
    }
}

private micro ws_is_cont(byte: i32) -> bool {
    return byte >= 0x80 && byte <= 0xBF
}

# 完整 UTF-8 校验：拒绝过长编码、代理区、越界码点与孤立续字节。
# 分片文本只在消息完成时整体调用，不在分片边界误报截断字符。
micro websocket_utf8_valid(bytes: [u8]) -> bool {
    let n: usize = bytes.length
    let mut i: usize = 0
    while i < n {
        let b0: i32 = i32(bytes⁅i⁆)
        if b0 < 0x80 {
            i = i + 1
        } else if b0 >= 0xC2 && b0 <= 0xDF {
            if i + 1 >= n {
                return false
            }
            if !ws_is_cont(i32(bytes⁅i + 1⁆)) {
                return false
            }
            i = i + 2
        } else if b0 == 0xE0 {
            if i + 2 >= n {
                return false
            }
            let b1: i32 = i32(bytes⁅i + 1⁆)
            let b2: i32 = i32(bytes⁅i + 2⁆)
            if b1 < 0xA0 || b1 > 0xBF || !ws_is_cont(b2) {
                return false
            }
            i = i + 3
        } else if b0 >= 0xE1 && b0 <= 0xEC {
            if i + 2 >= n {
                return false
            }
            if !ws_is_cont(i32(bytes⁅i + 1⁆)) || !ws_is_cont(i32(bytes⁅i + 2⁆)) {
                return false
            }
            i = i + 3
        } else if b0 == 0xED {
            if i + 2 >= n {
                return false
            }
            let b1: i32 = i32(bytes⁅i + 1⁆)
            let b2: i32 = i32(bytes⁅i + 2⁆)
            if b1 < 0x80 || b1 > 0x9F || !ws_is_cont(b2) {
                return false
            }
            i = i + 3
        } else if b0 >= 0xEE && b0 <= 0xEF {
            if i + 2 >= n {
                return false
            }
            if !ws_is_cont(i32(bytes⁅i + 1⁆)) || !ws_is_cont(i32(bytes⁅i + 2⁆)) {
                return false
            }
            i = i + 3
        } else if b0 == 0xF0 {
            if i + 3 >= n {
                return false
            }
            let b1: i32 = i32(bytes⁅i + 1⁆)
            if b1 < 0x90 || b1 > 0xBF || !ws_is_cont(i32(bytes⁅i + 2⁆)) || !ws_is_cont(i32(bytes⁅i + 3⁆)) {
                return false
            }
            i = i + 4
        } else if b0 >= 0xF1 && b0 <= 0xF3 {
            if i + 3 >= n {
                return false
            }
            if !ws_is_cont(i32(bytes⁅i + 1⁆)) || !ws_is_cont(i32(bytes⁅i + 2⁆)) || !ws_is_cont(i32(bytes⁅i + 3⁆)) {
                return false
            }
            i = i + 4
        } else if b0 == 0xF4 {
            if i + 3 >= n {
                return false
            }
            let b1: i32 = i32(bytes⁅i + 1⁆)
            if b1 < 0x80 || b1 > 0x8F || !ws_is_cont(i32(bytes⁅i + 2⁆)) || !ws_is_cont(i32(bytes⁅i + 3⁆)) {
                return false
            }
            i = i + 4
        } else {
            return false
        }
    }
    return true
}

private micro ws_slice(bytes: [u8], from: usize, to: usize) -> [u8] {
    let mut out: ArrayList<u8> = ArrayList::new(to - from)
    let mut i: usize = from
    while i < to {
        out.push(bytes⁅i⁆)
        i = i + 1
    }
    return out.to_array()
}

private micro ws_read_u16_be(bytes: [u8], at: usize) -> usize {
    return usize(bytes⁅at⁆) * 256 + usize(bytes⁅at + 1⁆)
}

private micro ws_read_u64_be(bytes: [u8], at: usize) -> u64 {
    let mut value: u64 = 0
    let mut i: usize = 0
    while i < 8 {
        value = value * 256 + u64(bytes⁅at + i⁆)
        i = i + 1
    }
    return value
}

# 编码一帧。掩码方向由调用方按角色声明：客户端发出的帧 masked=true 且
# 提供 4 字节 mask_key；服务端发出的帧 masked=false。控制帧不得分片且载荷
# 最多 125 字节。长度使用最短编码。
micro websocket_encode_frame(opcode: WebSocketOpcode, fin: bool, payload: [u8], masked: bool, mask_key: [u8]) -> Result<WebSocketBytes, WebSocketError> {
    if websocket_opcode_code(opcode) == 15 {
        return Fail(websocket_error(UnknownOpcode, "cannot encode unknown opcode"))
    }
    if websocket_opcode_is_control(opcode) {
        if !fin {
            return Fail(websocket_error(MalformedControlFrame, "control frame must not be fragmented"))
        }
        if payload.length > 125 {
            return Fail(websocket_error(ControlPayloadTooLarge, "control frame payload exceeds 125 bytes"))
        }
    }
    if masked && mask_key.length != 4 {
        return Fail(websocket_error(InvalidMaskKey, "masked frame requires four-byte mask key"))
    }
    let mut out: ArrayList<u8> = ArrayList::new(payload.length + 14)
    let mut first: i32 = i32(websocket_opcode_code(opcode))
    if fin {
        first = first | 0x80
    }
    out.push(u8(first))
    let mut second: i32 = 0
    if masked {
        second = 0x80
    }
    let length: usize = payload.length
    if length <= 125 {
        out.push(u8(second | i32(length)))
    } else if length <= 65535 {
        out.push(u8(second | 126))
        out.push(u8((length >> 8) & 255))
        out.push(u8(length & 255))
    } else {
        out.push(u8(second | 127))
        let wide: u64 = u64(length)
        out.push(u8((wide >> 56) & 255))
        out.push(u8((wide >> 48) & 255))
        out.push(u8((wide >> 40) & 255))
        out.push(u8((wide >> 32) & 255))
        out.push(u8((wide >> 24) & 255))
        out.push(u8((wide >> 16) & 255))
        out.push(u8((wide >> 8) & 255))
        out.push(u8(wide & 255))
    }
    if masked {
        let mut m: usize = 0
        while m < 4 {
            out.push(mask_key⁅m⁆)
            m = m + 1
        }
    }
    let mut i: usize = 0
    while i < length {
        if masked {
            let key: i32 = i32(mask_key⁅i % 4⁆)
            out.push(u8(i32(payload⁅i⁆) ^ key))
        } else {
            out.push(payload⁅i⁆)
        }
        i = i + 1
    }
    return Fine(WebSocketBytes { bytes: out.to_array() })
}

micro websocket_encode_text(message: utf8, masked: bool, mask_key: [u8]) -> Result<WebSocketBytes, WebSocketError> {
    return websocket_encode_frame(Text, true, message.bytes(), masked, mask_key)
}

micro websocket_encode_binary(payload: [u8], masked: bool, mask_key: [u8]) -> Result<WebSocketBytes, WebSocketError> {
    return websocket_encode_frame(Binary, true, payload, masked, mask_key)
}

micro websocket_encode_pong(payload: [u8], masked: bool, mask_key: [u8]) -> Result<WebSocketBytes, WebSocketError> {
    return websocket_encode_frame(Pong, true, payload, masked, mask_key)
}

micro websocket_encode_close(status: i32, reason: utf8, masked: bool, mask_key: [u8]) -> Result<WebSocketBytes, WebSocketError> {
    let mut payload: ArrayList<u8> = ArrayList::new(2 + reason.byte_length())
    let code: i32 = status
    payload.push(u8((code >> 8) & 255))
    payload.push(u8(code & 255))
    let reason_bytes: [u8] = reason.bytes()
    let mut i: usize = 0
    while i < reason_bytes.length {
        payload.push(reason_bytes⁅i⁆)
        i = i + 1
    }
    return websocket_encode_frame(Close, true, payload.to_array(), masked, mask_key)
}