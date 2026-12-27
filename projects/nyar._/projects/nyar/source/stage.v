namespace nyar;

using nyar;

using std.collection.{ArrayList, HashMap};
using std.types.{Option, Some, None};

# 分阶段查询边界。Nyar 只提供查询执行、依赖记录、复用与失效机制；
# 每一项事实的结果类型、等价性与诊断由对应 owner（语言前端、分析层、目标服务）持有。
# 会话层只保留受版本约束的结果引用、诊断和依赖，不持有可下转的万能结果、跨语言
# 事实大对象或贯穿全链的可变上下文（禁止 God Object / God IR）。

# 十项查询阶段。顺序即编译需求链的推进次序；各查询按需触发，不形成串行必经链。
enums QueryStage {
    Parse
    DeclIndex
    ScopeVisibility
    MemberCandidates
    TypeConstraint
    BodyCheck
    ClosedInstance
    HirMir
    TargetProjection
    Emit
}

micro stage_code(stage: QueryStage) -> u64 {
    match stage {
        case Parse:
            return 1
        case DeclIndex:
            return 2
        case ScopeVisibility:
            return 3
        case MemberCandidates:
            return 4
        case TypeConstraint:
            return 5
        case BodyCheck:
            return 6
        case ClosedInstance:
            return 7
        case HirMir:
            return 8
        case TargetProjection:
            return 9
        case Emit:
            return 10
    }
}

# 显式查询参数。参数名与取值由调用方给定；取值是查询身份的一部分，
# 但 Nyar 不解释其语义。
structure StageParam {
    name: utf8
    value: utf8
}

# 查询的稳定主体身份：包实例、包内路径、声明/实例/义务句柄，加显式参数。
# 主体由调用方与 owner 共同给定，Nyar 不据名称拼写猜测事实归属。
structure StageSubject {
    package_id: utf8
    file_path: utf8
    declaration: utf8
    params: [StageParam]
}

# 指向 owner 持有结果的不透明引用。句柄为空表示该阶段没有可交付结果。
# Nyar 不解引用句柄，不复制语言私有 IR。
structure StageResultRef {
    owner: utf8
    handle: utf8
}

structure StageQuery {
    request: SessionRequest
    subject: StageSubject
}

# 每个阶段由已注册的 owner 提供实现。run 只通过 SessionReads 观测不可变快照，
# 返回受检结果引用、诊断、结果摘要与所依赖的子查询引用。
structure StageProvider {
    stage: QueryStage
    language: utf8
    dialect: utf8
    owner: utf8
    version: u64
    run: micro(mut SessionReads, StageQuery) -> StageQueryResult
}

# 阶段查询结果信封。Nyar 持有引用与依赖，不持有信封背后的语言事实。
structure StageQueryResult {
    stage: QueryStage
    status: SessionQueryStatus
    revision: Option<u64>
    reference: StageResultRef
    diagnostics: [SessionDiagnostic]
    summary: utf8
    depends_on: [StageResultRef]
    observations: SessionObservations
    reused: bool
}

structure StageMemo {
    id: StageQueryId
    reference: StageResultRef
    diagnostics: [SessionDiagnostic]
    summary: utf8
    depends_on: [StageResultRef]
    observations: SessionObservations
}

structure StageQueryId {
    stage: QueryStage
    language: utf8
    dialect: utf8
    owner: utf8
    version: u64
    subject: StageSubject
}

structure StageQueryStats {
    hits: usize
    recomputes: usize
    missing: usize
    memos: usize
    invalidated: usize
}

micro stage_params_equal(a: [StageParam], b: [StageParam]) -> bool {
    if a.length() != b.length() {
        return false
    }
    let mut index: usize = 0
    while index < a.length() {
        if a⁅index⁆.name != b⁅index⁆.name || a⁅index⁆.value != b⁅index⁆.value {
            return false
        }
        index = index + 1
    }
    return true
}

micro stage_subject_equal(a: StageSubject, b: StageSubject) -> bool {
    if a.package_id != b.package_id || a.file_path != b.file_path || a.declaration != b.declaration {
        return false
    }
    return stage_params_equal(a.params, b.params)
}

micro stage_id_equal(a: StageQueryId, b: StageQueryId) -> bool {
    if stage_code(a.stage) != stage_code(b.stage) || a.version != b.version {
        return false
    }
    if a.language != b.language || a.dialect != b.dialect || a.owner != b.owner {
        return false
    }
    return stage_subject_equal(a.subject, b.subject)
}

micro stage_hash_text(text: utf8) -> u64 {
    let bytes: [u8] = text.bytes()
    let mut hash: u64 = 1469598103934665603
    let mut index: usize = 0
    while index < bytes.length() {
        hash = hash ^ (bytes⁅index⁆ as u64)
        hash = hash * 1099511628211
        index = index + 1
    }
    return hash
}

# 记忆条目索引键。哈希只做分桶；复用命中还必须逐字段比对 StageQueryId 与全部观测。
micro stage_query_key(id: StageQueryId) -> u64 {
    let mut hash: u64 = stage_code(id.stage)
    hash = hash * 31 + id.version
    hash = hash * 31 + stage_hash_text(id.language)
    hash = hash * 31 + stage_hash_text(id.dialect)
    hash = hash * 31 + stage_hash_text(id.owner)
    let mut index: usize = 0
    while index < id.subject.params.length() {
        hash = hash * 31 + stage_hash_text(id.subject.params⁅index⁆.name)
        hash = hash * 31 + stage_hash_text(id.subject.params⁅index⁆.value)
        index = index + 1
    }
    hash = hash * 31 + stage_hash_text(id.subject.package_id)
    hash = hash * 31 + stage_hash_text(id.subject.file_path)
    hash = hash * 31 + stage_hash_text(id.subject.declaration)
    return hash
}

class StageQueryService {
    _workspace: SessionWorkspace
    _providers: ArrayList<StageProvider>
    _memos: HashMap<u64, StageMemo>
    _graph: InvalidationGraph
    _hits: usize
    _recomputes: usize
    _missing: usize
}

imply StageQueryService {
    micro new(workspace: SessionWorkspace) -> Self {
        return StageQueryService {
            _workspace: workspace,
            _providers: ArrayList::new(0),
            _memos: HashMap::new(0),
            _graph: InvalidationGraph::new(),
            _hits: 0,
            _recomputes: 0,
            _missing: 0
        }
    }

    micro register(mut self, provider: StageProvider) -> bool {
        if provider.owner == "" || provider.language == "" {
            return false
        }
        let existing: [StageProvider] = self._providers.to_array()
        let mut index: usize = 0
        while index < existing.length() {
            let candidate: StageProvider = existing⁅index⁆
            if stage_code(candidate.stage) == stage_code(provider.stage) && candidate.language == provider.language && candidate.dialect == provider.dialect {
                return false
            }
            index = index + 1
        }
        self._providers.push(provider)
        return true
    }

    micro stats(self) -> StageQueryStats {
        return StageQueryStats {
            hits: self._hits,
            recomputes: self._recomputes,
            missing: self._missing,
            memos: self._memos.length(),
            invalidated: self._graph.invalidated_count()
        }
    }

    micro find_provider(self, stage: QueryStage, language: utf8, dialect: utf8) -> Option<StageProvider> {
        let existing: [StageProvider] = self._providers.to_array()
        let mut index: usize = 0
        while index < existing.length() {
            let provider: StageProvider = existing⁅index⁆
            if stage_code(provider.stage) == stage_code(stage) && provider.language == language && provider.dialect == dialect {
                return Some(provider)
            }
            index = index + 1
        }
        return None
    }

    micro query(self, stage: QueryStage, language: utf8, dialect: utf8, subject: StageSubject) -> StagePending {
        let current: Option<SessionInput> = self._workspace.snapshot()
        let mut revision: Option<u64> = None
        if current.is_some() { revision = Some(current.unwrap().revision) }
        return StagePending {
            _service: self, _stage: stage, _language: language, _dialect: dialect,
            _subject: subject, _revision: revision, _cancelled: false, _finished: false
        }
    }

    micro invalidate(mut self, dependency: DependencyId) -> usize {
        return self._graph.invalidate(dependency)
    }

    # Never accept just a handle or a valid bit as freshness evidence. Walk
    # only committed children, with a visited set for shared descendants.
    micro children_current(self, root: u64, memo: StageMemo, input: SessionInput) -> bool {
        if memo.depends_on.length() == 0 { return true }
        let mut queue: ArrayList<StageResultRef> = ArrayList::new(memo.depends_on.length())
        let mut visited: HashMap<u64, bool> = HashMap::new(0)
        let mut index: usize = 0
        while index < memo.depends_on.length() {
            queue.push(memo.depends_on⁅index⁆)
            index = index + 1
        }
        let mut cursor: usize = 0
        while cursor < queue.length() {
            let child: StageResultRef = queue⁅cursor⁆
            cursor = cursor + 1
            let producer: Option<u64> = self._graph.producer(stage_output(child))
            if producer.is_none() { return false }
            let key: u64 = producer.unwrap()
            if key == root || !self._graph.is_valid(key) { return false }
            if visited.contains_key(key) { continue }
            visited.insert(key, true)
            let existing: Option<StageMemo> = self._memos.get(key)
            if existing.is_none() { return false }
            let item: StageMemo = existing.unwrap()
            if !stage_same_result(item.reference, child) || !item.observations.matches_inputs(input, self._workspace.source_index()) { return false }
            let mut next: usize = 0
            while next < item.depends_on.length() {
                queue.push(item.depends_on⁅next⁆)
                next = next + 1
            }
        }
        return true
    }

    # A candidate-space observation can only be cached when attributed to
    # a declaration-index child with actual recorded inputs.
    micro declarations_proven(self, memo: StageMemo) -> bool {
        let mut index: usize = 0
        while index < memo.observations.decls.length() {
            let proof: Option<StageResultRef> = memo.observations.decls⁅index⁆.index_result
            if proof.is_none() { return false }
            let reference: StageResultRef = proof.unwrap()
            let key: Option<u64> = self._graph.producer(stage_output(reference))
            if key.is_none() { return false }
            let found: Option<StageMemo> = self._memos.get(key.unwrap())
            if found.is_none() { return false }
            let item: StageMemo = found.unwrap()
            if stage_code(item.id.stage) != stage_code(DeclIndex)
                || item.id.language != memo.id.language || item.id.dialect != memo.id.dialect
                || session_has_errors(item.diagnostics) { return false }
            let reads: SessionObservations = item.observations
            if reads.sources.length() == 0 && reads.package_files.length() == 0 && item.depends_on.length() == 0 {
                return false
            }
            index = index + 1
        }
        return true
    }

    micro resolve_stage(mut self, stage: QueryStage, language: utf8, dialect: utf8, subject: StageSubject, input: SessionInput) -> StageQueryResult {
        let revision: Option<u64> = Some(input.revision)
        let provider: Option<StageProvider> = self.find_provider(stage, language, dialect)
        if provider.is_none() {
            self._missing = self._missing + 1
            return stage_failure(stage, revision, MissingProvider)
        }
        let owned: StageProvider = provider.unwrap()
        let id: StageQueryId = StageQueryId {
            stage: stage, language: language, dialect: dialect,
            owner: owned.owner, version: owned.version, subject: subject
        }
        let key: u64 = stage_query_key(id)
        let existing: Option<StageMemo> = self._memos.get(key)
        if existing.is_some() {
            let memo: StageMemo = existing.unwrap()
            if stage_id_equal(memo.id, id) && self._graph.is_valid(key) && memo.observations.matches_inputs(input, self._workspace.source_index())
                && self.children_current(key, memo, input) {
                self._hits = self._hits + 1
                return stage_ready(memo, revision, true)
            }
        }
        self._recomputes = self._recomputes + 1
        let request: SessionRequest = SessionRequest {
            language: language, dialect: dialect,
            file: SessionFileId { package_id: subject.package_id, path: subject.file_path },
            range: None
        }
        let stage_query: StageQuery = StageQuery { request: request, subject: subject }
        let mut reads: SessionReads = SessionReads::new(input, self._workspace.source_index())
        let computed: StageQueryResult = owned.run(reads, stage_query)
        let current: Option<SessionInput> = self._workspace.snapshot()
        if current.is_none() || current.unwrap().revision != input.revision { return stage_failure(stage, revision, Stale) }
        match computed.status {
            case Ready: ()
            else: return stage_failure(stage, revision, computed.status)
        }
        if stage_code(computed.stage) != stage_code(stage) || computed.reference.owner != owned.owner
            || (computed.reference.handle == "" && !session_has_errors(computed.diagnostics))
            || (computed.revision.is_some() && computed.revision.unwrap() != input.revision) {
            return stage_failure(stage, revision, InvalidOutput)
        }
        let observed: SessionObservations = reads.observations()
        let memo: StageMemo = StageMemo {
            id: id, reference: computed.reference, diagnostics: computed.diagnostics, summary: computed.summary,
            depends_on: stage_children(computed.depends_on, observed.decls), observations: observed
        }
        if !self.children_current(key, memo, input) { return stage_failure(stage, revision, InvalidOutput) }
        if self.declarations_proven(memo) {
            if !self._graph.record(key, stage_output(memo.reference), stage_dependencies(memo)) {
                return stage_failure(stage, revision, InvalidOutput)
            }
            self._memos.insert(key, memo)
        }
        return stage_ready(memo, revision, false)
    }
}

micro stage_output(reference: StageResultRef) -> DependencyId {
    return DependencyId { kind: ChildQuery, package_id: reference.owner, local: reference.handle, detail: "" }
}

micro stage_same_result(left: StageResultRef, right: StageResultRef) -> bool {
    return left.owner == right.owner && left.handle == right.handle
}

micro stage_children(children: [StageResultRef], decls: [SessionDeclRead]) -> [StageResultRef] {
    if decls.length() == 0 { return children }
    let mut result: ArrayList<StageResultRef> = ArrayList::new(children.length() + decls.length())
    let mut index: usize = 0
    while index < children.length() {
        result.push(children⁅index⁆)
        index = index + 1
    }
    index = 0
    while index < decls.length() {
        let proof: Option<StageResultRef> = decls⁅index⁆.index_result
        if proof.is_some() { result.push(proof.unwrap()) }
        index = index + 1
    }
    return result.to_array()
}

micro stage_dependencies(memo: StageMemo) -> [DependencyId] {
    let mut deps: ArrayList<DependencyId> = ArrayList::new(0)
    let mut source_index: usize = 0
    while source_index < memo.observations.sources.length() {
        let read: SessionSourceRead = memo.observations.sources⁅source_index⁆
        deps.push(DependencyId { kind: Source, package_id: read.file.package_id, local: read.file.path, detail: "" })
        source_index = source_index + 1
    }
    let mut edge_index: usize = 0
    while edge_index < memo.observations.edges.length() {
        let read: SessionEdgeRead = memo.observations.edges⁅edge_index⁆
        deps.push(DependencyId { kind: Edge, package_id: read.from_package, local: read.local_name, detail: "" })
        edge_index = edge_index + 1
    }
    let mut option_index: usize = 0
    while option_index < memo.observations.options.length() {
        let read: SessionOptionRead = memo.observations.options⁅option_index⁆
        deps.push(DependencyId { kind: Option, package_id: "", local: read.name, detail: "" })
        option_index = option_index + 1
    }
    let mut decl_index: usize = 0
    while decl_index < memo.observations.decls.length() {
        let read: SessionDeclRead = memo.observations.decls⁅decl_index⁆
        deps.push(DependencyId { kind: DeclSpace, package_id: read.scope, local: read.name, detail: read.receiver })
        decl_index = decl_index + 1
    }
    let mut files_index: usize = 0
    while files_index < memo.observations.package_files.length() {
        let package_id: utf8 = memo.observations.package_files⁅files_index⁆.package_id
        deps.push(DependencyId { kind: PackageFiles, package_id: package_id, local: "", detail: "" })
        files_index = files_index + 1
    }
    let mut edges_index: usize = 0
    while edges_index < memo.observations.package_edges.length() {
        let package_id: utf8 = memo.observations.package_edges⁅edges_index⁆.package_id
        deps.push(DependencyId { kind: PackageEdges, package_id: package_id, local: "", detail: "" })
        edges_index = edges_index + 1
    }
    let mut child_index: usize = 0
    while child_index < memo.depends_on.length() {
        let child: StageResultRef = memo.depends_on⁅child_index⁆
        deps.push(stage_output(child))
        child_index = child_index + 1
    }
    return deps.to_array()
}

micro stage_ready(memo: StageMemo, revision: Option<u64>, reused: bool) -> StageQueryResult {
    return StageQueryResult {
        stage: memo.id.stage, status: Ready, revision: revision, reference: memo.reference,
        diagnostics: memo.diagnostics, summary: memo.summary, depends_on: memo.depends_on,
        observations: memo.observations, reused: reused
    }
}

micro stage_failure(stage: QueryStage, revision: Option<u64>, status: SessionQueryStatus) -> StageQueryResult {
    let empty: SessionObservations = SessionObservations {
        demand: None, sources: [], edges: [], options: [], decls: [], package_files: [], package_edges: []
    }
    return StageQueryResult {
        stage: stage, status: status, revision: revision,
        reference: StageResultRef { owner: "", handle: "" }, diagnostics: [],
        summary: "", depends_on: [], observations: empty, reused: false
    }
}

# Delaying provider execution prevents a cancelled request from replacing
# language-owned handles while the memo still points at the old result.
class StagePending {
    _service: StageQueryService
    _stage: QueryStage
    _language: utf8
    _dialect: utf8
    _subject: StageSubject
    _revision: Option<u64>
    _cancelled: bool
    _finished: bool
}

imply StagePending {
    micro cancel(mut self) -> unit { self._cancelled = true }

    micro finish(mut self) -> StageQueryResult {
        if self._finished { return stage_failure(self._stage, self._revision, Finished) }
        self._finished = true
        if self._cancelled { return stage_failure(self._stage, self._revision, Cancelled) }
        if self._revision.is_none() { return stage_failure(self._stage, self._revision, MissingSnapshot) }
        let current: Option<SessionInput> = self._service._workspace.snapshot()
        if current.is_none() || current.unwrap().revision != self._revision.unwrap() {
            return stage_failure(self._stage, self._revision, Stale)
        }
        return self._service.resolve_stage(self._stage, self._language, self._dialect, self._subject, current.unwrap())
    }
}
