namespace std.data.text.valkyrie;

using std.data.text.valkyrie;

# Source location span for Valkyrie text (language = Valkyrie, source suffix = `.v`).
# Indices are UTF-8 scalar / language-text offsets — not JVM/CLR UTF-16 code units.

structure ValkyrieSpan {
    start: usize
    stop: usize
}

structure TextPosition {
    line: usize
    column: usize
}

micro new_text_span(start: usize, stop: usize) -> ValkyrieSpan {
    return ValkyrieSpan {
        start: start,
        stop: stop
    }
}

micro text_span_length(span: ValkyrieSpan) -> usize {
    if span.stop < span.start {
        return 0
    }
    return span.stop - span.start
}

micro new_text_position(line: usize, column: usize) -> TextPosition {
    return TextPosition {
        line: line,
        column: column
    }
}
