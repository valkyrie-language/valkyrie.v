namespace nyar;

using nyar;

using std.types.{Option, Some, None};

structure SessionTextEdit {
    start: usize
    end: usize
    replacement: utf8
}

structure SessionFormatResult {
    status: SessionQueryStatus
    revision: Option<u64>
    source_version: Option<u64>
    edits: Option<[SessionTextEdit]>
    reused: bool
}

class SessionFormat {
    _workspace: SessionWorkspace
    _service: SessionArtifactService
}

imply SessionFormat {
    micro new(workspace: SessionWorkspace) -> Self {
        return SessionFormat { _workspace: workspace, _service: SessionArtifactService::new(workspace, FormatOutput) }
    }

    micro register(mut self, provider: SessionArtifactProvider) -> bool {
        return self._service.register(provider)
    }

    micro prepare(mut self, request: SessionRequest) -> SessionFormatPending {
        let current: Option<SessionInput> = self._workspace.snapshot()
        let mut source: Option<SessionSource> = None
        if current.is_some() {
            source = session_source(current.unwrap(), request.file)
        }
        return SessionFormatPending { _pending: self._service.prepare(request), _source: source }
    }

    micro provider_calls(self) -> usize {
        return self._service.provider_calls()
    }
}

class SessionFormatPending {
    _pending: SessionArtifactPending
    _source: Option<SessionSource>
}

imply SessionFormatPending {
    micro cancel(mut self) -> unit {
        self._pending.cancel()
    }

    micro finish(mut self) -> SessionFormatResult {
        let result: SessionArtifactResult = self._pending.finish()
        if result.value.is_none() || self._source.is_none() {
            return SessionFormatResult { status: result.status, revision: result.revision, source_version: None, edits: None, reused: false }
        }
        let source: SessionSource = self._source.unwrap()
        match result.value.unwrap() {
            case FormatEdits { edits }:
                return SessionFormatResult { status: Ready, revision: result.revision, source_version: Some(source.version), edits: Some(edits), reused: result.reused }
            else:
                return SessionFormatResult { status: InvalidOutput, revision: result.revision, source_version: None, edits: None, reused: false }
        }
    }
}

# Providers return edits in ascending byte order. Multiple edits at the same
# start offset are ambiguous, including two insertions.
micro session_valid_edits(edits: [SessionTextEdit], text: utf8) -> bool {
    let mut index: usize = 0
    let mut previous_start: usize = 0
    let mut previous_end: usize = 0
    while index < edits.length() {
        let edit: SessionTextEdit = edits⁅index⁆
        if !session_valid_byte_range(text, edit.start, edit.end) {
            return false
        }
        if index > 0 && (edit.start <= previous_start || edit.start < previous_end) {
            return false
        }
        previous_start = edit.start
        previous_end = edit.end
        index = index + 1
    }
    return true
}

micro session_valid_byte_range(text: utf8, start: usize, end: usize) -> bool {
    let bytes: usize = text.byte_length()
    if start > end || end > bytes {
        return false
    }
    return session_byte_boundary(text, start, bytes) && session_byte_boundary(text, end, bytes)
}

micro session_byte_boundary(text: utf8, offset: usize, size: usize) -> bool {
    if offset == size {
        return true
    }
    let byte: u8 = text.byte_at(offset)
    return byte < 0x80 || byte >= 0xC0
}
