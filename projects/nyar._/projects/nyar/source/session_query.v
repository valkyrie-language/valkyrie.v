namespace nyar;

using nyar;

using std.collection.{ArrayList};
using std.types.{Option, Some, None};

class SessionWorkspace {
    _current: Option<SessionInput>
}

imply SessionWorkspace {
    micro new() -> Self {
        return SessionWorkspace { _current: None }
    }

    micro install(mut self, input: SessionInput) -> bool {
        if self._current.is_some() && input.revision <= self._current.unwrap().revision {
            return false
        }
        if !session_valid_input(input) {
            return false
        }
        self._current = Some(input)
        return true
    }

    micro snapshot(self) -> Option<SessionInput> {
        return self._current
    }
}

structure SessionRequest {
    language: utf8
    dialect: utf8
    file: SessionFileId
    range: Option<SessionRange>
}

structure SessionPackageRequest {
    language: utf8
    dialect: utf8
    root_package_id: utf8
}

imply SessionRequest {
    # A package callback receives the root ID without a selected document.
    micro is_package(self) -> bool {
        return self.file.path == ""
    }
}

structure SessionRange {
    start: usize
    end: usize
}

structure SessionProvider {
    language: utf8
    dialect: utf8
    implementation: utf8
    version: u64
    run: micro(mut SessionReads, SessionRequest) -> [SessionDiagnostic]
}

enums SessionQueryStatus {
    Ready
    MissingSnapshot
    MissingProvider
    MissingSource
    MissingPackage
    InvalidRange
    InvalidOutput
    Cancelled
    Stale
    Finished
}

structure SessionQueryResult {
    status: SessionQueryStatus
    revision: Option<u64>
    value: Option<[SessionDiagnostic]>
    reused: bool
}

structure SessionMemo {
    request: SessionRequest
    implementation: utf8
    version: u64
    reads: SessionObservations
    value: [SessionDiagnostic]
}

class SessionMemoTable {
    _entries: ArrayList<SessionMemo>
}

imply SessionMemoTable {
    micro new() -> Self {
        return SessionMemoTable { _entries: ArrayList::new(0) }
    }

    micro find(self, request: SessionRequest, provider: SessionProvider, input: SessionInput) -> Option<SessionMemo> {
        let mut index: usize = 0
        while index < self._entries.length() {
            let item: SessionMemo = self._entries⁅index⁆
            if session_same_request(item.request, request) && item.implementation == provider.implementation && item.version == provider.version && item.reads.matches(input) {
                return Some(item)
            }
            index = index + 1
        }
        return None
    }

    micro store(mut self, memo: SessionMemo) -> unit {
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

class SessionService {
    _workspace: SessionWorkspace
    _providers: ArrayList<SessionProvider>
    _cache: SessionMemoTable
    _provider_calls: usize
}

imply SessionService {
    micro new(workspace: SessionWorkspace) -> Self {
        return SessionService {
            _workspace: workspace,
            _providers: ArrayList::new(0),
            _cache: SessionMemoTable::new(),
            _provider_calls: 0
        }
    }

    micro register(mut self, provider: SessionProvider) -> bool {
        if provider.language == "" || provider.implementation == "" {
            return false
        }
        let mut index: usize = 0
        while index < self._providers.length() {
            let existing: SessionProvider = self._providers.to_array()⁅index⁆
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

    micro prepare(mut self, request: SessionRequest) -> SessionPending {
        return self.prepare_scope(request, false)
    }

    micro prepare_package(mut self, request: SessionPackageRequest) -> SessionPending {
        let query: SessionRequest = SessionRequest {
            language: request.language, dialect: request.dialect, range: None,
            file: SessionFileId { package_id: request.root_package_id, path: "" }
        }
        return self.prepare_scope(query, true)
    }

    micro prepare_scope(mut self, request: SessionRequest, package_scope: bool) -> SessionPending {
        let current: Option<SessionInput> = self._workspace.snapshot()
        if current.is_none() {
            return session_pending(self._workspace, self._cache, None, MissingSnapshot, None, false)
        }
        let input: SessionInput = current.unwrap()
        let revision: Option<u64> = Some(input.revision)
        let mut index: usize = 0
        while index < self._providers.length() {
            let provider: SessionProvider = self._providers.to_array()⁅index⁆
            if provider.language == request.language && provider.dialect == request.dialect {
                return self.prepare_registered(input, request, provider, package_scope)
            }
            index = index + 1
        }
        return session_pending(self._workspace, self._cache, revision, MissingProvider, None, false)
    }

    micro prepare_registered(mut self, input: SessionInput, request: SessionRequest, provider: SessionProvider, package_scope: bool) -> SessionPending {
        let revision: Option<u64> = Some(input.revision)
        let mut reads: SessionReads = SessionReads::new(input)
        if package_scope {
            if !session_has_package(input.packages, request.file.package_id) {
                return session_pending(self._workspace, self._cache, revision, MissingPackage, None, false)
            }
        }
        else {
            let source: Option<SessionSource> = reads.source(request.file)
            if source.is_none() {
                return session_pending(self._workspace, self._cache, revision, MissingSource, None, false)
            }
            if request.range.is_some() {
                let range: SessionRange = request.range.unwrap()
                if range.start > range.end || range.end > source.unwrap().text.length() {
                    return session_pending(self._workspace, self._cache, revision, InvalidRange, None, false)
                }
            }
        }
        let cached: Option<SessionMemo> = self._cache.find(request, provider, input)
        if cached.is_some() {
            return session_pending(self._workspace, self._cache, revision, Ready, cached, true)
        }
        self._provider_calls = self._provider_calls + 1
        let value: [SessionDiagnostic] = provider.run(reads, request)
        let memo: SessionMemo = SessionMemo {
            request: request, implementation: provider.implementation, version: provider.version,
            reads: reads.observations(), value: value
        }
        return session_pending(self._workspace, self._cache, revision, Ready, Some(memo), false)
    }
}

class SessionPending {
    _workspace: SessionWorkspace
    _cache: SessionMemoTable
    _revision: Option<u64>
    _status: SessionQueryStatus
    _memo: Option<SessionMemo>
    _reused: bool
    _cancelled: bool
    _finished: bool
}

micro session_pending(workspace: SessionWorkspace, cache: SessionMemoTable, revision: Option<u64>, status: SessionQueryStatus, memo: Option<SessionMemo>, reused: bool) -> SessionPending {
    return SessionPending {
        _workspace: workspace, _cache: cache, _revision: revision, _status: status,
        _memo: memo, _reused: reused, _cancelled: false, _finished: false
    }
}

imply SessionPending {
    micro cancel(mut self) -> unit {
        self._cancelled = true
    }

    micro finish(mut self) -> SessionQueryResult {
        if self._finished {
            return SessionQueryResult { status: Finished, revision: self._revision, value: None, reused: false }
        }
        self._finished = true
        if self._cancelled {
            return SessionQueryResult { status: Cancelled, revision: self._revision, value: None, reused: false }
        }
        if self._revision.is_some() {
            let current: Option<SessionInput> = self._workspace.snapshot()
            if current.is_none() || current.unwrap().revision != self._revision.unwrap() {
                return SessionQueryResult { status: Stale, revision: self._revision, value: None, reused: false }
            }
        }
        if self._memo.is_none() {
            return SessionQueryResult { status: self._status, revision: self._revision, value: None, reused: false }
        }
        let memo: SessionMemo = self._memo.unwrap()
        if !self._reused {
            self._cache.store(memo)
        }
        return SessionQueryResult { status: Ready, revision: self._revision, value: Some(memo.value), reused: self._reused }
    }
}

micro session_same_request(left: SessionRequest, right: SessionRequest) -> bool {
    if left.language != right.language || left.dialect != right.dialect || !session_same_file(left.file, right.file) {
        return false
    }
    if left.range.is_some() != right.range.is_some() {
        return false
    }
    if left.range.is_some() {
        let a: SessionRange = left.range.unwrap()
        let b: SessionRange = right.range.unwrap()
        return a.start == b.start && a.end == b.end
    }
    return true
}
