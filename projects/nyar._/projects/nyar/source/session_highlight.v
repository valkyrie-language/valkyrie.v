namespace nyar;

using nyar;

using std.types.{Option, Some, None};

# Hosts may register separate services for fast and precise requests. The
# provider reports the actual precision, including any supported fallback.
enums SessionHighlightPrecision {
    Scan
    Lexical
    Syntactic
    Semantic
}

structure SessionHighlightToken {
    start: usize
    end: usize
    category: utf8
    modifiers: [utf8]
}

structure SessionHighlightResult {
    status: SessionQueryStatus
    revision: Option<u64>
    source_version: Option<u64>
    tokens: Option<[SessionHighlightToken]>
    precision: Option<SessionHighlightPrecision>
    reused: bool
}

class SessionHighlight {
    _workspace: SessionWorkspace
    _service: SessionArtifactService
}

imply SessionHighlight {
    micro new(workspace: SessionWorkspace) -> Self {
        return SessionHighlight { _workspace: workspace, _service: SessionArtifactService::new(workspace, HighlightOutput) }
    }

    micro register(mut self, provider: SessionArtifactProvider) -> bool {
        return self._service.register(provider)
    }

    micro prepare(mut self, request: SessionRequest) -> SessionHighlightPending {
        let current: Option<SessionInput> = self._workspace.snapshot()
        let mut source: Option<SessionSource> = None
        if current.is_some() {
            source = session_source(current.unwrap(), request.file)
        }
        return SessionHighlightPending { _pending: self._service.prepare(request), _source: source }
    }

    micro provider_calls(self) -> usize {
        return self._service.provider_calls()
    }
}

class SessionHighlightPending {
    _pending: SessionArtifactPending
    _source: Option<SessionSource>
}

imply SessionHighlightPending {
    micro cancel(mut self) -> unit {
        self._pending.cancel()
    }

    micro finish(mut self) -> SessionHighlightResult {
        let result: SessionArtifactResult = self._pending.finish()
        if result.value.is_none() || self._source.is_none() {
            return SessionHighlightResult { status: result.status, revision: result.revision, source_version: None, tokens: None, precision: None, reused: false }
        }
        let source: SessionSource = self._source.unwrap()
        match result.value.unwrap() {
            case HighlightTokens { tokens, precision }:
                return SessionHighlightResult { status: Ready, revision: result.revision, source_version: Some(source.version), tokens: Some(tokens), precision: Some(precision), reused: result.reused }
            else:
                return SessionHighlightResult { status: InvalidOutput, revision: result.revision, source_version: None, tokens: None, precision: None, reused: false }
        }
    }
}

micro session_valid_highlight(tokens: [SessionHighlightToken], text: utf8) -> bool {
    let mut index: usize = 0
    let mut previous_end: usize = 0
    while index < tokens.length() {
        let token: SessionHighlightToken = tokens⁅index⁆
        if token.category == "" || token.start >= token.end || token.start < previous_end || !session_valid_byte_range(text, token.start, token.end) {
            return false
        }
        previous_end = token.end
        index = index + 1
    }
    return true
}
