namespace nyar;

using nyar;

using std.types.{Option, Some, None};

structure SessionBuildInput {
    language: utf8
    dialect: utf8
    root_package_id: utf8
    snapshot: SessionInput
}

structure SessionBuildGate {
    check: SessionQueryResult
    input: Option<SessionBuildInput>
}

imply SessionService {
    # Use the same service, scope and options as package check. The host may
    # pass the returned frozen input to a target adapter only when present.
    micro check_for_build(mut self, request: SessionPackageRequest) -> SessionBuildGate {
        let mut pending: SessionPending = self.prepare_package(request)
        let checked: SessionQueryResult = pending.finish()
        if checked.value.is_none() || checked.revision.is_none() || session_has_errors(checked.value.unwrap()) {
            return SessionBuildGate { check: checked, input: None }
        }
        let current: Option<SessionInput> = self._workspace.snapshot()
        if current.is_none() || current.unwrap().revision != checked.revision.unwrap() {
            let stale: SessionQueryResult = SessionQueryResult {
                status: Stale, revision: checked.revision, value: None, reused: false
            }
            return SessionBuildGate { check: stale, input: None }
        }
        let input: SessionBuildInput = SessionBuildInput { language: request.language, dialect: request.dialect, root_package_id: request.root_package_id, snapshot: current.unwrap() }
        return SessionBuildGate { check: checked, input: Some(input) }
    }
}

micro session_has_errors(diagnostics: [SessionDiagnostic]) -> bool {
    let mut index: usize = 0
    while index < diagnostics.length() {
        match diagnostics⁅index⁆.severity {
            case Error:
                return true
            else:
                index = index + 1
        }
    }
    return false
}

# 构建结果归 nyar 会话层：语言检查事实与平台制品分属各自 owner，
# 制品字节只经已注册的构建提供方回填，会话层不合并语言 MIR、不选择 ABI。
structure SessionBuildArtifact {
    owner: utf8
    file_name: utf8
    target: utf8
    format: utf8
    bytes: [u8]
    metadata: [SessionOption]
}

structure SessionBuildStatistic {
    name: utf8
    value: i64
}

structure BuildResult {
    revision: Option<u64>
    diagnostics: [SessionDiagnostic]
    artifacts: [SessionBuildArtifact]
    statistics: [SessionBuildStatistic]
}

structure SessionBuildOptions {
    language: utf8
    dialect: utf8
    product_name: utf8
    target: utf8
    host_abi: utf8
    stage_log: bool
    locale_bundle: [u8]
}

structure SessionBuildRequest {
    root_package_id: utf8
    snapshot: SessionInput
    options: SessionBuildOptions
}

structure SessionBuildProvider {
    target: utf8
    host_abi: utf8
    language: utf8
    dialect: utf8
    implementation: utf8
    version: u64
    run: micro(SessionBuildRequest) -> BuildResult
}

micro session_build_diagnostic(code: utf8, stage: utf8, name: utf8, value: utf8) -> SessionDiagnostic {
    return SessionDiagnostic {
        owner: "nyar",
        code: code,
        stage: stage,
        severity: Error,
        arguments: [SessionOption { name: name, value: value }],
        location: None,
        related: []
    }
}

imply SessionService {
    micro register_build_provider(mut self, provider: SessionBuildProvider) -> bool {
        if provider.target == "" || provider.language == "" || provider.implementation == "" {
            return false
        }
        let mut index: usize = 0
        while index < self._build_providers.length() {
            let existing: SessionBuildProvider = self._build_providers⁅index⁆
            if existing.language == provider.language && existing.dialect == provider.dialect && existing.target == provider.target && existing.host_abi == provider.host_abi {
                return false
            }
            index = index + 1
        }
        self._build_providers.push(provider)
        return true
    }

    # 只有检查通过且快照未过期时构建入口才进入已注册的构建提供方；
    # 未注册提供方返回结构化失败诊断，不生成占位制品。
    micro build(mut self, gate: SessionBuildGate, options: SessionBuildOptions) -> BuildResult {
        let revision: Option<u64> = gate.check.revision
        if gate.input.is_none() || gate.check.value.is_none() || revision.is_none() || session_has_errors(gate.check.value.unwrap()) {
            return BuildResult { revision: revision, diagnostics: session_gate_diagnostics(gate), artifacts: [], statistics: [] }
        }
        let input: SessionBuildInput = gate.input.unwrap()
        let current: Option<SessionInput> = self._workspace.snapshot()
        if current.is_none() || current.unwrap().revision != revision.unwrap() || input.snapshot.revision != revision.unwrap() {
            return session_build_rejected(revision, "nyar.build.stale", options.target)
        }
        let snapshot: SessionInput = current.unwrap()
        match snapshot.demand {
            case UnspecifiedDemand: return session_build_rejected(revision, "nyar.build.missing_demand", options.target)
            case FullCheck: return session_build_rejected(revision, "nyar.build.check_only", options.target)
            case NoEntries: return session_build_rejected(revision, "nyar.build.empty_demand", options.target)
            else: ()
        }
        let checked: SessionPackageRequest = SessionPackageRequest {
            language: input.language, dialect: input.dialect, root_package_id: input.root_package_id
        }
        if !self._cache.checked_package(checked, snapshot.revision) {
            return session_build_rejected(revision, "nyar.build.gate_blocked", options.target)
        }
        let index_snapshot: SessionSourceIndex = self._workspace.source_index()
        if !index_snapshot.has_package(input.root_package_id) || !session_build_options_match(index_snapshot, options) {
            return session_build_rejected(revision, "nyar.build.input_mismatch", options.target)
        }
        let mut index: usize = 0
        while index < self._build_providers.length() {
            let provider: SessionBuildProvider = self._build_providers⁅index⁆
            if provider.language == options.language && provider.dialect == options.dialect
                && input.language == options.language && input.dialect == options.dialect
                && provider.target == options.target && provider.host_abi == options.host_abi {
                let result: BuildResult = provider.run(SessionBuildRequest {
                    root_package_id: input.root_package_id, snapshot: snapshot, options: options
                })
                let latest: Option<SessionInput> = self._workspace.snapshot()
                if latest.is_none() || latest.unwrap().revision != snapshot.revision || result.revision.is_none() || result.revision.unwrap() != snapshot.revision {
                    return session_build_rejected(revision, "nyar.build.stale", options.target)
                }
                if session_has_errors(result.diagnostics) {
                    return BuildResult { revision: revision, diagnostics: result.diagnostics, artifacts: [], statistics: result.statistics }
                }
                let mut output: usize = 0
                while output < result.artifacts.length() {
                    let artifact: SessionBuildArtifact = result.artifacts⁅output⁆
                    if artifact.owner != provider.implementation || artifact.target != options.target || artifact.format == "" || artifact.file_name == "" || artifact.bytes.length() == 0 {
                        return session_build_rejected(revision, "nyar.build.invalid_artifact", options.target)
                    }
                    output = output + 1
                }
                return result
            }
            index = index + 1
        }
        return BuildResult {
            revision: revision,
            diagnostics: [session_build_diagnostic("nyar.build.provider_missing", "build", "target", options.target)],
            artifacts: [],
            statistics: []
        }
    }
}

micro session_build_rejected(revision: Option<u64>, code: utf8, target: utf8) -> BuildResult {
    return BuildResult {
        revision: revision,
        diagnostics: [session_build_diagnostic(code, "build", "target", target)],
        artifacts: [], statistics: []
    }
}

micro session_gate_diagnostics(gate: SessionBuildGate) -> [SessionDiagnostic] {
    if gate.check.value.is_some() && session_has_errors(gate.check.value.unwrap()) {
        return gate.check.value.unwrap()
    }
    let code: utf8 = match gate.check.status {
        case MissingProvider: "nyar.check.provider_missing"
        case MissingSnapshot: "nyar.check.snapshot_missing"
        case MissingPackage: "nyar.check.package_missing"
        case InvalidOutput: "nyar.check.invalid_input"
        else: "nyar.build.gate_blocked"
    }
    return [session_build_diagnostic(code, "check", "gate", "")]
}

micro session_build_options_match(snapshot: SessionSourceIndex, options: SessionBuildOptions) -> bool {
    let target: Option<utf8> = snapshot.option("target")
    let abi: Option<utf8> = snapshot.option("host_abi")
    let product: Option<utf8> = snapshot.option("product_name")
    return (target.is_none() || target.unwrap() == options.target)
        && (abi.is_none() || abi.unwrap() == options.host_abi)
        && (product.is_none() || product.unwrap() == options.product_name)
}
