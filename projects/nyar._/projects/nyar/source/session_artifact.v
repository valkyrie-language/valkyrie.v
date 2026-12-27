namespace nyar;

using nyar;

using std.collection.{ArrayList};
using std.types.{Option, Some, None};

# Source-tool output is a closed set of presentation data, not language IR.
unite SessionArtifact {
    FormatEdits { edits: [SessionTextEdit] }
    HighlightTokens { tokens: [SessionHighlightToken], precision: SessionHighlightPrecision }
    SymbolHits { symbols: [SessionSymbol] }
}

enums SessionArtifactKind {
    FormatOutput
    HighlightOutput
    SymbolsOutput
}

structure SessionArtifactProvider {
    language: utf8
    dialect: utf8
    implementation: utf8
    version: u64
    run: micro(mut SessionReads, SessionRequest) -> SessionArtifact
}

structure SessionArtifactResult {
    status: SessionQueryStatus
    revision: Option<u64>
    value: Option<SessionArtifact>
    reused: bool
}

structure SessionArtifactMemo {
    request: SessionRequest
    implementation: utf8
    version: u64
    reads: SessionObservations
    value: SessionArtifact
}

class SessionArtifactMemoTable {
    _entries: ArrayList<SessionArtifactMemo>
}

imply SessionArtifactMemoTable {
    micro new() -> Self {
        return SessionArtifactMemoTable { _entries: ArrayList::new(0) }
    }

    micro find(self, request: SessionRequest, provider: SessionArtifactProvider, input: SessionInput, files: SessionSourceIndex) -> Option<SessionArtifactMemo> {
        let mut index: usize = 0
        while index < self._entries.length() {
            let item: SessionArtifactMemo = self._entries⁅index⁆
            if session_same_request(item.request, request) && item.implementation == provider.implementation && item.version == provider.version && item.reads.matches_indexed(input, files) {
                return Some(item)
            }
            index = index + 1
        }
        return None
    }

    micro store(mut self, memo: SessionArtifactMemo) -> unit {
        let mut index: usize = 0
        while index < self._entries.length() {
            if session_same_request(self._entries⁅index⁆.request, memo.request) {
                self._entries⁅index⁆ = memo
                return
            }
            index = index + 1
        }
        self._entries.push(memo)
    }
}

class SessionArtifactService {
    _workspace: SessionWorkspace
    _kind: SessionArtifactKind
    _providers: ArrayList<SessionArtifactProvider>
    _cache: SessionArtifactMemoTable
    _provider_calls: usize
}

imply SessionArtifactService {
    micro new(workspace: SessionWorkspace, kind: SessionArtifactKind) -> Self {
        return SessionArtifactService {
            _workspace: workspace,
            _kind: kind,
            _providers: ArrayList::new(0),
            _cache: SessionArtifactMemoTable::new(),
            _provider_calls: 0
        }
    }

    micro register(mut self, provider: SessionArtifactProvider) -> bool {
        if provider.language == "" || provider.implementation == "" {
            return false
        }
        let mut index: usize = 0
        while index < self._providers.length() {
            let existing: SessionArtifactProvider = self._providers.to_array()⁅index⁆
            if existing.language == provider.language && existing.dialect == provider.dialect {
                return false
            }
            index = index + 1
        }
        self._providers.push(provider)
        return true
    }

    micro provider_calls(self) -> usize {
        return self._provider_calls
    }

    micro prepare(mut self, request: SessionRequest) -> SessionArtifactPending {
        let current: Option<SessionInput> = self._workspace.snapshot()
        if current.is_none() {
            return session_artifact_pending(self._workspace, self._cache, None, MissingSnapshot, None, false)
        }
        let input: SessionInput = current.unwrap()
        let revision: Option<u64> = Some(input.revision)
        let mut index: usize = 0
        while index < self._providers.length() {
            let provider: SessionArtifactProvider = self._providers.to_array()⁅index⁆
            if provider.language == request.language && provider.dialect == request.dialect {
                return self.prepare_registered(input, request, provider)
            }
            index = index + 1
        }
        return session_artifact_pending(self._workspace, self._cache, revision, MissingProvider, None, false)
    }

    micro prepare_registered(mut self, input: SessionInput, request: SessionRequest, provider: SessionArtifactProvider) -> SessionArtifactPending {
        let revision: Option<u64> = Some(input.revision)
        let mut reads: SessionReads = SessionReads::new(input, self._workspace.source_index())
        let source: Option<SessionSource> = reads.source(request.file)
        if source.is_none() {
            return session_artifact_pending(self._workspace, self._cache, revision, MissingSource, None, false)
        }
        if request.range.is_some() {
            let range: SessionRange = request.range.unwrap()
            if !session_valid_byte_range(source.unwrap().text, range.start, range.end) {
                return session_artifact_pending(self._workspace, self._cache, revision, InvalidRange, None, false)
            }
        }
        let cached: Option<SessionArtifactMemo> = self._cache.find(request, provider, input, self._workspace.source_index())
        if cached.is_some() {
            return session_artifact_pending(self._workspace, self._cache, revision, Ready, cached, true)
        }
        self._provider_calls = self._provider_calls + 1
        let value: SessionArtifact = provider.run(reads, request)
        if !session_valid_artifact(self._kind, value, source.unwrap().text, reads) {
            return session_artifact_pending(self._workspace, self._cache, revision, InvalidOutput, None, false)
        }
        let memo: SessionArtifactMemo = SessionArtifactMemo {
            request: request, implementation: provider.implementation, version: provider.version,
            reads: reads.observations(), value: value
        }
        return session_artifact_pending(self._workspace, self._cache, revision, Ready, Some(memo), false)
    }
}

micro session_valid_artifact(kind: SessionArtifactKind, value: SessionArtifact, text: utf8, mut reads: SessionReads) -> bool {
    match kind {
        case FormatOutput:
            match value {
                case FormatEdits { edits }:
                    return session_valid_edits(edits, text)
                else:
                    return false
            }
        case HighlightOutput:
            match value {
                case HighlightTokens { tokens, precision }:
                    return session_valid_highlight(tokens, text)
                else:
                    return false
            }
        case SymbolsOutput:
            match value {
                case SymbolHits { symbols }:
                    return session_valid_symbols(symbols, reads)
                else:
                    return false
            }
    }
}

class SessionArtifactPending {
    _workspace: SessionWorkspace
    _cache: SessionArtifactMemoTable
    _revision: Option<u64>
    _status: SessionQueryStatus
    _memo: Option<SessionArtifactMemo>
    _reused: bool
    _cancelled: bool
    _finished: bool
}

micro session_artifact_pending(workspace: SessionWorkspace, cache: SessionArtifactMemoTable, revision: Option<u64>, status: SessionQueryStatus, memo: Option<SessionArtifactMemo>, reused: bool) -> SessionArtifactPending {
    return SessionArtifactPending {
        _workspace: workspace, _cache: cache, _revision: revision, _status: status,
        _memo: memo, _reused: reused, _cancelled: false, _finished: false
    }
}

imply SessionArtifactPending {
    micro cancel(mut self) -> unit {
        self._cancelled = true
    }

    micro finish(mut self) -> SessionArtifactResult {
        if self._finished {
            return SessionArtifactResult { status: Finished, revision: self._revision, value: None, reused: false }
        }
        self._finished = true
        if self._cancelled {
            return SessionArtifactResult { status: Cancelled, revision: self._revision, value: None, reused: false }
        }
        if self._revision.is_some() {
            let current: Option<SessionInput> = self._workspace.snapshot()
            if current.is_none() || current.unwrap().revision != self._revision.unwrap() {
                return SessionArtifactResult { status: Stale, revision: self._revision, value: None, reused: false }
            }
        }
        if self._memo.is_none() {
            return SessionArtifactResult { status: self._status, revision: self._revision, value: None, reused: false }
        }
        let memo: SessionArtifactMemo = self._memo.unwrap()
        if !self._reused {
            self._cache.store(memo)
        }
        return SessionArtifactResult { status: Ready, revision: self._revision, value: Some(memo.value), reused: self._reused }
    }
}
