namespace nyar.language.valkyrie;

using nyar;
using nyar.language.valkyrie;
using std.collection.{ArrayList, HashMap};
using std.types.{Option, Some, None};
using std.data.text.valkyrie;

# Sessions address UTF-8 bytes. The parser reports scalar offsets in the
# expanded text, whose scalar positions coincide with the original input.
micro valkyrie_session_diagnostic(error: ValkyrieCompileError, original: Option<SessionSource>) -> SessionDiagnostic {
    let mut arguments: ArrayList<SessionOption> = ArrayList::new(error.arguments.length())
    let mut index: usize = 0
    while index < error.arguments.length() {
        let argument: DiagnosticArgument = error.arguments⁅index⁆
        arguments.push(SessionOption { name: argument.name, value: argument.value })
        index = index + 1
    }
    let mut location: Option<SessionLocation> = None
    if original.is_some() {
        let source: SessionSource = original.unwrap()
        if error.span.start <= error.span.stop && error.span.stop <= source.text.length() {
            location = Some(SessionLocation {
                file: source.file, version: source.version,
                start: source.text.slice(0, error.span.start).byte_length(),
                end: source.text.slice(0, error.span.stop).byte_length(),
                line: error.line, column: error.column
            })
        }
    }
    return SessionDiagnostic {
        owner: error.owner, stage: compilation_stage_text(error.stage), code: error.code,
        severity: Error, arguments: arguments.to_array(), location: location, related: []
    }
}

micro valkyrie_session_error(code: utf8, file: SessionFileId) -> SessionDiagnostic {
    return valkyrie_request_diagnostic("parse", code, file)
}

micro valkyrie_request_diagnostic(stage: utf8, code: utf8, file: SessionFileId) -> SessionDiagnostic {
    return SessionDiagnostic {
        owner: "nyar.language.valkyrie", code: code, stage: stage, severity: Error,
        arguments: [SessionOption { name: "package_id", value: file.package_id },
                    SessionOption { name: "path", value: file.path }],
        location: None, related: []
    }
}

structure ValkyrieSessionParse {
    handle: utf8
    module: ValkyrieModule
}

# Each file owns one live parse. A replaced handle must never resolve to a
# different module, even when the caller reuses a document version number.
class ValkyrieParseStore {
    _packages: HashMap<utf8, HashMap<utf8, ValkyrieSessionParse>>
    _serial: u64
}

imply ValkyrieParseStore {
    micro new() -> Self {
        return ValkyrieParseStore { _packages: HashMap::new(0), _serial: 0 }
    }

    micro publish(mut self, file: SessionFileId, module: ValkyrieModule) -> utf8 {
        self._serial = self._serial + 1
        let handle: utf8 = "parse:{self._serial}"
        let item: ValkyrieSessionParse = ValkyrieSessionParse { handle: handle, module: module }
        let existing: Option<HashMap<utf8, ValkyrieSessionParse>> = self._packages.get(file.package_id)
        if existing.is_some() {
            let mut files: HashMap<utf8, ValkyrieSessionParse> = existing.unwrap()
            files.insert(file.path, item)
        }
        else {
            let mut files: HashMap<utf8, ValkyrieSessionParse> = HashMap::new(0)
            files.insert(file.path, item)
            self._packages.insert(file.package_id, files)
        }
        return handle
    }

    micro resolve(self, file: SessionFileId, reference: StageResultRef) -> Option<ValkyrieModule> {
        if reference.owner != "nyar.language.valkyrie" { return None }
        let files: Option<HashMap<utf8, ValkyrieSessionParse>> = self._packages.get(file.package_id)
        if files.is_none() { return None }
        let item: Option<ValkyrieSessionParse> = files.unwrap().get(file.path)
        if item.is_none() || item.unwrap().handle != reference.handle { return None }
        return Some(item.unwrap().module)
    }
}

micro valkyrie_parse_response(reads: SessionReads, handle: utf8, diagnostics: [SessionDiagnostic]) -> StageQueryResult {
    return StageQueryResult {
        stage: Parse, status: Ready, revision: None,
        reference: StageResultRef { owner: "nyar.language.valkyrie", handle: handle },
        diagnostics: diagnostics, summary: handle, depends_on: [], observations: reads.observations(), reused: false
    }
}

micro valkyrie_parse_source(mut reads: SessionReads, file: SessionFileId, mut parses: ValkyrieParseStore) -> StageQueryResult {
    let original: Option<SessionSource> = reads.source(file)
    if original.is_none() {
        return valkyrie_parse_response(reads, "", [valkyrie_session_error("valkyrie.parse.missing_source", file)])
    }
    let mut source: utf8 = original.unwrap().text
    if valkyrie_source_has_arch_directive(source) {
        let arch: Option<utf8> = reads.option("arch_tag")
        if arch.is_none() || arch.unwrap().length() == 0 {
            return valkyrie_parse_response(reads, "", [valkyrie_session_error("valkyrie.parse.missing_arch", file)])
        }
        source = valkyrie_expand_arch_template(source, arch.unwrap())
    }
    match parse_valkyrie(file.path, source) {
        case Fine(module):
            # StagePending invokes this owner only after cancellation and
            # revision checks. A pending query cannot evict a committed parse.
            let handle: utf8 = parses.publish(file, valkyrie_desugar_module_interpolations(module))
            return valkyrie_parse_response(reads, handle, [])
        case Fail(diagnostic):
            let error: ValkyrieCompileError = compile_error_with_owner(
                Parse, diagnostic.owner, diagnostic.code, diagnostic.message, diagnostic.arguments,
                diagnostic.path, diagnostic.span, diagnostic.line, diagnostic.column)
            return valkyrie_parse_response(reads, "", [valkyrie_session_diagnostic(error, original)])
    }
}
