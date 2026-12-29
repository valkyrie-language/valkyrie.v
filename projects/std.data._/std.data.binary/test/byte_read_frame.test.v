namespace std.data.binary;

using std.data::{DataOutcome, data_outcome_value_or, data_outcome_has_errors};
using std.data.binary;
using std.diagnostic::{Diagnostic, diagnostic_code};

[test]
micro test_frame_rejects_length_beyond_parent() -> unit {
    let mut parent: DataByteCursor = data_byte_cursor(data_byte_view_of(lane_bytes()))
    parent.skip(2)
    match data_byte_read_frame(parent, 8) {
        case Failed(diagnostics):
            if diagnostics⁅0⁆.related.stop != 8 {
                std::types::panic("failure must show the end of the parent frame")
            }
        case Fine(frame):
            std::types::panic("eight bytes cannot fit in the six remaining bytes")
        case Partial(frame, diagnostics):
            std::types::panic("opening an out-of-bounds child must not produce a frame")
    }
    match data_byte_read_frame(parent, 0 - (1 as usize)) {
        case Failed(diagnostics):
            if diagnostics.length() == 0 {
                std::types::panic("overflowing length must report why it was rejected")
            }
        case Fine(frame):
            std::types::panic("maximum length cannot fit in the parent")
        case Partial(frame, diagnostics):
            std::types::panic("maximum length must not produce a frame")
    }
    if parent.position() != 2 || parent.remaining() != 6 {
        std::types::panic("failed frame opening changed the parent")
    }
}

[test]
micro test_frame_commits_only_after_explicit_tail_handling() -> unit {
    let mut parent: DataByteCursor = data_byte_cursor(data_byte_view_of(lane_bytes()))
    parent.skip(2)
    match data_byte_read_frame_session(parent, 1, [2], 4) {
        case Fine(frame):
            let mut child: DataByteReadFrame = frame
            if data_outcome_value_or(child.read_u8(), 0 as u8) as usize != 3 {
                std::types::panic("child must begin at the parent's original position")
            }
            match child.finish() {
                case Failed(diagnostics):
                    if diagnostics⁅0⁆.span.start != 3 {
                        std::types::panic("tail diagnostic must point to the unread bytes")
                    }
                case Fine(committed):
                    std::types::panic("an unread tail must prevent commit")
                case Partial(committed, diagnostics):
                    std::types::panic("an unread tail must not return a parent")
            }
            match child.read_trailing_bytes() {
                case Fine(tail):
                    if tail.base != 3 || tail.length != 3 {
                        std::types::panic("the retained tail must refer to the source bytes")
                    }
                    let nested_parent: DataByteCursor = data_byte_cursor(tail)
                    match data_byte_read_frame_session(nested_parent, 2, [3], 4) {
                        case Failed(diagnostics):
                            if nested_parent.position() != 0 {
                                std::types::panic("nested rejection advanced its parent")
                            }
                        case Fine(nested):
                            std::types::panic("nested length must be checked against the immediate frame")
                        case Partial(nested, diagnostics):
                            std::types::panic("nested failure must not produce a frame")
                    }
                case Failed(diagnostics):
                    std::types::panic("retaining the tail of a valid frame must succeed")
                case Partial(tail, diagnostics):
                    std::types::panic("retaining a valid tail must be complete")
            }
            if parent.position() != 2 {
                std::types::panic("working in the child must not advance the original parent")
            }
            let mut committed: DataByteCursor = data_outcome_value_or(child.finish(), parent)
            if committed.position() != 6 || data_outcome_value_or(committed.read_u8(), 0 as u8) as usize != 7 {
                std::types::panic("successful close must resume immediately after the child")
            }
        case Failed(diagnostics):
            std::types::panic("a bounded child must open")
        case Partial(frame, diagnostics):
            std::types::panic("opening a bounded child must return a complete result")
    }
}

[test]
micro test_frame_finish_against_verifies_parent_and_generation() -> unit {
    let mut parent: DataByteCursor = data_byte_cursor(data_byte_view_of(lane_bytes()))
    parent.skip(2)
    match data_byte_read_frame_session(parent, 7, [2], 4) {
        case Fine(frame):
            let mut child: DataByteReadFrame = frame
            let _: DataOutcome<u8> = child.read_u8()
            let _: DataOutcome<u8> = child.read_u8()
            let _: DataOutcome<u8> = child.read_u8()
            let _: DataOutcome<u8> = child.read_u8()
            match child.finish_against(parent, 7) {
                case Fine(committed):
                    if committed.position() != 6 {
                        std::types::panic("verified close must commit after the child")
                    }
                case Failed(diagnostics):
                    std::types::panic("matching parent and generation must close: " ++ diagnostics⁅0⁆.message)
                case Partial(committed, diagnostics):
                    std::types::panic("verified close must not carry diagnostics")
            }
        case Failed(diagnostics):
            std::types::panic("a bounded child must open")
        case Partial(frame, diagnostics):
            std::types::panic("opening a bounded child must return a complete result")
    }
}

[test]
micro test_frame_finish_against_rejects_foreign_parent() -> unit {
    let mut parent: DataByteCursor = data_byte_cursor(data_byte_view_of(lane_bytes()))
    parent.skip(2)
    match data_byte_read_frame_session(parent, 1, [2], 4) {
        case Fine(frame):
            let mut child: DataByteReadFrame = frame
            let mut foreign: DataByteCursor = data_byte_cursor(data_byte_view_of(lane_bytes()))
            match child.finish_against(foreign, 1) {
                case Failed(diagnostics):
                    if !diagnostic_code_is(diagnostics⁅0⁆, "std.data.codec.frame_foreign_parent") {
                        std::types::panic("foreign parent must be rejected with its own code")
                    }
                case Fine(committed):
                    std::types::panic("closing against a foreign parent must fail")
                case Partial(committed, diagnostics):
                    std::types::panic("foreign parent must not commit")
            }
        case Failed(diagnostics):
            std::types::panic("a bounded child must open")
        case Partial(frame, diagnostics):
            std::types::panic("opening a bounded child must return a complete result")
    }
}

[test]
micro test_frame_finish_against_rejects_stale_parent() -> unit {
    let mut parent: DataByteCursor = data_byte_cursor(data_byte_view_of(lane_bytes()))
    parent.skip(2)
    match data_byte_read_frame_session(parent, 1, [2], 4) {
        case Fine(frame):
            let mut child: DataByteReadFrame = frame
            let _: DataOutcome<u8> = child.read_u8()
            let _: DataOutcome<u8> = child.read_u8()
            let _: DataOutcome<u8> = child.read_u8()
            let _: DataOutcome<u8> = child.read_u8()
            parent.skip(1)
            match child.finish_against(parent, 1) {
                case Failed(diagnostics):
                    if !diagnostic_code_is(diagnostics⁅0⁆, "std.data.codec.frame_stale_checkpoint") {
                        std::types::panic("stale checkpoint must be rejected with its own code")
                    }
                case Fine(committed):
                    std::types::panic("closing against a moved parent must fail")
                case Partial(committed, diagnostics):
                    std::types::panic("stale checkpoint must not commit")
            }
        case Failed(diagnostics):
            std::types::panic("a bounded child must open")
        case Partial(frame, diagnostics):
            std::types::panic("opening a bounded child must return a complete result")
    }
}

[test]
micro test_frame_finish_against_rejects_rewound_parent() -> unit {
    let mut parent: DataByteCursor = data_byte_cursor(data_byte_view_of(lane_bytes()))
    parent.skip(2)
    match data_byte_read_frame_session(parent, 1, [2], 4) {
        case Fine(frame):
            let mut child: DataByteReadFrame = frame
            let _: DataOutcome<u8> = child.read_u8()
            let _: DataOutcome<u8> = child.read_u8()
            let _: DataOutcome<u8> = child.read_u8()
            let _: DataOutcome<u8> = child.read_u8()
            parent.skip(1)
            match child.finish_against(parent, 1) {
                case Failed(diagnostics): ()
                case Fine(committed):
                    std::types::panic("rewound parent is not the exact open checkpoint")
                case Partial(committed, diagnostics):
                    std::types::panic("rewound parent must not commit")
            }
        case Failed(diagnostics):
            std::types::panic("a bounded child must open")
        case Partial(frame, diagnostics):
            std::types::panic("opening a bounded child must return a complete result")
    }
}

[test]
micro test_frame_rejects_duplicate_close() -> unit {
    let mut parent: DataByteCursor = data_byte_cursor(data_byte_view_of(lane_bytes()))
    match data_byte_read_frame_session(parent, 1, [0], 3) {
        case Fine(frame):
            let mut child: DataByteReadFrame = frame
            let _: DataOutcome<u8> = child.read_u8()
            let _: DataOutcome<u8> = child.read_u8()
            let _: DataOutcome<u8> = child.read_u8()
            match child.finish() {
                case Fine(committed): ()
                case Failed(diagnostics):
                    std::types::panic("first close must succeed")
                case Partial(committed, diagnostics):
                    std::types::panic("first close must be complete")
            }
            match child.finish() {
                case Failed(diagnostics):
                    if !diagnostic_code_is(diagnostics⁅0⁆, "std.data.codec.frame_duplicate_close") {
                        std::types::panic("duplicate close must carry its own code")
                    }
                case Fine(committed):
                    std::types::panic("duplicate close must fail")
                case Partial(committed, diagnostics):
                    std::types::panic("duplicate close must not commit")
            }
        case Failed(diagnostics):
            std::types::panic("a bounded child must open")
        case Partial(frame, diagnostics):
            std::types::panic("opening a bounded child must return a complete result")
    }
}

private micro diagnostic_code_is(diagnostic: Diagnostic, expected: utf8) -> bool {
    return diagnostic_code(diagnostic).equals(expected)
}
