namespace std.data;

using std.diagnostic::{Diagnostic, Error, new_span};

# 诊断访问器往返：构造 → code/span 读回一致。

[test]
micro test_diagnostic_code_span_round_trip() -> unit {
    let diagnostic: Diagnostic = Diagnostic { code: "std.data.probe.round_trip", severity: Error, message: "probe message", span: new_span(3, 7), related: new_span(0, 0) }
    if !data_diagnostic_code(diagnostic).equals("std.data.probe.round_trip") {
        panic("diagnostic code round trip mismatch")
    }
    let span = data_diagnostic_span(diagnostic)
    if span.start != 3 || span.end != 7 {
        panic("diagnostic span round trip mismatch")
    }
}
