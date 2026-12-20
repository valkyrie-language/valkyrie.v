namespace nyar.language.valkyrie;

using std.data.text.valkyrie;
using nyar.language.valkyrie.hir;
using nyar.language.valkyrie.mir;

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

structure ValkyrieCompileResult {
    success: bool
    stage: CompilationStage
    error: ValkyrieCompileError
    parsed_modules: [ValkyrieModule]
    hir_modules: [HirModule]
    mir_modules: [MirModule]
    entry_symbol: utf8
    exported_symbols: [utf8]
}

micro empty_compile_error() -> ValkyrieCompileError {
    return ValkyrieCompileError {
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

micro compile_error_at_source(
    source: utf8,
    stage: CompilationStage,
    code: utf8,
    message: utf8,
    path: utf8,
    span: ValkyrieSpan
) -> ValkyrieCompileError {
    let position: TextPosition = valkyrie_position_at(source, span.start)
    return compile_error(stage, code, message, path, span, position.line, position.column)
}

micro failed_compile_result(error: ValkyrieCompileError) -> ValkyrieCompileResult {
    return ValkyrieCompileResult {
        success: false,
        stage: error.stage,
        error: error,
        parsed_modules: [],
        hir_modules: [],
        mir_modules: [],
        entry_symbol: "",
        exported_symbols: []
    }
}

micro failed_stage_result(stage: CompilationStage, code: utf8, message: utf8) -> ValkyrieCompileResult {
    return failed_compile_result(compile_error(stage, code, message, "", ValkyrieSpan { start: 0, stop: 0 }, 1, 1))
}

micro format_compile_error(error: ValkyrieCompileError) -> utf8 {
    let path_text: utf8 = if error.path.length() > 0 { error.path } else { "<project>" }
    let message_text: utf8 = if error.message.length() > 0 {
        error.message
    }
    else {
        format_diagnostic_arguments(error.arguments)
    }
    return "[" ++ compilation_stage_text(error.stage) ++ "] "
        ++ path_text ++ ":" ++ "{error.line}" ++ ":" ++ "{error.column}"
        ++ ": " ++ message_text
        ++ " (" ++ error.owner ++ "/" ++ error.code ++ ")"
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
    return "[" ++ compilation_stage_text(error.stage) ++ "] "
        ++ path_text ++ ":" ++ "{error.line}" ++ ":" ++ "{error.column}"
        ++ ": " ++ rendered
        ++ suffix
}

# Valkyrie 编译器内置诊断资源（首版覆盖已结构化迁移的错误；资源文件见 locale/*.von）。
micro valkyrie_builtin_diagnostic_entries() -> [DiagnosticMessageEntry] {
    return [
        DiagnosticMessageEntry {
            owner: "nyar.language.valkyrie",
            code: "VAL_TYPECHECK_ASSIGNMENT_MISMATCH",
            language: "zh-CN",
            template: "赋值类型不匹配：期望 \{0\}，实际 \{1\}"
        },
        DiagnosticMessageEntry {
            owner: "nyar.language.valkyrie",
            code: "VAL_TYPECHECK_ASSIGNMENT_MISMATCH",
            language: "en-US",
            template: "Cannot assign \{1\} to a value of type \{0\}."
        },
        DiagnosticMessageEntry {
            owner: "nyar.language.valkyrie",
            code: "VAL_TYPECHECK_ASSIGNMENT_MISMATCH",
            language: "ja-JP",
            template: "型 \{0\} の変数に型 \{1\} の値を代入できません。"
        }
    ]
}

# ── 通用文本/类型辅助 ──────────────────────────────────────────

micro valkyrie_trim_type_text(text: utf8) -> utf8 {
    let trimmed: utf8 = text.trim()
    if trimmed.length() == 0 {
        return trimmed
    }
    let mut cleaned: utf8 = ""
    let mut index: usize = 0
    while index < trimmed.length() {
        let part: utf8 = trimmed.slice(index, 1)
        if part != " " && part != "\t" && part != "\n" && part != "\r" {
            cleaned = cleaned ++ part
        }
        index = index + 1
    }
    return cleaned
}

micro valkyrie_type_is_unit(ty: utf8) -> bool {
    return ty == "unit" || ty == "void"
}

micro valkyrie_type_is_bool(ty: utf8) -> bool {
    return ty == "bool"
}

micro valkyrie_type_is_text(ty: utf8) -> bool {
    return ty == "utf8" || ty == "string"
}

micro valkyrie_type_is_char(ty: utf8) -> bool {
    return ty == "char"
}

micro valkyrie_type_is_null(ty: utf8) -> bool {
    return ty == "null"
}

micro valkyrie_type_is_self(ty: utf8) -> bool {
    return ty == "Self"
}

micro valkyrie_type_is_empty_array(ty: utf8) -> bool {
    return ty == "[]"
}

micro valkyrie_type_is_default_integer(ty: utf8) -> bool {
    return ty == "i64"
}

micro valkyrie_type_is_array_container(ty: utf8) -> bool {
    let base: utf8 = valkyrie_type_last_segment(valkyrie_type_base(ty))
    return base == "ArrayList" || base == "List" || base == "Array"
}

micro valkyrie_type_is_option(ty: utf8) -> bool {
    return valkyrie_type_last_segment(valkyrie_type_base(ty)) == "Option"
}

micro valkyrie_type_is_array_sugar(ty: utf8) -> bool {
    let trimmed: utf8 = valkyrie_trim_type_text(ty)
    return trimmed.starts_with("[") && trimmed.ends_with("]") && trimmed.length() >= 3
}

micro valkyrie_is_integer_type(ty: utf8) -> bool {
    return ty == "i8" || ty == "i16" || ty == "i32" || ty == "i64"
        || ty == "u8" || ty == "u16" || ty == "u32" || ty == "u64"
        || ty == "isize" || ty == "usize"
}

micro valkyrie_is_float_type(ty: utf8) -> bool {
    return ty == "f32" || ty == "f64"
}

micro valkyrie_is_numeric_type(ty: utf8) -> bool {
    return valkyrie_is_integer_type(ty) || valkyrie_is_float_type(ty)
}

micro valkyrie_is_builtin_type(ty: utf8) -> bool {
    return valkyrie_is_numeric_type(ty)
        || ty == "bool" || ty == "char" || ty == "utf8" || ty == "string"
        || ty == "unit" || ty == "void" || ty == "any" || ty == "object"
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
micro valkyrie_expr_path_text(module: ValkyrieModule, expr_id: i32) -> utf8 {
    if expr_id < 0 || expr_id as usize >= module.expressions.length() {
        return ""
    }
    let expr: ValkyrieExpression = module.expressions⁅expr_id as usize⁆
    match expr.kind {
        case Name { path }:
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
