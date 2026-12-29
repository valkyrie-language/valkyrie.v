namespace std.data.protocol.websocket;

using std.types.{Result, Fine, Fail, Option, Some, None};

private micro test_mask() -> [u8] {
    return [u8(1), u8(2), u8(3), u8(4)]
}

private micro test_client_frame(opcode: WebSocketOpcode, fin: bool, payload: [u8]) -> [u8] {
    match websocket_encode_frame(opcode, fin, payload, true, test_mask()) {
        case Fine(frame): return frame.bytes
        case Fail(error): panic(error.detail)
    }
    return []
}

[test]
micro test_websocket_fragmented_utf8_with_interleaved_ping() -> unit {
    let mut deframer: WebSocketDeframer = WebSocketDeframer::server()
    deframer.feed(test_client_frame(Text, false, [u8(0xE4), u8(0xBD)]))
    deframer.feed(test_client_frame(Ping, true, [u8(7)]))
    deframer.feed(test_client_frame(Continuation, true, [u8(0xA0)]))
    match deframer.try_next_event() {
        case Fine(first):
            match first {
                case Some(event):
                    match event {
                        case Ping { payload }:
                            if payload.length != 1 || i32(payload⁅0⁆) != 7 {
                                panic("ping payload must be preserved")
                            }
                        case _: panic("ping expected between fragments")
                    }
                case None: panic("ping event expected")
            }
        case Fail(error): panic(error.detail)
    }
    match deframer.try_next_event() {
        case Fine(second):
            match second {
                case Some(event):
                    match event {
                        case Text { message }:
                            if message != "你" {
                                panic("fragmented UTF-8 text must assemble across frames")
                            }
                        case _: panic("text event expected after continuation")
                    }
                case None: panic("completed text expected")
            }
        case Fail(error): panic(error.detail)
    }
}

[test]
micro test_websocket_rejects_wrong_mask_direction() -> unit {
    let mask: [u8] = []
    match websocket_encode_text("hi", false, mask) {
        case Fail(_): panic("unmasked text frame must encode")
        case Fine(frame):
            let mut deframer: WebSocketDeframer = WebSocketDeframer::server()
            deframer.feed(frame.bytes)
            match deframer.try_next_event() {
                case Fail(error):
                    match error.violation {
                        case MaskDirection: ()
                        case _: panic("wrong violation")
                    }
                case Fine(_): panic("server must reject unmasked client frame")
            }
    }
}

[test]
micro test_websocket_partial_frame_waits_for_more() -> unit {
    let frame: [u8] = test_client_frame(Binary, true, [u8(1), u8(2), u8(3)])
    let mut deframer: WebSocketDeframer = WebSocketDeframer::server()
    let mut prefix: [u8] = []
    let mut i: usize = 0
    while i < frame.length - 1 {
        prefix.push(frame⁅i⁆)
        i = i + 1
    }
    deframer.feed(prefix)
    match deframer.try_next_event() {
        case Fine(value):
            match value {
                case None: ()
                case Some(_): panic("partial frame must not commit an event")
            }
        case Fail(error): panic(error.detail)
    }
    deframer.feed([frame⁅frame.length - 1⁆])
    match deframer.try_next_event() {
        case Fine(value):
            match value {
                case Some(event):
                    match event {
                        case Binary { payload }:
                            if payload.length != 3 {
                                panic("binary payload length")
                            }
                        case _: panic("binary event expected")
                    }
                case None: panic("completed frame must commit")
            }
        case Fail(error): panic(error.detail)
    }
}