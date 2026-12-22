namespace nyar.language.valkyrie;

using nyar.language.valkyrie;

using std.data.text.valkyrie;
using std.text::{Utf8Builder};
using std.collection::{ArrayList};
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

structure ValkyrieFrozenSource {
    path: utf8
    relative_path: utf8
    sha256: utf8
    source: utf8
}

structure ValkyriePackageInput {
    id: utf8
    name: utf8
    directory: utf8
    dependencies: [ValkyriePackageDependency]
    units: [ValkyrieFrozenSource]
}

structure ValkyriePackageDependency {
    local_name: utf8
    target_id: utf8
}

structure ValkyrieCompileRequest {
    root_package_id: utf8
    product_name: utf8
    target: utf8
    host_abi: utf8
    preferred_entry: utf8
    packages: [ValkyriePackageInput]
    # 原生交付资源包：编码后的 locale 资源，空表示不嵌入资源节。
    locale_bundle: [u8]
    # 阶段观测开关：由构建请求的 verbose 派生，正常构建不向 stdout 打印调试信息。
    stage_log: bool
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

structure ValkyrieCompileStats {
    specialization_instances: usize
    specialization_reused: usize
    specialization_touched_nodes: usize
    specialization_map_slots: usize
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
    artifact: [u8]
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

micro failed_compile_result(error: ValkyrieCompileError) -> ValkyrieCompileResult {
    return failed_compile_result_with_stats(error, empty_compile_stats())
}

micro failed_compile_result_with_stats(error: ValkyrieCompileError, stats: ValkyrieCompileStats) -> ValkyrieCompileResult {
    return ValkyrieCompileResult {
        success: false,
        stage: error.stage,
        error: error,
        parsed_modules: [],
        hir_modules: [],
        mir_modules: [],
        entry_symbol: "",
        exported_symbols: [],
        artifact: [],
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
            index = index + 1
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

micro valkyrie_type_is_unit(ty: utf8) -> bool {
    return ty == "unit" || ty == "void"
}

micro valkyrie_type_is_bool(ty: utf8) -> bool {
    return ty == "bool"
}

micro valkyrie_type_is_text(ty: utf8) -> bool {
    return ty == "utf8" || ty == "string"
}

# 文本编码身份键：内建文本拼写与标准文本声明的规范限定名属于同一编码（01 §5.4）。
# 仅接受已冻结的标准声明全名，同名用户类型不在其列。
micro valkyrie_text_encoding_for_key(key: utf8) -> utf8 {
    let normalized: utf8 = valkyrie_normalize_separators(valkyrie_type_base(key))
    if normalized == "utf8" || normalized == "string" || normalized == "std.text.Utf8Text" {
        return "utf8"
    }
    if normalized == "utf16" || normalized == "std.text.Utf16Text" {
        return "utf16"
    }
    return ""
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
