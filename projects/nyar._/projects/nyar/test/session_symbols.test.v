namespace nyar.test;

using nyar;
using std.types.{Some, None};

micro session_symbols_input(file: SessionFileId, revision: u64, target_version: u64, mode: utf8) -> SessionInput {
    return SessionInput {
        link_sources: [],
        demand: FullCheck,
        revision: revision, packages: ["app", "lib#1", "lib#2"],
        edges: [SessionEdge { from_package: "app", local_name: "lib", to_package: "lib#2" }],
        sources: [
            SessionSource { file: file, version: 1, text: "lib.word" },
            SessionSource { file: SessionFileId { package_id: "lib#1", path: "lib.demo" }, version: 3, text: "word" },
            SessionSource { file: SessionFileId { package_id: "lib#2", path: "lib.demo" }, version: target_version, text: "word" }
        ],
        options: [SessionOption { name: "demo.symbols.mode", value: mode }]
    }
}

micro session_symbols_test_run() -> i64 {
    let mut work: SessionWorkspace = SessionWorkspace::new()
    let mut symbols: SessionSymbols = SessionSymbols::new(work)
    let file: SessionFileId = SessionFileId { package_id: "app", path: "main.demo" }
    let point: SessionRequest = SessionRequest {
        language: "demo", dialect: "", file: file,
        range: Some(SessionRange { start: 4, end: 4 })
    }
    let other: SessionRequest = SessionRequest {
        language: "demo", dialect: "", file: file,
        range: Some(SessionRange { start: 0, end: 0 })
    }
    if !work.install(session_symbols_input(file, 1, 3, "normal")) { return -1 }
    if !symbols.register(SessionArtifactProvider {
        language: "demo", dialect: "", implementation: "symbols", version: 1,
        run: micro(mut reads: SessionReads, request: SessionRequest) -> SessionArtifact {
            if request.range.unwrap().start != 4 { return SymbolHits { symbols: [] } }
            let pkg: utf8 = reads.dependency(request.file.package_id, "lib").unwrap()
            let target: SessionFileId = SessionFileId { package_id: pkg, path: "lib.demo" }
            let mode: utf8 = reads.option("demo.symbols.mode").unwrap()
            let version: u64 = if mode == "index" { 3 } else { reads.source(target).unwrap().version }
            let loc: SessionLocation = SessionLocation { file: target, version: version, start: 0, end: 4, line: 1, column: 1 }
            return SymbolHits { symbols: [
                SessionSymbol { id: "word", name: "word", category: "value", defining_package: pkg, relation: Definition, location: loc }
            ] }
        }
    }) { return -2 }
    let mut first: SessionSymbolsPending = symbols.prepare(point)
    let hit: SessionSymbol = first.finish().symbols.unwrap()⁅0⁆
    if hit.defining_package != "lib#2" || hit.location.file.package_id != "lib#2" || hit.location.version != 3 { return -3 }
    let mut no_hit: SessionSymbolsPending = symbols.prepare(other)
    if no_hit.finish().symbols.unwrap().length() != 0 || symbols.provider_calls() != 2 { return -4 }

    if !work.install(session_symbols_input(file, 2, 3, "index")) { return -5 }
    let mut cancelled: SessionSymbolsPending = symbols.prepare(point)
    cancelled.cancel()
    if cancelled.finish().symbols.is_some() { return -6 }
    let mut indexed: SessionSymbolsPending = symbols.prepare(point)
    if indexed.finish().reused || symbols.provider_calls() != 4 { return -7 }
    let mut late: SessionSymbolsPending = symbols.prepare(point)
    if !work.install(session_symbols_input(file, 3, 4, "index")) { return -8 }
    let mut invalid: SessionSymbolsPending = symbols.prepare(point)
    match invalid.finish().status {
        case InvalidOutput:
            if symbols.provider_calls() != 5 { return -9 }
        else:
            return -10
    }
    match late.finish().status {
        case Stale:
            let mut cached: SessionSymbolsPending = symbols.prepare(other)
            if !cached.finish().reused { return -11 }
        else:
            return -12
    }
    if !work.install(session_symbols_input(file, 4, 4, "normal")) { return -13 }
    let mut fresh: SessionSymbolsPending = symbols.prepare(point)
    if fresh.finish().symbols.unwrap()⁅0⁆.location.version != 4 { return -14 }
    return symbols.provider_calls() as i64
}

[test]
micro `symbols verify cross package locations and discard old results`() {
    if session_symbols_test_run() != 6 { panic("symbol query contract failed") }
}
