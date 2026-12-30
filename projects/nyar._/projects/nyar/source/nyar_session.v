namespace nyar;

using nyar;

using std.types.{Option, Some, None};

# Nyar 会话门面。装配工作区快照、分阶段查询服务、既有的检查门服务和生命周期协议。
# 会话只持有机制与受版本约束的引用；不持久化编译器大对象、跨语言事实大对象或
# 贯穿全链的可变上下文。check、build、CLI 与 Node buildProject 消费同一套查询机制。

structure ArtifactEntry {
    owner: utf8
    handle: utf8
    format: utf8
    metadata: [SessionOption]
}

structure ArtifactReceipt {
    revision: Option<u64>
    entries: [ArtifactEntry]
}

structure ArtifactManifest {
    revision: Option<u64>
    entries: [ArtifactEntry]
    committed: bool
}

class NyarSession {
    _workspace: SessionWorkspace
    _stages: StageQueryService
    _check: SessionService
    _lifetime: SessionLifetime
}

# 由冻结请求创建会话。输入身份合法性由 session_index_input 核验；
# 输入被拒绝时会话仍创建，但快照为空，后续查询返回 MissingSnapshot。
micro nyar_session_create(input: SessionInput) -> NyarSession {
    let mut workspace: SessionWorkspace = SessionWorkspace::new()
    workspace.install(input)
    return nyar_session_for_workspace(workspace)
}

micro nyar_session_empty() -> NyarSession {
    return nyar_session_for_workspace(SessionWorkspace::new())
}

micro nyar_session_for_workspace(workspace: SessionWorkspace) -> NyarSession {
    return NyarSession {
        _workspace: workspace,
        _stages: StageQueryService::new(workspace),
        _check: SessionService::new(workspace),
        _lifetime: SessionLifetime::new()
    }
}

imply NyarSession {
    micro register_stage(mut self, provider: StageProvider) -> bool {
        return self._stages.register(provider)
    }

    micro register_check(mut self, provider: SessionProvider) -> bool {
        return self._check.register(provider)
    }

    micro register_build_provider(mut self, provider: SessionBuildProvider) -> bool {
        return self._check.register_build_provider(provider)
    }

    micro stage_service(self) -> StageQueryService {
        return self._stages
    }

    micro next_revision(self) -> u64 {
        let current: Option<SessionInput> = self._workspace.snapshot()
        if current.is_none() { return 1 }
        return current.unwrap().revision + 1
    }

    # A frozen producer without editor document versions can use the revision
    # of the last text change. A reintroduced file receives a fresh version.
    micro frozen_source(self, file: SessionFileId, text: utf8, revision: u64) -> SessionSource {
        # An empty workspace has never published a source version. In a cold
        # install, hashing the same package identity for every file cannot
        # find a previous version and would only create lookup temporaries.
        if self._workspace.snapshot().is_none() {
            return SessionSource { file: file, version: revision, text: text }
        }
        let files: SessionSourceIndex = self._workspace.source_index()
        let previous: Option<SessionSource> = files.lookup(file)
        if previous.is_some() && previous.unwrap().text == text { return previous.unwrap() }
        return SessionSource { file: file, version: revision, text: text }
    }

    micro install(mut self, input: SessionInput) -> bool {
        return self._workspace.install(input)
    }

    micro check_for_build(mut self, request: SessionPackageRequest) -> SessionBuildGate {
        return self._check.check_for_build(request)
    }

    micro build(mut self, gate: SessionBuildGate, options: SessionBuildOptions) -> BuildResult {
        return self._check.build(gate, options)
    }

    micro check_service(mut self) -> SessionService {
        return self._check
    }

    micro lifetime(self) -> SessionLifetime {
        return self._lifetime
    }

    micro stage_stats(self) -> StageQueryStats {
        return self._stages.stats()
    }

    # 十项分阶段查询。每个查询只携带阶段身份、语言/方言、owner 版本与稳定主体；
    # 返回值是受检引用与诊断，不回传语言私有事实。

    micro nyar_query_parse(mut self, language: utf8, dialect: utf8, subject: StageSubject) -> StageQueryResult {
        let mut pending: StagePending = self._stages.query(Parse, language, dialect, subject)
        return pending.finish()
    }

    micro nyar_query_decl_index(mut self, language: utf8, dialect: utf8, subject: StageSubject) -> StageQueryResult {
        let mut pending: StagePending = self._stages.query(DeclIndex, language, dialect, subject)
        return pending.finish()
    }

    micro nyar_query_scope_visibility(mut self, language: utf8, dialect: utf8, subject: StageSubject) -> StageQueryResult {
        let mut pending: StagePending = self._stages.query(ScopeVisibility, language, dialect, subject)
        return pending.finish()
    }

    micro nyar_query_member_candidates(mut self, language: utf8, dialect: utf8, subject: StageSubject) -> StageQueryResult {
        let mut pending: StagePending = self._stages.query(MemberCandidates, language, dialect, subject)
        return pending.finish()
    }

    micro nyar_query_type_constraint(mut self, language: utf8, dialect: utf8, subject: StageSubject) -> StageQueryResult {
        let mut pending: StagePending = self._stages.query(TypeConstraint, language, dialect, subject)
        return pending.finish()
    }

    micro nyar_query_body_check(mut self, language: utf8, dialect: utf8, subject: StageSubject) -> StageQueryResult {
        let mut pending: StagePending = self._stages.query(BodyCheck, language, dialect, subject)
        return pending.finish()
    }

    micro nyar_query_closed_instance(mut self, language: utf8, dialect: utf8, subject: StageSubject) -> StageResultRef {
        let mut pending: StagePending = self._stages.query(ClosedInstance, language, dialect, subject)
        let result: StageQueryResult = pending.finish()
        return result.reference
    }

    micro nyar_query_hir_mir(mut self, language: utf8, dialect: utf8, subject: StageSubject) -> StageResultRef {
        let mut pending: StagePending = self._stages.query(HirMir, language, dialect, subject)
        let result: StageQueryResult = pending.finish()
        return result.reference
    }

    micro nyar_query_target_projection(mut self, language: utf8, dialect: utf8, subject: StageSubject) -> StageResultRef {
        let mut pending: StagePending = self._stages.query(TargetProjection, language, dialect, subject)
        let result: StageQueryResult = pending.finish()
        return result.reference
    }

    micro nyar_query_emit(mut self, language: utf8, dialect: utf8, subject: StageSubject) -> StageQueryResult {
        let mut pending: StagePending = self._stages.query(Emit, language, dialect, subject)
        return pending.finish()
    }

    # 制品提交只核对回执所属代次，登记条目引用；会话不合并 MIR、不反推语义。
    # 回执代次与当前快照不一致时 committed 为 false，不生成新制品。
    micro nyar_artifact_commit(mut self, receipt: ArtifactReceipt) -> ArtifactManifest {
        let current: Option<SessionInput> = self._workspace.snapshot()
        if current.is_none() {
            return ArtifactManifest { revision: receipt.revision, entries: [], committed: false }
        }
        let current_revision: u64 = current.unwrap().revision
        if receipt.revision.is_none() || receipt.revision.unwrap() != current_revision {
            return ArtifactManifest { revision: receipt.revision, entries: [], committed: false }
        }
        return ArtifactManifest { revision: receipt.revision, entries: receipt.entries, committed: true }
    }
}
