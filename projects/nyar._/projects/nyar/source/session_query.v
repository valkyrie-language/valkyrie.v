namespace nyar;

using nyar;

using std.collection.{ArrayList};
using std.types.{Option, Some, None};

class SessionWorkspace {
    _files: SessionSourceIndex
    _current: Option<SessionInput>
}

imply SessionWorkspace {
    micro new() -> Self {
        return SessionWorkspace { _current: None, _files: SessionSourceIndex::new() }
    }

    micro install(mut self, input: SessionInput) -> bool {
        if self._current.is_some() && input.revision <= self._current.unwrap().revision {
            return false
        }
        let mut files: SessionSourceIndex = SessionSourceIndex::new()
        if !session_index_input(input, files) {
            return false
        }
        self._files = files
        self._current = Some(input)
        return true
    }

    micro source_index(self) -> SessionSourceIndex {
        return self._files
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

class SessionMemo {
    validated_revision: u64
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

    micro find(self, request: SessionRequest, provider: SessionProvider, input: SessionInput, files: SessionSourceIndex) -> Option<SessionMemo> {
        let mut index: usize = 0
        while index < self._entries.length() {
            let mut item: SessionMemo = self._entries⁅index⁆
            if session_same_request(item.request, request) && item.implementation == provider.implementation && item.version == provider.version && item.reads.matches_indexed(input, files) {
                item.validated_revision = input.revision
                return Some(item)
            }
            index = index + 1
        }
        return None
    }

    # Revisions are workspace-local. Only a package result verified in this
    # service can authorize a build; a gate from another workspace cannot.
    micro checked_package(self, request: SessionPackageRequest, revision: u64) -> bool {
        let mut index: usize = 0
        while index < self._entries.length() {
            let item: SessionMemo = self._entries⁅index⁆
            if item.validated_revision == revision && item.request.is_package()
                && item.request.file.package_id == request.root_package_id
                && item.request.language == request.language && item.request.dialect == request.dialect {
                return !session_has_errors(item.value)
            }
            index = index + 1
        }
        return false
    }

    micro store(mut self, memo: SessionMemo) -> unit {
        let mut index: usize = 0
        while index < self._entries.length() {
            let previous: SessionMemo = self._entries⁅index⁆
            if session_same_request(previous.request, memo.request)
                && session_same_observed_demand(previous.reads.demand, memo.reads.demand) {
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
    _build_providers: ArrayList<SessionBuildProvider>
    _cache: SessionMemoTable
    _provider_calls: usize
}

imply SessionService {
    micro new(workspace: SessionWorkspace) -> Self {
        return SessionService {
            _workspace: workspace,
            _providers: ArrayList::new(0),
            _build_providers: ArrayList::new(0),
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
        let mut revision: Option<u64> = None
        if current.is_some() { revision = Some(current.unwrap().revision) }
        return SessionPending {
            _service: self, _request: request, _package_scope: package_scope,
            _revision: revision, _cancelled: false, _finished: false
        }
    }

    micro resolve_query(mut self, input: SessionInput, request: SessionRequest, package_scope: bool) -> SessionQueryResult {
        let revision: Option<u64> = Some(input.revision)
        let mut index: usize = 0
        while index < self._providers.length() {
            let provider: SessionProvider = self._providers⁅index⁆
            if provider.language == request.language && provider.dialect == request.dialect {
                return self.resolve_registered(input, request, provider, package_scope)
            }
            index = index + 1
        }
        return session_query_failure(revision, MissingProvider)
    }

    micro resolve_registered(mut self, input: SessionInput, request: SessionRequest, provider: SessionProvider, package_scope: bool) -> SessionQueryResult {
        let revision: Option<u64> = Some(input.revision)
        let mut reads: SessionReads = SessionReads::new(input, self._workspace.source_index())
        if package_scope {
            if !self._workspace.source_index().has_package(request.file.package_id) {
                return session_query_failure(revision, MissingPackage)
            }
        }
        else {
            let source: Option<SessionSource> = reads.source(request.file)
            if source.is_none() {
                return session_query_failure(revision, MissingSource)
            }
            if request.range.is_some() {
                let range: SessionRange = request.range.unwrap()
                if !session_valid_byte_range(source.unwrap().text, range.start, range.end) {
                    return session_query_failure(revision, InvalidRange)
                }
            }
        }
        let cached: Option<SessionMemo> = self._cache.find(request, provider, input, self._workspace.source_index())
        if cached.is_some() {
            return SessionQueryResult { status: Ready, revision: revision, value: Some(cached.unwrap().value), reused: true }
        }
        self._provider_calls = self._provider_calls + 1
        let value: [SessionDiagnostic] = provider.run(reads, request)
        let memo: SessionMemo = SessionMemo {
            validated_revision: input.revision,
            request: request, implementation: provider.implementation, version: provider.version,
            reads: reads.observations(), value: value
        }
        let current: Option<SessionInput> = self._workspace.snapshot()
        if current.is_none() || current.unwrap().revision != input.revision {
            return session_query_failure(revision, Stale)
        }
        self._cache.store(memo)
        return SessionQueryResult { status: Ready, revision: revision, value: Some(value), reused: false }
    }
}

micro session_query_failure(revision: Option<u64>, status: SessionQueryStatus) -> SessionQueryResult {
    return SessionQueryResult { status: status, revision: revision, value: None, reused: false }
}

# A cancelled or superseded query must not replace the language owner's
# checked package while its previous diagnostic memo is still installed.
class SessionPending {
    _service: SessionService
    _request: SessionRequest
    _package_scope: bool
    _revision: Option<u64>
    _cancelled: bool
    _finished: bool
}

imply SessionPending {
    micro cancel(mut self) -> unit { self._cancelled = true }

    micro finish(mut self) -> SessionQueryResult {
        if self._finished { return session_query_failure(self._revision, Finished) }
        self._finished = true
        if self._cancelled { return session_query_failure(self._revision, Cancelled) }
        if self._revision.is_none() { return session_query_failure(self._revision, MissingSnapshot) }
        let current: Option<SessionInput> = self._service._workspace.snapshot()
        if current.is_none() || current.unwrap().revision != self._revision.unwrap() {
            return session_query_failure(self._revision, Stale)
        }
        return self._service.resolve_query(current.unwrap(), self._request, self._package_scope)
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
