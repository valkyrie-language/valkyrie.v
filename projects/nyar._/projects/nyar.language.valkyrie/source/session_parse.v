namespace nyar.language.valkyrie;

using nyar;
using nyar.language.valkyrie;
using std.collection.{ArrayList, HashMap};
using std.types.{Option, Some, None};
using std.data.text.{TextSource, SyntaxTreeView, new_syntax_tree_view, text_source_for_label};
using std.data.text.valkyrie;
using std.diagnostic.{Diagnostic};

# Sessions address UTF-8 bytes. The parser reports scalar offsets in the
# preserved source, whose scalar positions coincide with the original input.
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

micro valkyrie_session_parse_diagnostics(diagnostics: [ValkyrieDiagnostic], original: Option<SessionSource>) -> [SessionDiagnostic] {
    let mut out: ArrayList<SessionDiagnostic> = ArrayList::new(diagnostics.length())
    let mut index: usize = 0
    while index < diagnostics.length() {
        let diagnostic: ValkyrieDiagnostic = diagnostics⁅index⁆
        let error: ValkyrieCompileError = compile_error_with_owner(
            Parse, diagnostic.owner, diagnostic.code, diagnostic.message, diagnostic.arguments,
            diagnostic.path, diagnostic.span, diagnostic.line, diagnostic.column)
        out.push(valkyrie_session_diagnostic(error, original))
        index = index + 1
    }
    return out.to_array()
}

# 宏层产出统一 `std.diagnostic.Diagnostic`（UTF-8 字节半开区间）；会话诊断合同要求码点区间，
# 这里显式做一次字节→码点换算并补齐一基行列，不直接把两种 Diagnostic 数组混传。
micro valkyrie_session_macro_diagnostics(diagnostics: [Diagnostic], path: utf8, original: Option<SessionSource>) -> [SessionDiagnostic] {
    let mut source_text: utf8 = ""
    if original.is_some() {
        source_text = original.unwrap().text
    }
    let source_bytes: usize = source_text.byte_length()
    let mut mapped: ArrayList<ValkyrieDiagnostic> = ArrayList::new(diagnostics.length())
    let mut index: usize = 0
    while index < diagnostics.length() {
        let item: Diagnostic = diagnostics⁅index⁆
        let mut byte_start: usize = item.span.start
        let mut byte_stop: usize = item.span.end
        if byte_start > source_bytes { byte_start = source_bytes }
        if byte_stop > source_bytes { byte_stop = source_bytes }
        let scalar_start: usize = source_text.byte_slice(0, byte_start).length()
        let scalar_stop: usize = source_text.byte_slice(0, byte_stop).length()
        let position = valkyrie_position_at(source_text, scalar_start)
        mapped.push(new_valkyrie_diagnostic(path, item.code, item.message, scalar_start, scalar_stop, position.line, position.column))
        index = index + 1
    }
    return valkyrie_session_parse_diagnostics(mapped.to_array(), original)
}

# 宏展开未实现前不再预读 `arch_tag` 或伪造宏依赖；宏语法在正式展开器落地前按语法错误处理。
micro valkyrie_parse_source(mut reads: SessionReads, file: SessionFileId, mut parses: ValkyrieParseStore) -> StageQueryResult {
    let original: Option<SessionSource> = reads.source(file)
    if original.is_none() {
        return valkyrie_parse_response(reads, "", [valkyrie_session_error("valkyrie.parse.missing_source", file)])
    }
    let frozen: SessionSource = original.unwrap()
    let source: utf8 = frozen.text
    let file: SessionFileId = frozen.file
    let source_label: utf8 = "nyar.language.valkyrie.session:" ++ file.package_id ++ ":" ++ file.path
    let source_snapshot: TextSource = text_source_for_label(source_label, frozen.version as usize, source)
    match parse_valkyrie_document(file.path, source_snapshot) {
        case Fine(document):
            # 与批编译同一准入：视图绑定失败或仍有未展开宏调用时不得发布模块。
            let bound_view: Option<SyntaxTreeView<ValkyrieTokenKind, ValkyrieSyntaxKind>> = new_syntax_tree_view(document.cst, document.source)
            match bound_view {
                case Some(view):
                    # 只有 CST 含 `<% match arch %>` 时才通过 SessionReads.option 读取并记录 arch_tag 依赖；
                    # 普通源码 reads.observations() 不增加 option，改 arch_tag 不会使普通源码解析失效。
                    let mut target_arch: Option<utf8> = None
                    if valkyrie_macro_uses_target(view) {
                        target_arch = reads.option(valkyrie_macro_target_option_key())
                    }
                    let macro_result: ValkyrieMacroExpansion = valkyrie_macro_expand_for_target(view, target_arch)
                    if macro_result.diagnostics.length() > 0 {
                        return valkyrie_parse_response(reads, "", valkyrie_session_macro_diagnostics(macro_result.diagnostics, file.path, original))
                    }
                    if macro_result.source_changed {
                        # 展开后文本（已删宏控制壳、保留选中分支声明）走同一 parse_valkyrie_document 正式入口。
                        let expanded_snapshot: TextSource = text_source_for_label(source_label, frozen.version as usize, macro_result.expanded_text)
                        match parse_valkyrie_document(file.path, expanded_snapshot) {
                            case Fine(expanded_doc):
                                let expanded_handle: utf8 = parses.publish(file, valkyrie_desugar_module_interpolations(expanded_doc.module))
                                return valkyrie_parse_response(reads, expanded_handle, [])
                            case Partial(expanded_partial):
                                return valkyrie_parse_response(reads, "", valkyrie_session_parse_diagnostics(expanded_partial.diagnostics, original))
                            case Failed(expanded_failed):
                                return valkyrie_parse_response(reads, "", valkyrie_session_parse_diagnostics(expanded_failed, original))
                        }
                    }
                case None:
                    let unbound: ValkyrieDiagnostic = new_valkyrie_diagnostic_with_arguments(
                        file.path, "valkyrie.parse.view_unbound", [], 0, 0, 1, 1)
                    let mut unbound_list: ArrayList<ValkyrieDiagnostic> = ArrayList::new(1)
                    unbound_list.push(unbound)
                    return valkyrie_parse_response(reads, "", valkyrie_session_parse_diagnostics(unbound_list.to_array(), original))
            }
            # StagePending invokes this owner only after cancellation and
            # revision checks. A pending query cannot evict a committed parse.
            let handle: utf8 = parses.publish(file, valkyrie_desugar_module_interpolations(document.module))
            return valkyrie_parse_response(reads, handle, [])
        case Partial(document):
            return valkyrie_parse_response(reads, "", valkyrie_session_parse_diagnostics(document.diagnostics, original))
        case Failed(diagnostics):
            return valkyrie_parse_response(reads, "", valkyrie_session_parse_diagnostics(diagnostics, original))
    }
}
