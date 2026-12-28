namespace nyar.language.valkyrie;

using nyar.language.valkyrie;

using std.data.text.valkyrie;
using std.text::{Utf8Builder, Utf8Text};
using std.collection::{ArrayList};
using std.types.{Option};
using nyar.language.valkyrie.hir;
using nyar.language.valkyrie.mir;

# Default work budget for callers without a session policy.
micro valkyrie_default_instance_budget() -> usize { return 4096 }
micro valkyrie_default_application_budget() -> usize { return 4096 }
# Valkyrie 编译器阶段合同数据。阶段名固定为：
# parse / bind / typecheck / hir / mir / target / emit / complete
# 任一阶段失败都携带首个错误的阶段、源码路径与一基行列位置。

enums CompilationStage {
    Unknown
    Parse
    Bind
    Typecheck
    Hir
    Mir
    Target
    Emit
    Complete
    Locale
}

micro compilation_stage_text(stage: CompilationStage) -> utf8 {
    match stage {
        case Unknown:
            return ""
        case Parse:
            return "parse"
        case Bind:
            return "bind"
        case Typecheck:
            return "typecheck"
        case Hir:
            return "hir"
        case Mir:
            return "mir"
        case Target:
            return "target"
        case Emit:
            return "emit"
        case Complete:
            return "complete"
        case Locale:
            return "locale"
    }
}

structure ValkyrieSourceUnit {
    package_name: utf8
    path: utf8
    source: utf8
}

structure ValkyrieCompileError {
    package_id: utf8
    stage: CompilationStage
    owner: utf8
    code: utf8
    message: utf8
    arguments: [DiagnosticArgument]
    path: utf8
    span: ValkyrieSpan
    line: usize
    column: usize
}

structure ValkyrieCompileStats {
    specialization_instances: usize
    specialization_reused: usize
    specialization_touched_nodes: usize
    specialization_map_slots: usize
}

structure ProviderInstances {
    contract: ItemInstanceId
    implementation: ItemInstanceId
}

structure ProviderSlotRepresentation {
    # Explicit parameter positions followed by the single result slot.
    position: usize
    type_candidate: usize
}

structure ValkyrieProviderCandidate {
    representations: [ProviderSlotRepresentation]
    instances: Option<ProviderInstances>
    contract_id: DeclarationId
    implementation_id: DeclarationId
    origin: ValkyrieSpan
    conditions: ProviderConditions
}

structure ValkyrieCompileResult {
    origins: DeclarationOrigins
    success: bool
    stage: CompilationStage
    error: ValkyrieCompileError
    parsed_modules: [ValkyrieModule]
    module_package_ids: [utf8]
    hir_modules: [HirModule]
    mir_modules: [MirModule]
    exported_symbols: [utf8]
    provider_candidates: [ValkyrieProviderCandidate]
    type_hosts: TypeHostDeclarations
    instances: [ValkyrieSpecializationRecord]
    type_applications: [TypeApplicationEvidence]
    stats: ValkyrieCompileStats
}

micro empty_compile_stats() -> ValkyrieCompileStats {
    return ValkyrieCompileStats {
        specialization_instances: 0,
        specialization_reused: 0,
        specialization_touched_nodes: 0,
        specialization_map_slots: 0
    }
}

micro empty_compile_error() -> ValkyrieCompileError {
    return ValkyrieCompileError {
        package_id: "",
        stage: Unknown,
        owner: "nyar.language.valkyrie",
        code: "",
        message: "",
        arguments: [],
        path: "",
        span: ValkyrieSpan { start: 0, stop: 0 },
        line: 1,
        column: 1
    }
}

micro compile_error(
    stage: CompilationStage,
    code: utf8,
    message: utf8,
    path: utf8,
    span: ValkyrieSpan,
    line: usize,
    column: usize
) -> ValkyrieCompileError {
    return ValkyrieCompileError {
        package_id: "",
        stage: stage,
        owner: "nyar.language.valkyrie",
        code: code,
        message: message,
        arguments: [],
        path: path,
        span: span,
        line: line,
        column: column
    }
}

micro compile_error_with_owner(
    stage: CompilationStage,
    owner: utf8,
    code: utf8,
    message: utf8,
    arguments: [DiagnosticArgument],
    path: utf8,
    span: ValkyrieSpan,
    line: usize,
    column: usize
) -> ValkyrieCompileError {
    let mut error: ValkyrieCompileError = compile_error(stage, code, message, path, span, line, column)
    error.owner = owner
    error.arguments = arguments
    return error
}

micro failed_compile_result(error: ValkyrieCompileError) -> ValkyrieCompileResult {
    return failed_compile_result_with_stats(error, empty_compile_stats())
}

micro failed_compile_result_with_stats(error: ValkyrieCompileError, stats: ValkyrieCompileStats) -> ValkyrieCompileResult {
    return ValkyrieCompileResult {
        origins: empty_declaration_origins(),
        success: false,
        stage: error.stage,
        error: error,
        parsed_modules: [],
        module_package_ids: [],
        hir_modules: [],
        mir_modules: [],
        exported_symbols: [],
        provider_candidates: [],
        type_hosts: empty_type_host_declarations(),
        instances: [],
        type_applications: [],
        stats: stats
    }
}

# 诊断展示语言与机器字段分离：同一错误在不同展示语言下身份、位置和参数一致。
micro format_compile_error_localized(
    error: ValkyrieCompileError,
    entries: [DiagnosticMessageEntry],
    language: utf8
) -> utf8 {
    let template: utf8 = find_diagnostic_template(entries, error.owner, error.code, language)
    let path_text: utf8 = if error.path.length() > 0 { error.path } else { "<project>" }
    let rendered: utf8 = if template.length() > 0 {
        apply_diagnostic_template(template, error.arguments)
    }
    else if error.message.length() > 0 {
        error.message
    }
    else {
        format_diagnostic_arguments(error.arguments)
    }
    let mut detail: utf8 = ""
    if error.arguments.length() > 0 && template.length() == 0 {
        detail = " [" ++ format_diagnostic_arguments(error.arguments) ++ "]"
    }
    let suffix: utf8 = " (" ++ error.owner ++ "/" ++ error.code ++ ")" ++ detail
    return "[{compilation_stage_text(error.stage)}] {path_text}:{error.line}:{error.column}: {rendered}{suffix}"
}


# ── 通用文本/类型辅助 ──────────────────────────────────────────

micro valkyrie_type_is_space_byte(byte: u8) -> bool {
    return byte == 32 || byte == 9 || byte == 10 || byte == 13
}

micro valkyrie_trim_type_text(text: utf8) -> utf8 {
    let length: usize = text.byte_length()
    if length == 0 {
        return text
    }
    let mut has_space: bool = false
    let mut scan: usize = 0
    while scan < length {
        if valkyrie_type_is_space_byte(text.byte_at(scan)) {
            has_space = true
            break
        }
        scan = scan + 1
    }
    if !has_space {
        return text
    }
    let mut builder: Utf8Builder = Utf8Builder::new(length)
    let mut index: usize = 0
    while index < length {
        let byte: u8 = text.byte_at(index)
        if valkyrie_type_is_space_byte(byte) {
            # Removing the boundary in 'mut T' changes it into a nominal name.
            let start: usize = index
            while index < length && valkyrie_type_is_space_byte(text.byte_at(index)) { index = index + 1 }
            if start > 0 && index < length && valkyrie_type_is_identifier_byte(text.byte_at(start - 1))
                && valkyrie_type_is_identifier_byte(text.byte_at(index)) {
                let separator: char = ' '
                builder.append(separator)
            }
            continue
        }
        let ch: char = text.character_at_byte(index)
        builder.append(ch)
        let width: usize = text.char_width_at(index)
        if width == 0 {
            index = index + 1
        }
        else {
            index = index + width
        }
    }
    return builder.build()
}

micro valkyrie_type_is_self(ty: utf8) -> bool {
    return ty == "Self"
}

micro valkyrie_entity_name(name: utf8) -> utf8 {
    if name.length() == 0 {
        return ""
    }
    let parts: [utf8] = name.split("::")
    let mut last: utf8 = name
    let mut index: usize = 0
    while index < parts.length() {
        let part: utf8 = parts⁅index⁆
        if part.length() > 0 {
            last = part
        }
        index = index + 1
    }
    return last
}

# 展开 `Field(Name)` / `Name` 链为点分路径；供调用绑定使用。
micro valkyrie_expr_path_text(module: ValkyrieBodySyntax, expr_id: i32) -> utf8 {
    if expr_id < 0 || expr_id as usize >= module.expressions.length() {
        return ""
    }
    let expr: ValkyrieExpression = module.expressions⁅expr_id as usize⁆
    match expr.kind {
        case Name { path, applied_types }:
            return path
        case Field { object, field }:
            let prefix: utf8 = valkyrie_expr_path_text(module, object)
            if prefix.length() == 0 {
                return field
            }
            return prefix ++ "." ++ field
        else:
            return ""
    }
}
