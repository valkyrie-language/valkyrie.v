namespace nyar;

using nyar;

using std.types.{Option, Some, None};

structure SessionBuildInput {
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
        let input: SessionBuildInput = SessionBuildInput { root_package_id: request.root_package_id, snapshot: current.unwrap() }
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
