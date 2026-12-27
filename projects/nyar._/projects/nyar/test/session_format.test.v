namespace nyar.test;

using nyar;
using std.types.{Some, None};

micro session_format_test_input(file: SessionFileId, revision: u64, style: utf8) -> SessionInput {
    return SessionInput {
        link_sources: [],
        demand: FullCheck,
        revision: revision, packages: ["pkg"], edges: [],
        sources: [SessionSource { file: file, version: 7, text: "中  b" }],
        options: [SessionOption { name: "demo.format.style", value: style }]
    }
}

micro session_format_test_run() -> i64 {
    let mut work: SessionWorkspace = SessionWorkspace::new()
    let mut format: SessionFormat = SessionFormat::new(work)
    let file: SessionFileId = SessionFileId { package_id: "pkg", path: "main.demo" }
    let request: SessionRequest = SessionRequest { language: "demo", dialect: "", file: file, range: None }
    if !work.install(session_format_test_input(file, 1, "normal")) { return -1 }
    if !format.register(SessionArtifactProvider {
        language: "demo", dialect: "", implementation: "fmt", version: 1,
        run: micro(mut reads: SessionReads, request: SessionRequest) -> SessionArtifact {
            if reads.option("demo.format.style").unwrap() == "bad" {
                return FormatEdits { edits: [
                    SessionTextEdit { start: 3, end: 5, replacement: " " },
                    SessionTextEdit { start: 4, end: 5, replacement: "" }
                ] }
            }
            return FormatEdits { edits: [SessionTextEdit { start: 3, end: 5, replacement: " " }] }
        }
    }) { return -2 }
    let mut cancelled: SessionFormatPending = format.prepare(request)
    cancelled.cancel()
    if cancelled.finish().edits.is_some() { return -3 }
    let mut first: SessionFormatPending = format.prepare(request)
    let result: SessionFormatResult = first.finish()
    if result.reused || result.source_version.unwrap() != 7 || result.edits.unwrap()⁅0⁆.replacement != " " { return -4 }
    let mut same: SessionFormatPending = format.prepare(request)
    if !same.finish().reused || format.provider_calls() != 2 { return -5 }
    if !work.install(session_format_test_input(file, 2, "bad")) { return -6 }
    let mut overlap: SessionFormatPending = format.prepare(request)
    let invalid: SessionFormatResult = overlap.finish()
    match invalid.status {
        case InvalidOutput:
            if invalid.edits.is_some() { return -7 }
        else:
            return -8
    }
    let mut again: SessionFormatPending = format.prepare(request)
    if again.finish().reused || format.provider_calls() != 4 { return -9 }
    let bad_range: SessionRequest = SessionRequest {
        language: "demo", dialect: "", file: file,
        range: Some(SessionRange { start: 1, end: 3 })
    }
    let mut split: SessionFormatPending = format.prepare(bad_range)
    match split.finish().status {
        case InvalidRange:
            return format.provider_calls() as i64
        else:
            return -10
    }
}

[test]
micro `format returns versioned edits and rejects overlaps before caching`() {
    if session_format_test_run() != 4 { panic("format query contract failed") }
}
