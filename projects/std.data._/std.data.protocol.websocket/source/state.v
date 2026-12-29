namespace std.data.protocol.websocket;

using std.collection.{ArrayList};

using std.text.{Utf8Text, utf8};

using std.types.{Result, Fine, Fail, Option, Some, None};

# 连接内解帧状态机（单连接串行视角）：缓冲未消费字节、当前分片消息与关闭状态。
# 不保存任何 socket/时钟/应用对象；多次 `feed` 之间状态保持，一帧完成只消费
# 该帧字节，剩余字节留给下一次推进。
class WebSocketDeframer {
    role_is_server: bool
    buffer: [u8]
    closed: bool
    fragmented: bool
    message_opcode: WebSocketOpcode
    message_bytes: [u8]
    max_payload: usize
}

private micro websocket_close_code_allowed(code: i32) -> bool {
    if code < 1000 || code >= 5000 {
        return false
    }
    if code == 1004 || code == 1005 || code == 1006 || code == 1015 {
        return false
    }
    return true
}

imply WebSocketDeframer {
    micro server(): Self {
        return Self {
            role_is_server: true,
            buffer: [],
            closed: false,
            fragmented: false,
            message_opcode: Continuation,
            message_bytes: [],
            max_payload: 4194304
        }
    }

    micro client(): Self {
        return Self {
            role_is_server: false,
            buffer: [],
            closed: false,
            fragmented: false,
            message_opcode: Continuation,
            message_bytes: [],
            max_payload: 4194304
        }
    }

    micro with_max_payload(self, limit: usize): Self {
        let mut next: Self = self
        next.max_payload = limit
        return next
    }

    # 追加有限输入；不在这里解析，已消费字节不会再次参与解析。
    micro feed(mut self, data: [u8]): unit {
        if data.length == 0 {
            return
        }
        let mut merged: ArrayList<u8> = ArrayList::new(self.buffer.length + data.length)
        let mut i: usize = 0
        while i < self.buffer.length {
            merged.push(self.buffer⁅i⁆)
            i = i + 1
        }
        i = 0
        while i < data.length {
            merged.push(data⁅i⁆)
            i = i + 1
        }
        self.buffer = merged.to_array()
    }

    micro pending_bytes(self): usize {
        return self.buffer.length
    }

    # 推进到下一个完整事件或暂缺。控制帧可在数据分片之间提交；一个分片帧
    # 不产生事件，继续在同一次推进中解析后续分片或控制帧。
    micro try_next_event(mut self): Result<Option<WebSocketEvent>, WebSocketError> {
        if self.closed {
            return Fine { value: None }
        }
        let mut scanning: bool = true
        while scanning {
            if self.buffer.length < 2 {
                return Fine { value: None }
            }
            let first: i32 = i32(self.buffer⁅0⁆)
            let second: i32 = i32(self.buffer⁅1⁆)
            if (first & 0x70) != 0 {
                return Fail(websocket_error(UnsupportedExtension, "reserved bits are not negotiated"))
            }
            let fin: bool = (first & 0x80) != 0
            let opcode: WebSocketOpcode = websocket_opcode_from_code(u8(first & 15))
            if websocket_opcode_code(opcode) == 15 {
                return Fail(websocket_error(UnknownOpcode, "opcode is not defined"))
            }
            let masked: bool = (second & 0x80) != 0
            if masked != self.role_is_server {
                return Fail(websocket_error(MaskDirection, "frame mask direction violates role"))
            }
            let length_code: usize = usize(second & 127)
            let mut header_size: usize = 2
            let mut payload_length: usize = 0
            if length_code == 126 {
                if self.buffer.length < 4 {
                    return Fine { value: None }
                }
                payload_length = ws_read_u16_be(self.buffer, 2)
                if payload_length < 126 {
                    return Fail(websocket_error(NonMinimalLength, "16-bit length used for short payload"))
                }
                header_size = 4
            } else if length_code == 127 {
                if self.buffer.length < 10 {
                    return Fine { value: None }
                }
                let wide: u64 = ws_read_u64_be(self.buffer, 2)
                if wide > u64(9223372036854775807) {
                    return Fail(websocket_error(LimitExceeded, "64-bit length high bit set"))
                }
                if wide > u64(self.max_payload) {
                    return Fail(websocket_error(LimitExceeded, "frame payload exceeds limit"))
                }
                payload_length = usize(wide)
                if payload_length <= 65535 {
                    return Fail(websocket_error(NonMinimalLength, "64-bit length used for small payload"))
                }
                header_size = 10
            } else {
                payload_length = length_code
            }
            if payload_length > self.max_payload {
                return Fail(websocket_error(LimitExceeded, "frame payload exceeds limit"))
            }
            let is_control: bool = match opcode {
                case Close: true
                case Ping: true
                case Pong: true
                case _: false
            }
            if is_control {
                if !fin {
                    return Fail(websocket_error(MalformedControlFrame, "control frame must be final"))
                }
                if payload_length > 125 {
                    return Fail(websocket_error(ControlPayloadTooLarge, "control frame payload too large"))
                }
            }
            let mut mask_size: usize = 0
            if masked {
                mask_size = 4
            }
            let total: usize = header_size + mask_size + payload_length
            if self.buffer.length < total {
                return Fine { value: None }
            }
            let data_offset: usize = header_size + mask_size
            let mut payload: ArrayList<u8> = ArrayList::new(payload_length)
            let mut i: usize = 0
            while i < payload_length {
                if masked {
                    let key_byte: i32 = i32(self.buffer⁅header_size + (i % 4)⁆)
                    payload.push(u8(i32(self.buffer⁅data_offset + i⁆) ^ key_byte))
                } else {
                    payload.push(self.buffer⁅data_offset + i⁆)
                }
                i = i + 1
            }
            self.buffer = ws_slice(self.buffer, total, self.buffer.length)
            let payload_bytes: [u8] = payload.to_array()
            match opcode {
                case Ping:
                    return Fine { value: Some(Ping { payload: payload_bytes }) }
                case Pong:
                    return Fine { value: Some(Pong { payload: payload_bytes }) }
                case Close:
                    if payload_bytes.length == 1 {
                        return Fail(websocket_error(InvalidCloseLength, "close payload cannot be one byte"))
                    }
                    if payload_bytes.length == 0 {
                        self.closed = true
                        return Fine { value: Some(Close { code: 0, reason: "" }) }
                    }
                    let code_value: usize = ws_read_u16_be(payload_bytes, 0)
                    let code: i32 = i32(code_value)
                    if !websocket_close_code_allowed(code) {
                        return Fail(websocket_error(InvalidCloseCode, "close status code is not allowed"))
                    }
                    let reason_bytes: [u8] = ws_slice(payload_bytes, 2, payload_bytes.length)
                    if !websocket_utf8_valid(reason_bytes) {
                        return Fail(websocket_error(InvalidUtf8, "close reason is not valid UTF-8"))
                    }
                    self.closed = true
                    return Fine { value: Some(Close { code: code, reason: Utf8Text::from_bytes(reason_bytes) }) }
                case Continuation:
                    if !self.fragmented {
                        return Fail(websocket_error(UnexpectedContinuation, "continuation without started message"))
                    }
                    let mut combined: ArrayList<u8> = ArrayList::new(self.message_bytes.length + payload_bytes.length)
                    let mut a: usize = 0
                    while a < self.message_bytes.length {
                        combined.push(self.message_bytes⁅a⁆)
                        a = a + 1
                    }
                    a = 0
                    while a < payload_bytes.length {
                        combined.push(payload_bytes⁅a⁆)
                        a = a + 1
                    }
                    if combined.length > self.max_payload {
                        return Fail(websocket_error(LimitExceeded, "fragmented message exceeds limit"))
                    }
                    if !fin {
                        self.message_bytes = combined.to_array()
                    } else {
                        let finished: [u8] = combined.to_array()
                        let finished_opcode: WebSocketOpcode = self.message_opcode
                        self.fragmented = false
                        self.message_opcode = Continuation
                        self.message_bytes = []
                        match finished_opcode {
                            case Text:
                                if !websocket_utf8_valid(finished) {
                                    return Fail(websocket_error(InvalidUtf8, "text message is not valid UTF-8"))
                                }
                                return Fine { value: Some(Text { message: Utf8Text::from_bytes(finished) }) }
                            case _:
                                return Fine { value: Some(Binary { payload: finished }) }
                        }
                    }
                case Text:
                    if self.fragmented {
                        return Fail(websocket_error(InterleavedDataFrame, "new data frame before continuation completed"))
                    }
                    if fin {
                        if !websocket_utf8_valid(payload_bytes) {
                            return Fail(websocket_error(InvalidUtf8, "text message is not valid UTF-8"))
                        }
                        return Fine { value: Some(Text { message: Utf8Text::from_bytes(payload_bytes) }) }
                    }
                    self.fragmented = true
                    self.message_opcode = Text
                    self.message_bytes = payload_bytes
                case Binary:
                    if self.fragmented {
                        return Fail(websocket_error(InterleavedDataFrame, "new data frame before continuation completed"))
                    }
                    if fin {
                        return Fine { value: Some(Binary { payload: payload_bytes }) }
                    }
                    self.fragmented = true
                    self.message_opcode = Binary
                    self.message_bytes = payload_bytes
                case Unknown:
                    return Fail(websocket_error(UnknownOpcode, "opcode is not defined"))
            }
        }
        return Fine { value: None }
    }
}