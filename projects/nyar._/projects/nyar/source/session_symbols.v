namespace nyar;

using nyar;

using std.types.{Option, Some, None};

enums SessionSymbolRelation {
    Declaration
    Definition
    Reference
}

# The opaque ID belongs to the provider. Hosts pair it with the defining
# package instance when comparing symbols from different package instances.
structure SessionSymbol {
    id: utf8
    name: utf8
    category: utf8
    defining_package: utf8
    relation: SessionSymbolRelation
    location: SessionLocation
}

structure SessionSymbolsResult {
    status: SessionQueryStatus
    revision: Option<u64>
    source_version: Option<u64>
    symbols: Option<[SessionSymbol]>
    reused: bool
}

class SessionSymbols {
    _workspace: SessionWorkspace
    _service: SessionArtifactService
}

imply SessionSymbols {
    micro new(workspace: SessionWorkspace) -> Self {
        return SessionSymbols { _workspace: workspace, _service: SessionArtifactService::new(workspace, SymbolsOutput) }
    }

    micro register(mut self, provider: SessionArtifactProvider) -> bool {
        return self._service.register(provider)
    }

    micro prepare(mut self, request: SessionRequest) -> SessionSymbolsPending {
        let current: Option<SessionInput> = self._workspace.snapshot()
        let mut source: Option<SessionSource> = None
        if current.is_some() {
            source = session_source(current.unwrap(), request.file)
        }
        return SessionSymbolsPending { _pending: self._service.prepare(request), _source: source }
    }

    micro provider_calls(self) -> usize {
        return self._service.provider_calls()
    }
}

class SessionSymbolsPending {
    _pending: SessionArtifactPending
    _source: Option<SessionSource>
}

imply SessionSymbolsPending {
    micro cancel(mut self) -> unit {
        self._pending.cancel()
    }

    micro finish(mut self) -> SessionSymbolsResult {
        let result: SessionArtifactResult = self._pending.finish()
        if result.value.is_none() || self._source.is_none() {
            return SessionSymbolsResult { status: result.status, revision: result.revision, source_version: None, symbols: None, reused: false }
        }
        let source: SessionSource = self._source.unwrap()
        match result.value.unwrap() {
            case SymbolHits { symbols }:
                return SessionSymbolsResult { status: Ready, revision: result.revision, source_version: Some(source.version), symbols: Some(symbols), reused: result.reused }
            else:
                return SessionSymbolsResult { status: InvalidOutput, revision: result.revision, source_version: None, symbols: None, reused: false }
        }
    }
}

# Verify locations against the query snapshot and observe every returned
# document, even when the provider obtained a location from an internal index.
micro session_valid_symbols(symbols: [SessionSymbol], mut reads: SessionReads) -> bool {
    let mut index: usize = 0
    while index < symbols.length() {
        let symbol: SessionSymbol = symbols⁅index⁆
        if symbol.id == "" || symbol.name == "" || symbol.category == "" || symbol.defining_package == "" {
            return false
        }
        let location: SessionLocation = symbol.location
        let source: Option<SessionSource> = reads.source(location.file)
        if source.is_none() {
            return false
        }
        let document: SessionSource = source.unwrap()
        if location.version != document.version || !session_valid_byte_range(document.text, location.start, location.end) {
            return false
        }
        index = index + 1
    }
    return true
}
