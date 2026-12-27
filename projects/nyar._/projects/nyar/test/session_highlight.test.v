namespace nyar.test;

using nyar;
using std.types.{None};

micro session_highlight_input(file: SessionFileId, revision: u64, mode: utf8) -> SessionInput {
    return SessionInput {
        link_sources: [],
        demand: FullCheck,
        revision: revision, packages: ["pkg"], edges: [],
        sources: [SessionSource { file: file, version: 9, text: "word" }],
        options: [SessionOption { name: "demo.highlight.mode", value: mode }]
    }
}

micro session_highlight_test_run() -> i64 {
    let mut work: SessionWorkspace = SessionWorkspace::new()
    let mut fast: SessionHighlight = SessionHighlight::new(work)
    let mut precise: SessionHighlight = SessionHighlight::new(work)
    let file: SessionFileId = SessionFileId { package_id: "pkg", path: "main.demo" }
    let request: SessionRequest = SessionRequest { language: "demo", dialect: "", file: file, range: None }
    if !work.install(session_highlight_input(file, 1, "semantic")) { return -1 }
    if !fast.register(SessionArtifactProvider {
        language: "demo", dialect: "", implementation: "color", version: 1,
        run: micro(mut reads: SessionReads, request: SessionRequest) -> SessionArtifact {
            return HighlightTokens { tokens: [SessionHighlightToken { start: 0, end: 4, category: "word", modifiers: [] }], precision: Scan }
        }
    }) { return -2 }
    if !precise.register(SessionArtifactProvider {
        language: "demo", dialect: "", implementation: "color", version: 1,
        run: micro(mut reads: SessionReads, request: SessionRequest) -> SessionArtifact {
            let mode: utf8 = reads.option("demo.highlight.mode").unwrap()
            if mode == "bad" { return FormatEdits { edits: [] } }
            if mode == "semantic" {
                return HighlightTokens { tokens: [SessionHighlightToken { start: 0, end: 4, category: "variable", modifiers: ["readonly"] }], precision: Semantic }
            }
            return HighlightTokens { tokens: [SessionHighlightToken { start: 0, end: 4, category: "identifier", modifiers: [] }], precision: Lexical }
        }
    }) { return -3 }
    let mut scan: SessionHighlightPending = fast.prepare(request)
    if scan.finish().tokens.unwrap()⁅0⁆.category != "word" || precise.provider_calls() != 0 { return -4 }
    let mut exact: SessionHighlightPending = precise.prepare(request)
    let bound: SessionHighlightResult = exact.finish()
    if bound.tokens.unwrap()⁅0⁆.modifiers⁅0⁆ != "readonly" || bound.source_version.unwrap() != 9 { return -5 }
    if !work.install(session_highlight_input(file, 2, "lexical")) { return -6 }
    let mut cancelled: SessionHighlightPending = precise.prepare(request)
    cancelled.cancel()
    if cancelled.finish().tokens.is_some() { return -7 }
    let mut cached: SessionHighlightPending = fast.prepare(request)
    if !cached.finish().reused || fast.provider_calls() != 1 { return -8 }
    let mut fallback: SessionHighlightPending = precise.prepare(request)
    let lexical: SessionHighlightResult = fallback.finish()
    match lexical.precision.unwrap() {
        case Lexical:
            if lexical.tokens.unwrap()⁅0⁆.category != "identifier" { return -9 }
        else:
            return -10
    }
    if !work.install(session_highlight_input(file, 3, "bad")) { return -11 }
    let mut bad: SessionHighlightPending = precise.prepare(request)
    match bad.finish().status {
        case InvalidOutput:
            return precise.provider_calls() as i64
        else:
            return -12
    }
}

[test]
micro `highlight layers run on demand and report their actual precision`() {
    if session_highlight_test_run() != 4 { panic("highlight query contract failed") }
}
