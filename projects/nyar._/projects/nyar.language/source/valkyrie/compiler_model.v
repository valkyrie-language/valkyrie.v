namespace nyar.language.valkyrie;

using std.data.text.valkyrie;
using std.text::{Utf8Builder};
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
    artifact: [u8]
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
    return ValkyrieCompileResult {
        success: false,
        stage: error.stage,
        error: error,
        parsed_modules: [],
        hir_modules: [],
        mir_modules: [],
        entry_symbol: "",
        exported_symbols: [],
        artifact: []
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

micro valkyrie_builtin_entry(code: utf8, language: utf8, template: utf8) -> DiagnosticMessageEntry {
    return DiagnosticMessageEntry {
        owner: "nyar.language.valkyrie",
        code: code,
        language: language,
        template: template
    }
}

# Valkyrie 编译器内置诊断资源（首版覆盖已结构化迁移的错误；资源文件见 locale/*.von）。
micro valkyrie_builtin_diagnostic_entries() -> [DiagnosticMessageEntry] {
    return [
        valkyrie_builtin_entry("VAL_TYPECHECK_ASSIGNMENT_MISMATCH", "zh-CN", "赋值类型不匹配：期望 \{0\}，实际 \{1\}"),
        valkyrie_builtin_entry("VAL_TYPECHECK_ASSIGNMENT_MISMATCH", "en-US", "Cannot assign \{1\} to a value of type \{0\}."),
        valkyrie_builtin_entry("VAL_TYPECHECK_ASSIGNMENT_MISMATCH", "ja-JP", "型 \{0\} の変数に型 \{1\} の値を代入できません。"),
        valkyrie_builtin_entry("VAL_TYPECHECK_INITIALIZATION_MISMATCH", "zh-CN", "初始化类型不匹配：期望 \{0\}，实际 \{1\}"),
        valkyrie_builtin_entry("VAL_TYPECHECK_INITIALIZATION_MISMATCH", "en-US", "Cannot initialize a value of type \{0\} with \{1\}."),
        valkyrie_builtin_entry("VAL_TYPECHECK_INITIALIZATION_MISMATCH", "ja-JP", "型 \{0\} の変数を型 \{1\} の値で初期化できません。"),
        valkyrie_builtin_entry("VAL_TYPECHECK_COMPOUND_ASSIGNMENT_NUMERIC_TARGET", "zh-CN", "复合赋值需要数值左值：\{0\}"),
        valkyrie_builtin_entry("VAL_TYPECHECK_COMPOUND_ASSIGNMENT_NUMERIC_TARGET", "en-US", "Compound assignment requires a numeric target, found \{0\}."),
        valkyrie_builtin_entry("VAL_TYPECHECK_COMPOUND_ASSIGNMENT_NUMERIC_TARGET", "ja-JP", "複合代入の左辺には数値型が必要です：\{0\}"),
        valkyrie_builtin_entry("VAL_TYPECHECK_COMPOUND_ASSIGNMENT_MISMATCH", "zh-CN", "复合赋值类型不匹配：\{0\} 与 \{1\}"),
        valkyrie_builtin_entry("VAL_TYPECHECK_COMPOUND_ASSIGNMENT_MISMATCH", "en-US", "Compound assignment type mismatch: \{0\} and \{1\}."),
        valkyrie_builtin_entry("VAL_TYPECHECK_COMPOUND_ASSIGNMENT_MISMATCH", "ja-JP", "複合代入の型が一致しません：\{0\} と \{1\}"),
        valkyrie_builtin_entry("VAL_TYPECHECK_INVALID_ASSIGNMENT_TARGET", "zh-CN", "赋值目标无效"),
        valkyrie_builtin_entry("VAL_TYPECHECK_INVALID_ASSIGNMENT_TARGET", "en-US", "Invalid assignment target."),
        valkyrie_builtin_entry("VAL_TYPECHECK_INVALID_ASSIGNMENT_TARGET", "ja-JP", "代入先が無効です。"),
        valkyrie_builtin_entry("VAL_TYPECHECK_ASSIGNMENT_TARGET_NOT_LVALUE", "zh-CN", "赋值目标必须是局部变量或字段"),
        valkyrie_builtin_entry("VAL_TYPECHECK_ASSIGNMENT_TARGET_NOT_LVALUE", "en-US", "Assignment target must be a local variable or field."),
        valkyrie_builtin_entry("VAL_TYPECHECK_ASSIGNMENT_TARGET_NOT_LVALUE", "ja-JP", "代入先はローカル変数またはフィールドでなければなりません。"),
        valkyrie_builtin_entry("VAL_TYPECHECK_CONSTANT_INITIALIZATION_MISMATCH", "zh-CN", "常量初始化类型不匹配：期望 \{0\}，实际 \{1\}"),
        valkyrie_builtin_entry("VAL_TYPECHECK_CONSTANT_INITIALIZATION_MISMATCH", "en-US", "Cannot initialize constant of type \{0\} with \{1\}."),
        valkyrie_builtin_entry("VAL_TYPECHECK_CONSTANT_INITIALIZATION_MISMATCH", "ja-JP", "定数型 \{0\} を型 \{1\} の値で初期化できません。"),
        valkyrie_builtin_entry("VAL_TYPECHECK_UNKNOWN_TYPE", "zh-CN", "未知类型标注：\{0\}"),
        valkyrie_builtin_entry("VAL_TYPECHECK_UNKNOWN_TYPE", "en-US", "Unknown type annotation: \{0\}."),
        valkyrie_builtin_entry("VAL_TYPECHECK_UNKNOWN_TYPE", "ja-JP", "未知の型注釈：\{0\}"),
        valkyrie_builtin_entry("VAL_TYPECHECK_UNKNOWN_CAST_TYPE", "zh-CN", "未知转换目标类型：\{0\}"),
        valkyrie_builtin_entry("VAL_TYPECHECK_UNKNOWN_CAST_TYPE", "en-US", "Unknown cast target type: \{0\}."),
        valkyrie_builtin_entry("VAL_TYPECHECK_UNKNOWN_CAST_TYPE", "ja-JP", "未知の変換先型：\{0\}"),
        valkyrie_builtin_entry("VAL_TYPECHECK_CAST", "zh-CN", "不支持的类型转换：\{0\} as \{1\}"),
        valkyrie_builtin_entry("VAL_TYPECHECK_CAST", "en-US", "Unsupported cast from \{0\} to \{1\}."),
        valkyrie_builtin_entry("VAL_TYPECHECK_CAST", "ja-JP", "サポートされていない型変換：\{0\} as \{1\}"),
        valkyrie_builtin_entry("VAL_TYPECHECK_RETURN_VALUE_IN_UNIT", "zh-CN", "unit 函数不能返回非 unit 值：实际 \{0\}"),
        valkyrie_builtin_entry("VAL_TYPECHECK_RETURN_VALUE_IN_UNIT", "en-US", "A unit function cannot return a non-unit value, found \{0\}."),
        valkyrie_builtin_entry("VAL_TYPECHECK_RETURN_VALUE_IN_UNIT", "ja-JP", "unit 関数は unit 以外の値を返せません：\{0\}"),
        valkyrie_builtin_entry("VAL_TYPECHECK_RETURN_MISMATCH", "zh-CN", "返回值类型不匹配：期望 \{0\}，实际 \{1\}"),
        valkyrie_builtin_entry("VAL_TYPECHECK_RETURN_MISMATCH", "en-US", "Return type mismatch: expected \{0\}, found \{1\}."),
        valkyrie_builtin_entry("VAL_TYPECHECK_RETURN_MISMATCH", "ja-JP", "戻り値の型が一致しません：期待 \{0\}、実際 \{1\}"),
        valkyrie_builtin_entry("VAL_TYPECHECK_RETURN_MISSING", "zh-CN", "非 unit 函数必须返回值：期望 \{0\}"),
        valkyrie_builtin_entry("VAL_TYPECHECK_RETURN_MISSING", "en-US", "Non-unit function must return a value of type \{0\}."),
        valkyrie_builtin_entry("VAL_TYPECHECK_RETURN_MISSING", "ja-JP", "unit 以外の関数は値を返す必要があります：期待 \{0\}"),
        valkyrie_builtin_entry("VAL_TYPECHECK_IF_CONDITION", "zh-CN", "if 条件必须是 bool，实际 \{0\}"),
        valkyrie_builtin_entry("VAL_TYPECHECK_IF_CONDITION", "en-US", "If condition must be bool, found \{0\}."),
        valkyrie_builtin_entry("VAL_TYPECHECK_IF_CONDITION", "ja-JP", "if 条件は bool である必要があります：\{0\}"),
        valkyrie_builtin_entry("VAL_TYPECHECK_WHILE_CONDITION", "zh-CN", "while 条件必须是 bool，实际 \{0\}"),
        valkyrie_builtin_entry("VAL_TYPECHECK_WHILE_CONDITION", "en-US", "While condition must be bool, found \{0\}."),
        valkyrie_builtin_entry("VAL_TYPECHECK_WHILE_CONDITION", "ja-JP", "while 条件は bool である必要があります：\{0\}"),
        valkyrie_builtin_entry("VAL_TYPECHECK_UNDEFINED_LOCAL", "zh-CN", "未定义的局部变量：\{0\}"),
        valkyrie_builtin_entry("VAL_TYPECHECK_UNDEFINED_LOCAL", "en-US", "Undefined local variable: \{0\}."),
        valkyrie_builtin_entry("VAL_TYPECHECK_UNDEFINED_LOCAL", "ja-JP", "未定義のローカル変数：\{0\}"),
        valkyrie_builtin_entry("VAL_TYPECHECK_UNDEFINED", "zh-CN", "未定义的标识符：\{0\}"),
        valkyrie_builtin_entry("VAL_TYPECHECK_UNDEFINED", "en-US", "Undefined identifier: \{0\}."),
        valkyrie_builtin_entry("VAL_TYPECHECK_UNDEFINED", "ja-JP", "未定義の識別子：\{0\}"),
        valkyrie_builtin_entry("VAL_TYPECHECK_IMMUTABLE", "zh-CN", "不可变绑定不能赋值：\{0\}"),
        valkyrie_builtin_entry("VAL_TYPECHECK_IMMUTABLE", "en-US", "Cannot assign to immutable binding: \{0\}."),
        valkyrie_builtin_entry("VAL_TYPECHECK_IMMUTABLE", "ja-JP", "不変バインディングには代入できません：\{0\}"),
        valkyrie_builtin_entry("VAL_TYPECHECK_BREAK", "zh-CN", "break 位于循环之外"),
        valkyrie_builtin_entry("VAL_TYPECHECK_BREAK", "en-US", "break is only allowed inside a loop."),
        valkyrie_builtin_entry("VAL_TYPECHECK_BREAK", "ja-JP", "break はループ内でのみ使用できます。"),
        valkyrie_builtin_entry("VAL_TYPECHECK_CONTINUE", "zh-CN", "continue 位于循环之外"),
        valkyrie_builtin_entry("VAL_TYPECHECK_CONTINUE", "en-US", "continue is only allowed inside a loop."),
        valkyrie_builtin_entry("VAL_TYPECHECK_CONTINUE", "ja-JP", "continue はループ内でのみ使用できます。"),
        valkyrie_builtin_entry("VAL_TYPECHECK_STATEMENT", "zh-CN", "未知语句"),
        valkyrie_builtin_entry("VAL_TYPECHECK_STATEMENT", "en-US", "Unknown statement."),
        valkyrie_builtin_entry("VAL_TYPECHECK_STATEMENT", "ja-JP", "未知の文です。"),
        valkyrie_builtin_entry("VAL_TYPECHECK_EXPR", "zh-CN", "未知表达式"),
        valkyrie_builtin_entry("VAL_TYPECHECK_EXPR", "en-US", "Unknown expression."),
        valkyrie_builtin_entry("VAL_TYPECHECK_EXPR", "ja-JP", "未知の式です。"),
        valkyrie_builtin_entry("VAL_TYPECHECK_INDEX_NOT_INTEGER", "zh-CN", "索引必须是整数，实际 \{0\}"),
        valkyrie_builtin_entry("VAL_TYPECHECK_INDEX_NOT_INTEGER", "en-US", "Index must be an integer, found \{0\}."),
        valkyrie_builtin_entry("VAL_TYPECHECK_INDEX_NOT_INTEGER", "ja-JP", "インデックスは整数である必要があります：\{0\}"),
        valkyrie_builtin_entry("VAL_TYPECHECK_INDEX_NOT_INDEXABLE", "zh-CN", "类型不可索引：\{0\}"),
        valkyrie_builtin_entry("VAL_TYPECHECK_INDEX_NOT_INDEXABLE", "en-US", "Type is not indexable: \{0\}."),
        valkyrie_builtin_entry("VAL_TYPECHECK_INDEX_NOT_INDEXABLE", "ja-JP", "型はインデックス可能ではありません：\{0\}"),
        valkyrie_builtin_entry("VAL_TYPECHECK_FLAGS_MEMBER", "zh-CN", "flags 类型 \{0\} 不存在成员 \{1\}"),
        valkyrie_builtin_entry("VAL_TYPECHECK_FLAGS_MEMBER", "en-US", "Flags type \{0\} has no member \{1\}."),
        valkyrie_builtin_entry("VAL_TYPECHECK_FLAGS_MEMBER", "ja-JP", "flags 型 \{0\} にメンバー \{1\} はありません"),
        valkyrie_builtin_entry("VAL_TYPECHECK_ENUM_VARIANT", "zh-CN", "枚举 \{0\} 不存在变体 \{1\}"),
        valkyrie_builtin_entry("VAL_TYPECHECK_ENUM_VARIANT", "en-US", "Enum \{0\} has no variant \{1\}."),
        valkyrie_builtin_entry("VAL_TYPECHECK_ENUM_VARIANT", "ja-JP", "列挙型 \{0\} に変異体 \{1\} はありません"),
        valkyrie_builtin_entry("VAL_TYPECHECK_UNARY_NEGATE", "zh-CN", "负号需要数值操作数，实际 \{0\}"),
        valkyrie_builtin_entry("VAL_TYPECHECK_UNARY_NEGATE", "en-US", "Negation requires a numeric operand, found \{0\}."),
        valkyrie_builtin_entry("VAL_TYPECHECK_UNARY_NEGATE", "ja-JP", "符号反転には数値オペランドが必要です：\{0\}"),
        valkyrie_builtin_entry("VAL_TYPECHECK_UNARY_LOGICAL_NOT", "zh-CN", "逻辑非需要 bool，实际 \{0\}"),
        valkyrie_builtin_entry("VAL_TYPECHECK_UNARY_LOGICAL_NOT", "en-US", "Logical not requires bool, found \{0\}."),
        valkyrie_builtin_entry("VAL_TYPECHECK_UNARY_LOGICAL_NOT", "ja-JP", "論理否定には bool が必要です：\{0\}"),
        valkyrie_builtin_entry("VAL_TYPECHECK_FIELD_MISSING", "zh-CN", "类型 \{0\} 上不存在字段 \{1\}"),
        valkyrie_builtin_entry("VAL_TYPECHECK_FIELD_MISSING", "en-US", "Type \{0\} has no field \{1\}."),
        valkyrie_builtin_entry("VAL_TYPECHECK_FIELD_MISSING", "ja-JP", "型 \{0\} にフィールド \{1\} はありません"),
        valkyrie_builtin_entry("VAL_TYPECHECK_MISSING", "zh-CN", "缺少表达式"),
        valkyrie_builtin_entry("VAL_TYPECHECK_MISSING", "en-US", "Missing expression."),
        valkyrie_builtin_entry("VAL_TYPECHECK_MISSING", "ja-JP", "式がありません。"),
        valkyrie_builtin_entry("VAL_TYPECHECK_FLAGS_MATCH", "zh-CN", "flags 类型不支持按变体穷举 match：\{0\}"),
        valkyrie_builtin_entry("VAL_TYPECHECK_FLAGS_MATCH", "en-US", "Flags type does not support exhaustive variant matching: \{0\}."),
        valkyrie_builtin_entry("VAL_TYPECHECK_FLAGS_MATCH", "ja-JP", "flags 型は変異体による網羅的 match をサポートしません：\{0\}"),
        valkyrie_builtin_entry("VAL_TYPECHECK_MATCH_EMPTY", "zh-CN", "match 至少需要一个分支"),
        valkyrie_builtin_entry("VAL_TYPECHECK_MATCH_EMPTY", "en-US", "match requires at least one arm."),
        valkyrie_builtin_entry("VAL_TYPECHECK_MATCH_EMPTY", "ja-JP", "match には少なくとも 1 つの分岐が必要です。"),
        valkyrie_builtin_entry("VAL_TYPECHECK_MATCH_UNKNOWN_ARM", "zh-CN", "未知 match 分支"),
        valkyrie_builtin_entry("VAL_TYPECHECK_MATCH_UNKNOWN_ARM", "en-US", "Unknown match arm."),
        valkyrie_builtin_entry("VAL_TYPECHECK_MATCH_UNKNOWN_ARM", "ja-JP", "未知の match 分岐です。"),
        valkyrie_builtin_entry("VAL_TYPECHECK_MATCH_ELSE_NOT_LAST", "zh-CN", "match 的 else 分支必须位于最后"),
        valkyrie_builtin_entry("VAL_TYPECHECK_MATCH_ELSE_NOT_LAST", "en-US", "The else arm of a match must be last."),
        valkyrie_builtin_entry("VAL_TYPECHECK_MATCH_ELSE_NOT_LAST", "ja-JP", "match の else 分岐は最後に配置する必要があります。"),
        valkyrie_builtin_entry("VAL_TYPECHECK_MATCH_UNKNOWN_PATTERN", "zh-CN", "未知 match 模式"),
        valkyrie_builtin_entry("VAL_TYPECHECK_MATCH_UNKNOWN_PATTERN", "en-US", "Unknown match pattern."),
        valkyrie_builtin_entry("VAL_TYPECHECK_MATCH_UNKNOWN_PATTERN", "ja-JP", "未知の match パターンです。"),
        valkyrie_builtin_entry("VAL_TYPECHECK_MATCH_GUARD", "zh-CN", "match 分支守卫必须是 bool，实际 \{0\}"),
        valkyrie_builtin_entry("VAL_TYPECHECK_MATCH_GUARD", "en-US", "Match guard must be bool, found \{0\}."),
        valkyrie_builtin_entry("VAL_TYPECHECK_MATCH_GUARD", "ja-JP", "match 分岐のガードは bool である必要があります：\{0\}"),
        valkyrie_builtin_entry("VAL_TYPECHECK_MATCH_ARMS", "zh-CN", "match 分支类型不一致：\{0\} 与 \{1\}"),
        valkyrie_builtin_entry("VAL_TYPECHECK_MATCH_ARMS", "en-US", "Match arm type mismatch: \{0\} and \{1\}."),
        valkyrie_builtin_entry("VAL_TYPECHECK_MATCH_ARMS", "ja-JP", "match 分岐の型が一致しません：\{0\} と \{1\}"),
        valkyrie_builtin_entry("VAL_TYPECHECK_MATCH_NON_EXHAUSTIVE", "zh-CN", "match 未覆盖变体：\{0\}"),
        valkyrie_builtin_entry("VAL_TYPECHECK_MATCH_NON_EXHAUSTIVE", "en-US", "Match does not cover variant \{0\}."),
        valkyrie_builtin_entry("VAL_TYPECHECK_MATCH_NON_EXHAUSTIVE", "ja-JP", "match が変異体 \{0\} を網羅していません。"),
        valkyrie_builtin_entry("VAL_TYPECHECK_PATTERN_LITERAL", "zh-CN", "字面量模式类型不匹配：\{0\} 与 \{1\}"),
        valkyrie_builtin_entry("VAL_TYPECHECK_PATTERN_LITERAL", "en-US", "Literal pattern type mismatch: \{0\} and \{1\}."),
        valkyrie_builtin_entry("VAL_TYPECHECK_PATTERN_LITERAL", "ja-JP", "リテラルパターンの型が一致しません：\{0\} と \{1\}"),
        valkyrie_builtin_entry("VAL_TYPECHECK_PATTERN_VARIANT_BINDING", "zh-CN", "枚举变体不接受绑定：\{0\}"),
        valkyrie_builtin_entry("VAL_TYPECHECK_PATTERN_VARIANT_BINDING", "en-US", "Enum variant pattern does not accept bindings: \{0\}."),
        valkyrie_builtin_entry("VAL_TYPECHECK_PATTERN_VARIANT_BINDING", "ja-JP", "列挙型変異体パターンはバインディングを受け付けません：\{0\}"),
        valkyrie_builtin_entry("VAL_TYPECHECK_PATTERN_UNKNOWN_VARIANT", "zh-CN", "类型 \{0\} 不存在变体 \{1\}"),
        valkyrie_builtin_entry("VAL_TYPECHECK_PATTERN_UNKNOWN_VARIANT", "en-US", "Type \{0\} has no variant \{1\}."),
        valkyrie_builtin_entry("VAL_TYPECHECK_PATTERN_UNKNOWN_VARIANT", "ja-JP", "型 \{0\} に変異体 \{1\} はありません"),
        valkyrie_builtin_entry("VAL_TYPECHECK_PATTERN", "zh-CN", "模式绑定布局无效：\{0\}"),
        valkyrie_builtin_entry("VAL_TYPECHECK_PATTERN", "en-US", "Invalid pattern binding layout: \{0\}."),
        valkyrie_builtin_entry("VAL_TYPECHECK_PATTERN", "ja-JP", "パターンバインディングのレイアウトが無効です：\{0\}"),
        valkyrie_builtin_entry("VAL_TYPECHECK_IF_EXPR_CONDITION", "zh-CN", "if 表达式条件必须是 bool，实际 \{0\}"),
        valkyrie_builtin_entry("VAL_TYPECHECK_IF_EXPR_CONDITION", "en-US", "If expression condition must be bool, found \{0\}."),
        valkyrie_builtin_entry("VAL_TYPECHECK_IF_EXPR_CONDITION", "ja-JP", "if 式の条件は bool である必要があります：\{0\}"),
        valkyrie_builtin_entry("VAL_TYPECHECK_IF_EXPR_MISSING_ELSE", "zh-CN", "if 表达式缺少 else 分支"),
        valkyrie_builtin_entry("VAL_TYPECHECK_IF_EXPR_MISSING_ELSE", "en-US", "If expression requires an else branch."),
        valkyrie_builtin_entry("VAL_TYPECHECK_IF_EXPR_MISSING_ELSE", "ja-JP", "if 式には else 分岐が必要です。"),
        valkyrie_builtin_entry("VAL_TYPECHECK_IF_EXPR_BRANCH_MISMATCH", "zh-CN", "if 分支类型不一致：\{0\} 与 \{1\}"),
        valkyrie_builtin_entry("VAL_TYPECHECK_IF_EXPR_BRANCH_MISMATCH", "en-US", "If branch type mismatch: \{0\} and \{1\}."),
        valkyrie_builtin_entry("VAL_TYPECHECK_IF_EXPR_BRANCH_MISMATCH", "ja-JP", "if 分岐の型が一致しません：\{0\} と \{1\}"),
        valkyrie_builtin_entry("VAL_BIND_DUPLICATE_FUNCTION", "zh-CN", "重复的函数声明：\{0\}"),
        valkyrie_builtin_entry("VAL_BIND_DUPLICATE_FUNCTION", "en-US", "Duplicate function declaration: \{0\}."),
        valkyrie_builtin_entry("VAL_BIND_DUPLICATE_FUNCTION", "ja-JP", "重複した関数宣言：\{0\}"),
        valkyrie_builtin_entry("VAL_BIND_MISSING_DEPENDENCY", "zh-CN", "未找到依赖包或命名空间：\{0\}"),
        valkyrie_builtin_entry("VAL_BIND_MISSING_DEPENDENCY", "en-US", "Missing dependency package or namespace: \{0\}."),
        valkyrie_builtin_entry("VAL_BIND_MISSING_DEPENDENCY", "ja-JP", "依存パッケージまたは名前空間が見つかりません：\{0\}"),
        valkyrie_builtin_entry("VAL_TYPECHECK_UNKNOWN_FIELD_TYPE", "zh-CN", "未知字段类型：\{0\}"),
        valkyrie_builtin_entry("VAL_TYPECHECK_UNKNOWN_FIELD_TYPE", "en-US", "Unknown field type: \{0\}."),
        valkyrie_builtin_entry("VAL_TYPECHECK_UNKNOWN_FIELD_TYPE", "ja-JP", "未知のフィールド型：\{0\}"),
        valkyrie_builtin_entry("VAL_TYPECHECK_UNKNOWN_PARAM_TYPE", "zh-CN", "未知参数类型：\{0\}"),
        valkyrie_builtin_entry("VAL_TYPECHECK_UNKNOWN_PARAM_TYPE", "en-US", "Unknown parameter type: \{0\}."),
        valkyrie_builtin_entry("VAL_TYPECHECK_UNKNOWN_PARAM_TYPE", "ja-JP", "未知の引数型：\{0\}"),
        valkyrie_builtin_entry("VAL_TYPECHECK_UNKNOWN_RETURN_TYPE", "zh-CN", "未知返回类型：\{0\}"),
        valkyrie_builtin_entry("VAL_TYPECHECK_UNKNOWN_RETURN_TYPE", "en-US", "Unknown return type: \{0\}."),
        valkyrie_builtin_entry("VAL_TYPECHECK_UNKNOWN_RETURN_TYPE", "ja-JP", "未知の戻り値型：\{0\}"),
        valkyrie_builtin_entry("VAL_TYPECHECK_ENUM_DUPLICATE", "zh-CN", "枚举 \{0\} 存在重复变体：\{1\}"),
        valkyrie_builtin_entry("VAL_TYPECHECK_ENUM_DUPLICATE", "en-US", "Enum \{0\} has duplicate variant \{1\}."),
        valkyrie_builtin_entry("VAL_TYPECHECK_ENUM_DUPLICATE", "ja-JP", "列挙型 \{0\} に重複した変異体 \{1\} があります"),
        valkyrie_builtin_entry("VAL_TYPECHECK_CONSTRUCTOR_ATTR", "zh-CN", "[constructor] 只能标注具名字段变体：\{0\}"),
        valkyrie_builtin_entry("VAL_TYPECHECK_CONSTRUCTOR_ATTR", "en-US", "[constructor] may only annotate named-field variants: \{0\}."),
        valkyrie_builtin_entry("VAL_TYPECHECK_CONSTRUCTOR_ATTR", "ja-JP", "[constructor] は名前付きフィールドの変異体にのみ付けられます：\{0\}"),
        valkyrie_builtin_entry("VAL_TYPECHECK_FLAGS_DUPLICATE", "zh-CN", "flags \{0\} 存在重复成员：\{1\}"),
        valkyrie_builtin_entry("VAL_TYPECHECK_FLAGS_DUPLICATE", "en-US", "Flags \{0\} has duplicate member \{1\}."),
        valkyrie_builtin_entry("VAL_TYPECHECK_FLAGS_DUPLICATE", "ja-JP", "flags \{0\} に重複したメンバー \{1\} があります"),
        valkyrie_builtin_entry("VAL_TYPECHECK_FLAGS_VALUE_MISSING", "zh-CN", "flags 成员需要显式位值：\{0\}.\{1\}"),
        valkyrie_builtin_entry("VAL_TYPECHECK_FLAGS_VALUE_MISSING", "en-US", "Flags member requires an explicit bit value: \{0\}.\{1\}"),
        valkyrie_builtin_entry("VAL_TYPECHECK_FLAGS_VALUE_MISSING", "ja-JP", "flags メンバーには明示的なビット値が必要です：\{0\}.\{1\}"),
        valkyrie_builtin_entry("VAL_TYPECHECK_FLAGS_VALUE_INVALID", "zh-CN", "flags 位值无效：\{0\}.\{1\}"),
        valkyrie_builtin_entry("VAL_TYPECHECK_FLAGS_VALUE_INVALID", "en-US", "Invalid flags bit value: \{0\}.\{1\}."),
        valkyrie_builtin_entry("VAL_TYPECHECK_FLAGS_VALUE_INVALID", "ja-JP", "flags のビット値が無効です：\{0\}.\{1\}"),
        valkyrie_builtin_entry("VAL_TYPECHECK_FLAGS_DUPLICATE_BIT", "zh-CN", "flags 单比特位值重复：\{0\}.\{1\}"),
        valkyrie_builtin_entry("VAL_TYPECHECK_FLAGS_DUPLICATE_BIT", "en-US", "Duplicate single-bit flags value: \{0\}.\{1\}."),
        valkyrie_builtin_entry("VAL_TYPECHECK_FLAGS_DUPLICATE_BIT", "ja-JP", "flags の単一ビット値が重複しています：\{0\}.\{1\}"),
        valkyrie_builtin_entry("VAL_TYPECHECK_MISSING_PARAM_TYPE", "zh-CN", "参数缺少类型标注：\{0\}"),
        valkyrie_builtin_entry("VAL_TYPECHECK_MISSING_PARAM_TYPE", "en-US", "Parameter is missing a type annotation: \{0\}."),
        valkyrie_builtin_entry("VAL_TYPECHECK_MISSING_PARAM_TYPE", "ja-JP", "引数に型注釈がありません：\{0\}"),
        valkyrie_builtin_entry("VAL_TYPECHECK_MISSING_RETURN", "zh-CN", "非 unit 函数缺少 return：\{0\}"),
        valkyrie_builtin_entry("VAL_TYPECHECK_MISSING_RETURN", "en-US", "Non-unit function is missing a return: \{0\}."),
        valkyrie_builtin_entry("VAL_TYPECHECK_MISSING_RETURN", "ja-JP", "unit 以外の関数に return がありません：\{0\}"),
        valkyrie_builtin_entry("VAL_TYPECHECK_BLOCK", "zh-CN", "未知代码块"),
        valkyrie_builtin_entry("VAL_TYPECHECK_BLOCK", "en-US", "Unknown block."),
        valkyrie_builtin_entry("VAL_TYPECHECK_BLOCK", "ja-JP", "未知のブロックです。"),
        valkyrie_builtin_entry("VAL_TYPECHECK_BINARY_LOGICAL", "zh-CN", "逻辑运算需要 bool 操作数，实际 \{0\} 与 \{1\}"),
        valkyrie_builtin_entry("VAL_TYPECHECK_BINARY_LOGICAL", "en-US", "Logical operator requires bool operands, found \{0\} and \{1\}."),
        valkyrie_builtin_entry("VAL_TYPECHECK_BINARY_LOGICAL", "ja-JP", "論理演算には bool オペランドが必要です：\{0\} と \{1\}"),
        valkyrie_builtin_entry("VAL_TYPECHECK_BINARY_FLAGS_EQ", "zh-CN", "flags 只支持相等比较：\{0\}"),
        valkyrie_builtin_entry("VAL_TYPECHECK_BINARY_FLAGS_EQ", "en-US", "Flags only support equality comparison: \{0\}."),
        valkyrie_builtin_entry("VAL_TYPECHECK_BINARY_FLAGS_EQ", "ja-JP", "flags は等値比較のみサポートします：\{0\}"),
        valkyrie_builtin_entry("VAL_TYPECHECK_BINARY_COMPARE", "zh-CN", "比较运算类型不匹配：\{0\} 与 \{1\}"),
        valkyrie_builtin_entry("VAL_TYPECHECK_BINARY_COMPARE", "en-US", "Comparison operand type mismatch: \{0\} and \{1\}."),
        valkyrie_builtin_entry("VAL_TYPECHECK_BINARY_COMPARE", "ja-JP", "比較演算の型が一致しません：\{0\} と \{1\}"),
        valkyrie_builtin_entry("VAL_TYPECHECK_BINARY_CONCAT", "zh-CN", "拼接运算需要相同文本或数组类型，实际 \{0\} 与 \{1\}"),
        valkyrie_builtin_entry("VAL_TYPECHECK_BINARY_CONCAT", "en-US", "Concatenation requires matching text or array types, found \{0\} and \{1\}."),
        valkyrie_builtin_entry("VAL_TYPECHECK_BINARY_CONCAT", "ja-JP", "連結演算には一致するテキスト型または配列型が必要です：\{0\} と \{1\}"),
        valkyrie_builtin_entry("VAL_TYPECHECK_BINARY_OPERANDS", "zh-CN", "二元运算类型不匹配：\{0\} \{1\} \{2\}"),
        valkyrie_builtin_entry("VAL_TYPECHECK_BINARY_OPERANDS", "en-US", "Binary operand type mismatch: \{0\} \{1\} \{2\}."),
        valkyrie_builtin_entry("VAL_TYPECHECK_BINARY_OPERANDS", "ja-JP", "二項演算の型が一致しません：\{0\} \{1\} \{2\}"),
        valkyrie_builtin_entry("VAL_TYPECHECK_AMBIGUOUS_OPERATOR", "zh-CN", "自定义运算符存在歧义：\{0\} on \{1\}"),
        valkyrie_builtin_entry("VAL_TYPECHECK_AMBIGUOUS_OPERATOR", "en-US", "Ambiguous custom operator: \{0\} on \{1\}."),
        valkyrie_builtin_entry("VAL_TYPECHECK_AMBIGUOUS_OPERATOR", "ja-JP", "カスタム演算子が曖昧です：\{0\} on \{1\}"),
        valkyrie_builtin_entry("VAL_TYPECHECK_ARRAY_LITERAL", "zh-CN", "数组元素类型不一致：\{0\} 与 \{1\}"),
        valkyrie_builtin_entry("VAL_TYPECHECK_ARRAY_LITERAL", "en-US", "Array element type mismatch: \{0\} and \{1\}."),
        valkyrie_builtin_entry("VAL_TYPECHECK_ARRAY_LITERAL", "ja-JP", "配列要素の型が一致しません：\{0\} と \{1\}"),
        valkyrie_builtin_entry("VAL_TYPECHECK_VARIANT_FIELD_COUNT", "zh-CN", "变体构造字段数量不匹配：\{0\}"),
        valkyrie_builtin_entry("VAL_TYPECHECK_VARIANT_FIELD_COUNT", "en-US", "Variant construction field count mismatch: \{0\}."),
        valkyrie_builtin_entry("VAL_TYPECHECK_VARIANT_FIELD_COUNT", "ja-JP", "変異体構築のフィールド数が一致しません：\{0\}"),
        valkyrie_builtin_entry("VAL_TYPECHECK_VARIANT_MISSING_FIELD", "zh-CN", "变体 \{0\} 缺少字段 \{1\}"),
        valkyrie_builtin_entry("VAL_TYPECHECK_VARIANT_MISSING_FIELD", "en-US", "Variant \{0\} is missing field \{1\}."),
        valkyrie_builtin_entry("VAL_TYPECHECK_VARIANT_MISSING_FIELD", "ja-JP", "変異体 \{0\} にフィールド \{1\} がありません"),
        valkyrie_builtin_entry("VAL_TYPECHECK_VARIANT_UNKNOWN_FIELD", "zh-CN", "变体 \{0\} 不存在字段 \{1\}"),
        valkyrie_builtin_entry("VAL_TYPECHECK_VARIANT_UNKNOWN_FIELD", "en-US", "Variant \{0\} has no field \{1\}."),
        valkyrie_builtin_entry("VAL_TYPECHECK_VARIANT_UNKNOWN_FIELD", "ja-JP", "変異体 \{0\} にフィールド \{1\} はありません"),
        valkyrie_builtin_entry("VAL_TYPECHECK_VARIANT_FIELD_TYPE", "zh-CN", "变体字段类型不匹配：\{0\} 期望 \{1\}，实际 \{2\}"),
        valkyrie_builtin_entry("VAL_TYPECHECK_VARIANT_FIELD_TYPE", "en-US", "Variant field type mismatch: \{0\} expected \{1\}, found \{2\}."),
        valkyrie_builtin_entry("VAL_TYPECHECK_VARIANT_FIELD_TYPE", "ja-JP", "変異体フィールドの型が一致しません：\{0\} は \{1\} を期待、実際は \{2\}"),
        valkyrie_builtin_entry("VAL_TYPECHECK_VARIANT_GENERIC_CONFLICT", "zh-CN", "变体构造泛型参数与期望类型冲突：\{0\}"),
        valkyrie_builtin_entry("VAL_TYPECHECK_VARIANT_GENERIC_CONFLICT", "en-US", "Variant generic arguments conflict with expected type: \{0\}."),
        valkyrie_builtin_entry("VAL_TYPECHECK_VARIANT_GENERIC_CONFLICT", "ja-JP", "変異体構築のジェネリック引数が期待型と競合します：\{0\}"),
        valkyrie_builtin_entry("VAL_TYPECHECK_VARIANT_GENERIC_INFER", "zh-CN", "无法推断变体构造的泛型参数：\{0\}"),
        valkyrie_builtin_entry("VAL_TYPECHECK_VARIANT_GENERIC_INFER", "en-US", "Cannot infer generic arguments for variant construction: \{0\}."),
        valkyrie_builtin_entry("VAL_TYPECHECK_VARIANT_GENERIC_INFER", "ja-JP", "変異体構築のジェネリック引数を推論できません：\{0\}"),
        valkyrie_builtin_entry("VAL_TYPECHECK_UNKNOWN_STRUCTURE_TYPE", "zh-CN", "未知结构类型：\{0\}"),
        valkyrie_builtin_entry("VAL_TYPECHECK_UNKNOWN_STRUCTURE_TYPE", "en-US", "Unknown struct type: \{0\}."),
        valkyrie_builtin_entry("VAL_TYPECHECK_UNKNOWN_STRUCTURE_TYPE", "ja-JP", "未知の構造体型：\{0\}"),
        valkyrie_builtin_entry("VAL_TYPECHECK_STRUCT_FIELD_TYPE", "zh-CN", "结构字段类型不匹配：\{0\} 期望 \{1\}，实际 \{2\}"),
        valkyrie_builtin_entry("VAL_TYPECHECK_STRUCT_FIELD_TYPE", "en-US", "Struct field type mismatch: \{0\} expected \{1\}, found \{2\}."),
        valkyrie_builtin_entry("VAL_TYPECHECK_STRUCT_FIELD_TYPE", "ja-JP", "構造体フィールドの型が一致しません：\{0\} は \{1\} を期待、実際は \{2\}"),
        valkyrie_builtin_entry("VAL_TYPECHECK_AMBIGUOUS_INDEX", "zh-CN", "索引运算存在歧义：\{0\}"),
        valkyrie_builtin_entry("VAL_TYPECHECK_AMBIGUOUS_INDEX", "en-US", "Ambiguous index operation: \{0\}."),
        valkyrie_builtin_entry("VAL_TYPECHECK_AMBIGUOUS_INDEX", "ja-JP", "インデックス演算が曖昧です：\{0\}"),
        valkyrie_builtin_entry("VAL_TYPECHECK_AMBIGUOUS_INDEX_WRITE", "zh-CN", "索引写入存在歧义：\{0\}"),
        valkyrie_builtin_entry("VAL_TYPECHECK_AMBIGUOUS_INDEX_WRITE", "en-US", "Ambiguous index write: \{0\}."),
        valkyrie_builtin_entry("VAL_TYPECHECK_AMBIGUOUS_INDEX_WRITE", "ja-JP", "インデックス書き込みが曖昧です：\{0\}"),
        valkyrie_builtin_entry("VAL_TYPECHECK_FLAGS_MEMBER_TEST_DOMAIN", "zh-CN", "flags 成员测试跨域：\{0\} 与 \{1\}"),
        valkyrie_builtin_entry("VAL_TYPECHECK_FLAGS_MEMBER_TEST_DOMAIN", "en-US", "Flags member test crosses domains: \{0\} and \{1\}."),
        valkyrie_builtin_entry("VAL_TYPECHECK_FLAGS_MEMBER_TEST_DOMAIN", "ja-JP", "flags メンバーテストがドメインを跨いでいます：\{0\} と \{1\}"),
        valkyrie_builtin_entry("VAL_TYPECHECK_FLAGS_COMBINE_DOMAIN", "zh-CN", "flags 组合跨域：\{0\} 与 \{1\}"),
        valkyrie_builtin_entry("VAL_TYPECHECK_FLAGS_COMBINE_DOMAIN", "en-US", "Flags combination crosses domains: \{0\} and \{1\}."),
        valkyrie_builtin_entry("VAL_TYPECHECK_FLAGS_COMBINE_DOMAIN", "ja-JP", "flags の組み合わせがドメインを跨いでいます：\{0\} と \{1\}"),
        valkyrie_builtin_entry("VAL_TYPECHECK_UNRESOLVED_METHOD", "zh-CN", "未解析的方法调用：\{0\}.\{1\}"),
        valkyrie_builtin_entry("VAL_TYPECHECK_UNRESOLVED_METHOD", "en-US", "Unresolved method call: \{0\}.\{1\}."),
        valkyrie_builtin_entry("VAL_TYPECHECK_UNRESOLVED_METHOD", "ja-JP", "未解決のメソッド呼び出し：\{0\}.\{1\}"),
        valkyrie_builtin_entry("VAL_TYPECHECK_AMBIGUOUS_METHOD", "zh-CN", "方法调用存在歧义：\{0\}.\{1\}"),
        valkyrie_builtin_entry("VAL_TYPECHECK_AMBIGUOUS_METHOD", "en-US", "Ambiguous method call: \{0\}.\{1\}."),
        valkyrie_builtin_entry("VAL_TYPECHECK_AMBIGUOUS_METHOD", "ja-JP", "メソッド呼び出しが曖昧です：\{0\}.\{1\}"),
        valkyrie_builtin_entry("VAL_TYPECHECK_METHOD_CALL_ARGS", "zh-CN", "方法调用参数不匹配：\{0\}.\{1\}"),
        valkyrie_builtin_entry("VAL_TYPECHECK_METHOD_CALL_ARGS", "en-US", "Method call argument mismatch: \{0\}.\{1\}."),
        valkyrie_builtin_entry("VAL_TYPECHECK_METHOD_CALL_ARGS", "ja-JP", "メソッド呼び出しの引数が一致しません：\{0\}.\{1\}"),
        valkyrie_builtin_entry("VAL_TYPECHECK_FLAGS_BITS_SOURCE", "zh-CN", "flags 位值来源必须是整数：\{0\}"),
        valkyrie_builtin_entry("VAL_TYPECHECK_FLAGS_BITS_SOURCE", "en-US", "Flags bit value source must be an integer: \{0\}."),
        valkyrie_builtin_entry("VAL_TYPECHECK_FLAGS_BITS_SOURCE", "ja-JP", "flags のビット値のソースは整数である必要があります：\{0\}"),
        valkyrie_builtin_entry("VAL_TYPECHECK_FLAGS_BITS_OUT_OF_RANGE", "zh-CN", "flags 位值包含未声明位：\{0\} 位值 \{1\}"),
        valkyrie_builtin_entry("VAL_TYPECHECK_FLAGS_BITS_OUT_OF_RANGE", "en-US", "Flags bit value contains undeclared bits: \{0\} value \{1\}."),
        valkyrie_builtin_entry("VAL_TYPECHECK_FLAGS_BITS_OUT_OF_RANGE", "ja-JP", "flags のビット値に未宣言のビットが含まれています：\{0\} ビット値 \{1\}"),
        valkyrie_builtin_entry("VAL_TYPECHECK_AMBIGUOUS_ASSOCIATED_CALL", "zh-CN", "关联调用存在歧义：\{0\}.\{1\}"),
        valkyrie_builtin_entry("VAL_TYPECHECK_AMBIGUOUS_ASSOCIATED_CALL", "en-US", "Ambiguous associated call: \{0\}.\{1\}."),
        valkyrie_builtin_entry("VAL_TYPECHECK_AMBIGUOUS_ASSOCIATED_CALL", "ja-JP", "関連呼び出しが曖昧です：\{0\}.\{1\}"),
        valkyrie_builtin_entry("VAL_TYPECHECK_ASSOCIATED_CALL_ARGS", "zh-CN", "关联调用参数不匹配：\{0\}.\{1\}"),
        valkyrie_builtin_entry("VAL_TYPECHECK_ASSOCIATED_CALL_ARGS", "en-US", "Associated call argument mismatch: \{0\}.\{1\}."),
        valkyrie_builtin_entry("VAL_TYPECHECK_ASSOCIATED_CALL_ARGS", "ja-JP", "関連呼び出しの引数が一致しません：\{0\}.\{1\}"),
        valkyrie_builtin_entry("VAL_TYPECHECK_FUNCTION_VALUE_CALL_ARITY", "zh-CN", "函数值调用参数数量不匹配：\{0\}"),
        valkyrie_builtin_entry("VAL_TYPECHECK_FUNCTION_VALUE_CALL_ARITY", "en-US", "Function value call argument count mismatch: \{0\}."),
        valkyrie_builtin_entry("VAL_TYPECHECK_FUNCTION_VALUE_CALL_ARITY", "ja-JP", "関数値呼び出しの引数数が一致しません：\{0\}"),
        valkyrie_builtin_entry("VAL_TYPECHECK_FUNCTION_VALUE_CALL_ARGS", "zh-CN", "函数值调用参数不匹配：\{0\}"),
        valkyrie_builtin_entry("VAL_TYPECHECK_FUNCTION_VALUE_CALL_ARGS", "en-US", "Function value call argument mismatch: \{0\}."),
        valkyrie_builtin_entry("VAL_TYPECHECK_FUNCTION_VALUE_CALL_ARGS", "ja-JP", "関数値呼び出しの引数が一致しません：\{0\}"),
        valkyrie_builtin_entry("VAL_TYPECHECK_CALL_TARGET_INVALID", "zh-CN", "调用目标必须是函数名或限定路径"),
        valkyrie_builtin_entry("VAL_TYPECHECK_CALL_TARGET_INVALID", "en-US", "Call target must be a function name or qualified path."),
        valkyrie_builtin_entry("VAL_TYPECHECK_CALL_TARGET_INVALID", "ja-JP", "呼び出し対象は関数名または修飾パスである必要があります。"),
        valkyrie_builtin_entry("VAL_TYPECHECK_UNRESOLVED_CALL", "zh-CN", "未解析的调用：\{0\}"),
        valkyrie_builtin_entry("VAL_TYPECHECK_UNRESOLVED_CALL", "en-US", "Unresolved call: \{0\}."),
        valkyrie_builtin_entry("VAL_TYPECHECK_UNRESOLVED_CALL", "ja-JP", "未解決の呼び出し：\{0\}"),
        valkyrie_builtin_entry("VAL_TYPECHECK_AMBIGUOUS_CALL", "zh-CN", "重载调用存在歧义：\{0\}"),
        valkyrie_builtin_entry("VAL_TYPECHECK_AMBIGUOUS_CALL", "en-US", "Ambiguous overloaded call: \{0\}."),
        valkyrie_builtin_entry("VAL_TYPECHECK_AMBIGUOUS_CALL", "ja-JP", "オーバーロード呼び出しが曖昧です：\{0\}"),
        valkyrie_builtin_entry("VAL_TYPECHECK_CALL_ARGS", "zh-CN", "调用参数不匹配：\{0\}"),
        valkyrie_builtin_entry("VAL_TYPECHECK_CALL_ARGS", "en-US", "Call argument mismatch: \{0\}."),
        valkyrie_builtin_entry("VAL_TYPECHECK_CALL_ARGS", "ja-JP", "呼び出しの引数が一致しません：\{0\}"),
        valkyrie_builtin_entry("VAL_TYPECHECK_AMBIGUOUS_VARIANT_CONSTRUCTION", "zh-CN", "变体构造存在歧义：\{0\}"),
        valkyrie_builtin_entry("VAL_TYPECHECK_AMBIGUOUS_VARIANT_CONSTRUCTION", "en-US", "Ambiguous variant construction: \{0\}."),
        valkyrie_builtin_entry("VAL_TYPECHECK_AMBIGUOUS_VARIANT_CONSTRUCTION", "ja-JP", "変異体構築が曖昧です：\{0\}"),
        valkyrie_builtin_entry("VAL_TYPECHECK_VARIANT_CONSTRUCTION_ARITY", "zh-CN", "变体构造参数数量不匹配：\{0\}"),
        valkyrie_builtin_entry("VAL_TYPECHECK_VARIANT_CONSTRUCTION_ARITY", "en-US", "Variant construction argument count mismatch: \{0\}."),
        valkyrie_builtin_entry("VAL_TYPECHECK_VARIANT_CONSTRUCTION_ARITY", "ja-JP", "変異体構築の引数数が一致しません：\{0\}"),
        valkyrie_builtin_entry("VAL_TYPECHECK_VARIANT_CONSTRUCTION_ARGS", "zh-CN", "变体构造参数类型不匹配：\{0\}"),
        valkyrie_builtin_entry("VAL_TYPECHECK_VARIANT_CONSTRUCTION_ARGS", "en-US", "Variant construction argument mismatch: \{0\}."),
        valkyrie_builtin_entry("VAL_TYPECHECK_VARIANT_CONSTRUCTION_ARGS", "ja-JP", "変異体構築の引数が一致しません：\{0\}"),
        valkyrie_builtin_entry("VAL_PARSE_NO_SOURCES", "zh-CN", "没有可编译的 Valkyrie 源文件"),
        valkyrie_builtin_entry("VAL_PARSE_NO_SOURCES", "en-US", "No Valkyrie source files to compile."),
        valkyrie_builtin_entry("VAL_PARSE_NO_SOURCES", "ja-JP", "コンパイル可能な Valkyrie ソースファイルがありません。"),
        valkyrie_builtin_entry("VAL_LOCALE_INVALID", "zh-CN", "locale 资源校验失败"),
        valkyrie_builtin_entry("VAL_LOCALE_INVALID", "en-US", "Locale resource validation failed."),
        valkyrie_builtin_entry("VAL_LOCALE_INVALID", "ja-JP", "locale リソースの検証に失敗しました。"),
        valkyrie_builtin_entry("VAL_LOCALE_KEY_CONFLICT", "zh-CN", "locale 资源键冲突：\{0\}"),
        valkyrie_builtin_entry("VAL_LOCALE_KEY_CONFLICT", "en-US", "Locale resource key conflict: \{0\}."),
        valkyrie_builtin_entry("VAL_LOCALE_KEY_CONFLICT", "ja-JP", "locale リソースキーの競合：\{0\}"),
        valkyrie_builtin_entry("VAL_LOCALE_MISSING_KEY", "zh-CN", "缺少 locale 资源：\{0\}"),
        valkyrie_builtin_entry("VAL_LOCALE_MISSING_KEY", "en-US", "Missing locale resource: \{0\}."),
        valkyrie_builtin_entry("VAL_LOCALE_MISSING_KEY", "ja-JP", "locale リソースがありません：\{0\}"),
        valkyrie_builtin_entry("VAL_LOCALE_ARGUMENT_ERROR", "zh-CN", "locale 资源参数错误：\{0\}"),
        valkyrie_builtin_entry("VAL_LOCALE_ARGUMENT_ERROR", "en-US", "Locale resource argument error: \{0\}."),
        valkyrie_builtin_entry("VAL_LOCALE_ARGUMENT_ERROR", "ja-JP", "locale リソースの引数エラー：\{0\}"),
        valkyrie_builtin_entry("VAL_TARGET_UNSUPPORTED", "zh-CN", "不支持的构建目标：\{0\}"),
        valkyrie_builtin_entry("VAL_TARGET_UNSUPPORTED", "en-US", "Unsupported build target: \{0\}."),
        valkyrie_builtin_entry("VAL_TARGET_UNSUPPORTED", "ja-JP", "サポートされていないビルドターゲット：\{0\}"),
        valkyrie_builtin_entry("VAL_EMIT_UNIMPLEMENTED", "zh-CN", "Valkyrie 编译器尚未实现该目标的机器发射与制品提交：\{0\}"),
        valkyrie_builtin_entry("VAL_EMIT_UNIMPLEMENTED", "en-US", "The Valkyrie compiler has not implemented machine emission and artifact submission for this target: \{0\}."),
        valkyrie_builtin_entry("VAL_EMIT_UNIMPLEMENTED", "ja-JP", "Valkyrie コンパイラはこのターゲットの機械コード生成と成果物提出をまだ実装していません：\{0\}"),
        valkyrie_builtin_entry("VAL_EMIT_LOWERING", "zh-CN", "Valkyrie 编译器无法降低该模块的 MIR：\{0\}"),
        valkyrie_builtin_entry("VAL_EMIT_LOWERING", "en-US", "The Valkyrie compiler cannot lower this module's MIR: \{0\}."),
        valkyrie_builtin_entry("VAL_EMIT_LOWERING", "zh-CN", "Valkyrie 编译器无法降低该模块的 MIR：\{0\}"),
        valkyrie_builtin_entry("VAL_EMIT_LOWERING", "en-US", "The Valkyrie compiler cannot lower this module's MIR: \{0\}."),
        valkyrie_builtin_entry("VAL_EMIT_LOWERING", "ja-JP", "Valkyrie コンパイラはこのモジュールの MIR を低下できません：\{0\}"),
        valkyrie_builtin_entry("VAL_EMIT_NO_ENTRY", "zh-CN", "目标 \{0\} 没有可发射的导出入口函数"),
        valkyrie_builtin_entry("VAL_EMIT_NO_ENTRY", "en-US", "Target \{0\} has no exported entry function to emit."),
        valkyrie_builtin_entry("VAL_EMIT_NO_ENTRY", "ja-JP", "ターゲット \{0\} に出力可能なエクスポート入口関数がありません。"),
        valkyrie_builtin_entry("VAL_LEX_STRING_ESCAPE", "zh-CN", "字符串转义缺少后续字符"),
        valkyrie_builtin_entry("VAL_LEX_STRING_ESCAPE", "en-US", "String escape is missing a following character."),
        valkyrie_builtin_entry("VAL_LEX_STRING_ESCAPE", "ja-JP", "文字列エスケープに後続文字がありません。"),
        valkyrie_builtin_entry("VAL_LEX_STRING_TERMINATOR", "zh-CN", "字符串缺少结束引号"),
        valkyrie_builtin_entry("VAL_LEX_STRING_TERMINATOR", "en-US", "String literal is missing a closing quote."),
        valkyrie_builtin_entry("VAL_LEX_STRING_TERMINATOR", "ja-JP", "文字列リテラルに終端引用符がありません。"),
        valkyrie_builtin_entry("VAL_LEX_TRIPLE_CHARACTER_TERMINATOR", "zh-CN", "字符字面量缺少结束三单引号"),
        valkyrie_builtin_entry("VAL_LEX_TRIPLE_CHARACTER_TERMINATOR", "en-US", "Character literal is missing the closing triple single quote."),
        valkyrie_builtin_entry("VAL_LEX_TRIPLE_CHARACTER_TERMINATOR", "ja-JP", "文字リテラルに終端の三重単一引用符がありません。"),
        valkyrie_builtin_entry("VAL_LEX_CHARACTER_ESCAPE", "zh-CN", "字符字面量转义缺少后续字符"),
        valkyrie_builtin_entry("VAL_LEX_CHARACTER_ESCAPE", "en-US", "Character escape is missing a following character."),
        valkyrie_builtin_entry("VAL_LEX_CHARACTER_ESCAPE", "ja-JP", "文字エスケープに後続文字がありません。"),
        valkyrie_builtin_entry("VAL_LEX_CHARACTER_TERMINATOR", "zh-CN", "字符字面量缺少结束单引号"),
        valkyrie_builtin_entry("VAL_LEX_CHARACTER_TERMINATOR", "en-US", "Character literal is missing a closing single quote."),
        valkyrie_builtin_entry("VAL_LEX_CHARACTER_TERMINATOR", "ja-JP", "文字リテラルに終端の単一引用符がありません。"),
        valkyrie_builtin_entry("VAL_LEX_BLOCK_COMMENT", "zh-CN", "块注释缺少结束标记 #>"),
        valkyrie_builtin_entry("VAL_LEX_BLOCK_COMMENT", "en-US", "Block comment is missing the closing marker #>."),
        valkyrie_builtin_entry("VAL_LEX_BLOCK_COMMENT", "ja-JP", "ブロックコメントに終端記号 #> がありません。"),
        valkyrie_builtin_entry("VAL_LEX_BACKTICK", "zh-CN", "反引号标识符缺少结束反引号"),
        valkyrie_builtin_entry("VAL_LEX_BACKTICK", "en-US", "Backtick identifier is missing a closing backtick."),
        valkyrie_builtin_entry("VAL_LEX_BACKTICK", "ja-JP", "バッククォート識別子に終端のバッククォートがありません。"),
        valkyrie_builtin_entry("VAL_LEX_RAW_STRING", "zh-CN", "raw 字符串缺少结束引号"),
        valkyrie_builtin_entry("VAL_LEX_RAW_STRING", "en-US", "Raw string literal is missing a closing quote."),
        valkyrie_builtin_entry("VAL_LEX_RAW_STRING", "ja-JP", "raw 文字列リテラルに終端引用符がありません。"),
        valkyrie_builtin_entry("VAL_LEX_UNKNOWN", "zh-CN", "存在无法识别的 Valkyrie 字符"),
        valkyrie_builtin_entry("VAL_LEX_UNKNOWN", "en-US", "Unrecognized Valkyrie character."),
        valkyrie_builtin_entry("VAL_LEX_UNKNOWN", "ja-JP", "認識できない Valkyrie 文字が含まれています。"),
        valkyrie_builtin_entry("VAL_PARSE_DECL_KEYWORD", "zh-CN", "需要声明关键字"),
        valkyrie_builtin_entry("VAL_PARSE_DECL_KEYWORD", "en-US", "A declaration keyword is required."),
        valkyrie_builtin_entry("VAL_PARSE_DECL_KEYWORD", "ja-JP", "宣言キーワードが必要です。"),
        valkyrie_builtin_entry("VAL_PARSE_ATTRIBUTE_DECL", "zh-CN", "attribute 声明需要名称"),
        valkyrie_builtin_entry("VAL_PARSE_ATTRIBUTE_DECL", "en-US", "An attribute declaration requires a name."),
        valkyrie_builtin_entry("VAL_PARSE_ATTRIBUTE_DECL", "ja-JP", "attribute 宣言には名前が必要です。"),
        valkyrie_builtin_entry("VAL_UNSUPPORTED_DECL", "zh-CN", "暂不支持的声明形式：\{0\}"),
        valkyrie_builtin_entry("VAL_UNSUPPORTED_DECL", "en-US", "Unsupported declaration form: \{0\}."),
        valkyrie_builtin_entry("VAL_UNSUPPORTED_DECL", "ja-JP", "未対応の宣言形式：\{0\}"),
        valkyrie_builtin_entry("VAL_PARSE_ATTRIBUTE_NAME", "zh-CN", "特性标注需要名称"),
        valkyrie_builtin_entry("VAL_PARSE_ATTRIBUTE_NAME", "en-US", "An attribute annotation requires a name."),
        valkyrie_builtin_entry("VAL_PARSE_ATTRIBUTE_NAME", "ja-JP", "特性注釈には名前が必要です。"),
        valkyrie_builtin_entry("VAL_PARSE_ATTRIBUTE_ARG", "zh-CN", "特性参数需要文本或标识符"),
        valkyrie_builtin_entry("VAL_PARSE_ATTRIBUTE_ARG", "en-US", "Attribute argument must be a text literal or identifier."),
        valkyrie_builtin_entry("VAL_PARSE_ATTRIBUTE_ARG", "ja-JP", "特性引数にはテキストまたは識別子が必要です。"),
        valkyrie_builtin_entry("VAL_PARSE_PATH", "zh-CN", "需要路径标识符"),
        valkyrie_builtin_entry("VAL_PARSE_PATH", "en-US", "A path identifier is required."),
        valkyrie_builtin_entry("VAL_PARSE_PATH", "ja-JP", "パス識別子が必要です。"),
        valkyrie_builtin_entry("VAL_PARSE_USING_BINDING", "zh-CN", "using 绑定需要标识符"),
        valkyrie_builtin_entry("VAL_PARSE_USING_BINDING", "en-US", "A using binding requires an identifier."),
        valkyrie_builtin_entry("VAL_PARSE_USING_BINDING", "ja-JP", "using バインディングには識別子が必要です。"),
        valkyrie_builtin_entry("VAL_PARSE_USING_ALIAS", "zh-CN", "using 别名需要标识符"),
        valkyrie_builtin_entry("VAL_PARSE_USING_ALIAS", "en-US", "A using alias requires an identifier."),
        valkyrie_builtin_entry("VAL_PARSE_USING_ALIAS", "ja-JP", "using エイリアスには識別子が必要です。"),
        valkyrie_builtin_entry("VAL_PARSE_GENERIC_PARAM", "zh-CN", "泛型参数需要标识符"),
        valkyrie_builtin_entry("VAL_PARSE_GENERIC_PARAM", "en-US", "A generic parameter requires an identifier."),
        valkyrie_builtin_entry("VAL_PARSE_GENERIC_PARAM", "ja-JP", "ジェネリック引数には識別子が必要です。"),
        valkyrie_builtin_entry("VAL_PARSE_FUNCTION_NAME", "zh-CN", "函数声明需要函数名"),
        valkyrie_builtin_entry("VAL_PARSE_FUNCTION_NAME", "en-US", "A function declaration requires a function name."),
        valkyrie_builtin_entry("VAL_PARSE_FUNCTION_NAME", "ja-JP", "関数宣言には関数名が必要です。"),
        valkyrie_builtin_entry("VAL_PARSE_FUNCTION_PARAM", "zh-CN", "函数参数需要参数名"),
        valkyrie_builtin_entry("VAL_PARSE_FUNCTION_PARAM", "en-US", "A function parameter requires a parameter name."),
        valkyrie_builtin_entry("VAL_PARSE_FUNCTION_PARAM", "ja-JP", "関数引数には引数名が必要です。"),
        valkyrie_builtin_entry("VAL_PARSE_STRUCTURE_NAME", "zh-CN", "类型声明需要类型名"),
        valkyrie_builtin_entry("VAL_PARSE_STRUCTURE_NAME", "en-US", "A type declaration requires a type name."),
        valkyrie_builtin_entry("VAL_PARSE_STRUCTURE_NAME", "ja-JP", "型宣言には型名が必要です。"),
        valkyrie_builtin_entry("VAL_PARSE_STRUCTURE_MEMBER", "zh-CN", "类型成员需要字段或方法声明"),
        valkyrie_builtin_entry("VAL_PARSE_STRUCTURE_MEMBER", "en-US", "A type member must be a field or method declaration."),
        valkyrie_builtin_entry("VAL_PARSE_STRUCTURE_MEMBER", "ja-JP", "型メンバーにはフィールドまたはメソッド宣言が必要です。"),
        valkyrie_builtin_entry("VAL_PARSE_OPERATOR", "zh-CN", "不支持的二元运算符：\{0\}"),
        valkyrie_builtin_entry("VAL_PARSE_OPERATOR", "en-US", "Unsupported binary operator: \{0\}."),
        valkyrie_builtin_entry("VAL_PARSE_OPERATOR", "ja-JP", "サポートされていない二項演算子：\{0\}"),
        valkyrie_builtin_entry("VAL_PARSE_FIELD_NAME", "zh-CN", "成员访问需要成员名"),
        valkyrie_builtin_entry("VAL_PARSE_FIELD_NAME", "en-US", "Member access requires a member name."),
        valkyrie_builtin_entry("VAL_PARSE_FIELD_NAME", "ja-JP", "メンバーアクセスにはメンバー名が必要です。"),
        valkyrie_builtin_entry("VAL_PARSE_STRUCT_LITERAL_FIELD", "zh-CN", "结构字面量需要字段名"),
        valkyrie_builtin_entry("VAL_PARSE_STRUCT_LITERAL_FIELD", "en-US", "Struct literal requires a field name."),
        valkyrie_builtin_entry("VAL_PARSE_STRUCT_LITERAL_FIELD", "ja-JP", "構造体リテラルにはフィールド名が必要です。"),
        valkyrie_builtin_entry("VAL_PARSE_EXPRESSION_EXPECTED", "zh-CN", "此处需要表达式"),
        valkyrie_builtin_entry("VAL_PARSE_EXPRESSION_EXPECTED", "en-US", "An expression is required here."),
        valkyrie_builtin_entry("VAL_PARSE_EXPRESSION_EXPECTED", "ja-JP", "ここには式が必要です。"),
        valkyrie_builtin_entry("VAL_PARSE_LAMBDA_PARAM", "zh-CN", "lambda 参数需要参数名"),
        valkyrie_builtin_entry("VAL_PARSE_LAMBDA_PARAM", "en-US", "A lambda parameter requires a parameter name."),
        valkyrie_builtin_entry("VAL_PARSE_LAMBDA_PARAM", "ja-JP", "lambda 引数には引数名が必要です。"),
        valkyrie_builtin_entry("VAL_PARSE_PATTERN_START", "zh-CN", "match 分支需要模式"),
        valkyrie_builtin_entry("VAL_PARSE_PATTERN_START", "en-US", "A match arm requires a pattern."),
        valkyrie_builtin_entry("VAL_PARSE_PATTERN_START", "ja-JP", "match 分岐にはパターンが必要です。"),
        valkyrie_builtin_entry("VAL_PARSE_PATTERN_UNCONSUMED", "zh-CN", "match 模式未消费 token"),
        valkyrie_builtin_entry("VAL_PARSE_PATTERN_UNCONSUMED", "en-US", "Match pattern left tokens unconsumed."),
        valkyrie_builtin_entry("VAL_PARSE_PATTERN_UNCONSUMED", "ja-JP", "match パターンがトークンを消費しきっていません。"),
        valkyrie_builtin_entry("VAL_PARSE_MATCH_BODY", "zh-CN", "match 体只允许 case 或 else 分支"),
        valkyrie_builtin_entry("VAL_PARSE_MATCH_BODY", "en-US", "A match body only allows case or else arms."),
        valkyrie_builtin_entry("VAL_PARSE_MATCH_BODY", "ja-JP", "match 本体には case または else 分岐のみ記述できます。"),
        valkyrie_builtin_entry("VAL_PARSE_MATCH", "zh-CN", "match 分支禁止用裸语句块包裹，直接写分支内容"),
        valkyrie_builtin_entry("VAL_PARSE_MATCH", "en-US", "A match arm must not be wrapped in a bare statement block; write the arm body directly."),
        valkyrie_builtin_entry("VAL_PARSE_MATCH", "ja-JP", "match 分岐を裸の文ブロックで囲むことは禁止です。分岐内容を直接記述してください。"),
        valkyrie_builtin_entry("VAL_PARSE_UNITE_NAME", "zh-CN", "unite 声明需要类型名"),
        valkyrie_builtin_entry("VAL_PARSE_UNITE_NAME", "en-US", "A unite declaration requires a type name."),
        valkyrie_builtin_entry("VAL_PARSE_UNITE_NAME", "ja-JP", "unite 宣言には型名が必要です。"),
        valkyrie_builtin_entry("VAL_PARSE_UNITE_VARIANT_NAME", "zh-CN", "unite 变体需要名称"),
        valkyrie_builtin_entry("VAL_PARSE_UNITE_VARIANT_NAME", "en-US", "A unite variant requires a name."),
        valkyrie_builtin_entry("VAL_PARSE_UNITE_VARIANT_NAME", "ja-JP", "unite 変異体には名前が必要です。"),
        valkyrie_builtin_entry("VAL_PARSE_UNITE_FIELD_NAME", "zh-CN", "unite 变体字段需要名称"),
        valkyrie_builtin_entry("VAL_PARSE_UNITE_FIELD_NAME", "en-US", "A unite variant field requires a name."),
        valkyrie_builtin_entry("VAL_PARSE_UNITE_FIELD_NAME", "ja-JP", "unite 変異体フィールドには名前が必要です。"),
        valkyrie_builtin_entry("VAL_PARSE_ENUM_NAME", "zh-CN", "enums 声明需要类型名"),
        valkyrie_builtin_entry("VAL_PARSE_ENUM_NAME", "en-US", "An enums declaration requires a type name."),
        valkyrie_builtin_entry("VAL_PARSE_ENUM_NAME", "ja-JP", "enums 宣言には型名が必要です。"),
        valkyrie_builtin_entry("VAL_PARSE_ENUM_VARIANT", "zh-CN", "enums 变体需要标识符"),
        valkyrie_builtin_entry("VAL_PARSE_ENUM_VARIANT", "en-US", "An enums variant requires an identifier."),
        valkyrie_builtin_entry("VAL_PARSE_ENUM_VARIANT", "ja-JP", "enums 変異体には識別子が必要です。"),
        valkyrie_builtin_entry("VAL_PARSE_FLAGS_NAME", "zh-CN", "flags 声明需要类型名"),
        valkyrie_builtin_entry("VAL_PARSE_FLAGS_NAME", "en-US", "A flags declaration requires a type name."),
        valkyrie_builtin_entry("VAL_PARSE_FLAGS_NAME", "ja-JP", "flags 宣言には型名が必要です。"),
        valkyrie_builtin_entry("VAL_PARSE_FLAGS_MEMBER", "zh-CN", "flags 成员需要标识符"),
        valkyrie_builtin_entry("VAL_PARSE_FLAGS_MEMBER", "en-US", "A flags member requires an identifier."),
        valkyrie_builtin_entry("VAL_PARSE_FLAGS_MEMBER", "ja-JP", "flags メンバーには識別子が必要です。"),
        valkyrie_builtin_entry("VAL_PARSE_CONSTANT_NAME", "zh-CN", "常量声明需要名称"),
        valkyrie_builtin_entry("VAL_PARSE_CONSTANT_NAME", "en-US", "A constant declaration requires a name."),
        valkyrie_builtin_entry("VAL_PARSE_CONSTANT_NAME", "ja-JP", "定数宣言には名前が必要です。"),
        valkyrie_builtin_entry("VAL_PARSE_TRAIT_NAME", "zh-CN", "trait 声明需要名称"),
        valkyrie_builtin_entry("VAL_PARSE_TRAIT_NAME", "en-US", "A trait declaration requires a name."),
        valkyrie_builtin_entry("VAL_PARSE_TRAIT_NAME", "ja-JP", "trait 宣言には名前が必要です。"),
        valkyrie_builtin_entry("VAL_PARSE_TRAIT_BODY", "zh-CN", "trait 体只支持方法签名"),
        valkyrie_builtin_entry("VAL_PARSE_TRAIT_BODY", "en-US", "A trait body only supports method signatures."),
        valkyrie_builtin_entry("VAL_PARSE_TRAIT_BODY", "ja-JP", "trait 本体はメソッドシグネチャのみサポートします。"),
        valkyrie_builtin_entry("VAL_PARSE_IMPLY_NAME", "zh-CN", "imply 声明需要目标类型名"),
        valkyrie_builtin_entry("VAL_PARSE_IMPLY_NAME", "en-US", "An imply declaration requires a target type name."),
        valkyrie_builtin_entry("VAL_PARSE_IMPLY_NAME", "ja-JP", "imply 宣言には対象型名が必要です。"),
        valkyrie_builtin_entry("VAL_PARSE_IMPLY_BODY", "zh-CN", "imply 体只支持方法声明"),
        valkyrie_builtin_entry("VAL_PARSE_IMPLY_BODY", "en-US", "An imply body only supports method declarations."),
        valkyrie_builtin_entry("VAL_PARSE_IMPLY_BODY", "ja-JP", "imply 本体はメソッド宣言のみサポートします。"),
        valkyrie_builtin_entry("VAL_PARSE_TYPE_ALIAS_NAME", "zh-CN", "type 声明需要类型名"),
        valkyrie_builtin_entry("VAL_PARSE_TYPE_ALIAS_NAME", "en-US", "A type declaration requires a type name."),
        valkyrie_builtin_entry("VAL_PARSE_TYPE_ALIAS_NAME", "ja-JP", "type 宣言には型名が必要です。"),
        valkyrie_builtin_entry("VAL_PARSE_LET_NAME", "zh-CN", "let 绑定需要变量名"),
        valkyrie_builtin_entry("VAL_PARSE_LET_NAME", "en-US", "A let binding requires a variable name."),
        valkyrie_builtin_entry("VAL_PARSE_LET_NAME", "ja-JP", "let バインディングには変数名が必要です。"),
        valkyrie_builtin_entry("VAL_PARSE_LOOP_NAME", "zh-CN", "loop 绑定需要变量名"),
        valkyrie_builtin_entry("VAL_PARSE_LOOP_NAME", "en-US", "A loop binding requires a variable name."),
        valkyrie_builtin_entry("VAL_PARSE_LOOP_NAME", "ja-JP", "loop バインディングには変数名が必要です。"),
        valkyrie_builtin_entry("VAL_PARSE_FUNCTION_PARAM_OPEN", "zh-CN", "函数参数列表缺少左括号"),
        valkyrie_builtin_entry("VAL_PARSE_FUNCTION_PARAM_OPEN", "en-US", "Function parameter list is missing the opening parenthesis."),
        valkyrie_builtin_entry("VAL_PARSE_FUNCTION_PARAM_OPEN", "ja-JP", "関数引数リストに左括弧がありません。"),
        valkyrie_builtin_entry("VAL_PARSE_FUNCTION_PARAM_CLOSE", "zh-CN", "函数参数列表缺少右括号"),
        valkyrie_builtin_entry("VAL_PARSE_FUNCTION_PARAM_CLOSE", "en-US", "Function parameter list is missing the closing parenthesis."),
        valkyrie_builtin_entry("VAL_PARSE_FUNCTION_PARAM_CLOSE", "ja-JP", "関数引数リストに右括弧がありません。"),
        valkyrie_builtin_entry("VAL_PARSE_FUNCTION_BODY_OPEN", "zh-CN", "函数声明缺少函数体左大括号"),
        valkyrie_builtin_entry("VAL_PARSE_FUNCTION_BODY_OPEN", "en-US", "Function declaration is missing the opening brace of its body."),
        valkyrie_builtin_entry("VAL_PARSE_FUNCTION_BODY_OPEN", "ja-JP", "関数宣言に関数本体の左波括弧がありません。"),
        valkyrie_builtin_entry("VAL_PARSE_POSITIONAL_STRUCT_CLOSE", "zh-CN", "位置结构缺少右括号"),
        valkyrie_builtin_entry("VAL_PARSE_POSITIONAL_STRUCT_CLOSE", "en-US", "Positional struct is missing the closing parenthesis."),
        valkyrie_builtin_entry("VAL_PARSE_POSITIONAL_STRUCT_CLOSE", "ja-JP", "位置構造体に右括弧がありません。"),
        valkyrie_builtin_entry("VAL_PARSE_EXTRA_CLOSING_BRACE", "zh-CN", "存在多余的右大括号"),
        valkyrie_builtin_entry("VAL_PARSE_EXTRA_CLOSING_BRACE", "en-US", "Unexpected extra closing brace."),
        valkyrie_builtin_entry("VAL_PARSE_EXTRA_CLOSING_BRACE", "ja-JP", "余分な右波括弧があります。"),
        valkyrie_builtin_entry("VAL_PARSE_ATTRIBUTE_MISSING_DECL", "zh-CN", "特性标注后缺少声明"),
        valkyrie_builtin_entry("VAL_PARSE_ATTRIBUTE_MISSING_DECL", "en-US", "An attribute annotation must be followed by a declaration."),
        valkyrie_builtin_entry("VAL_PARSE_ATTRIBUTE_MISSING_DECL", "ja-JP", "特性注釈の後に宣言がありません。"),
        valkyrie_builtin_entry("VAL_PARSE_NAMESPACE_CLOSE", "zh-CN", "namespace 缺少右大括号"),
        valkyrie_builtin_entry("VAL_PARSE_NAMESPACE_CLOSE", "en-US", "namespace is missing the closing brace."),
        valkyrie_builtin_entry("VAL_PARSE_NAMESPACE_CLOSE", "ja-JP", "namespace に右波括弧がありません。"),
        valkyrie_builtin_entry("VAL_PARSE_ATTRIBUTE_ARG_SEPARATOR", "zh-CN", "特性参数后缺少逗号或右括号"),
        valkyrie_builtin_entry("VAL_PARSE_ATTRIBUTE_ARG_SEPARATOR", "en-US", "Expected a comma or closing parenthesis after attribute argument."),
        valkyrie_builtin_entry("VAL_PARSE_ATTRIBUTE_ARG_SEPARATOR", "ja-JP", "特性引数の後にカンマまたは右括弧が必要です。"),
        valkyrie_builtin_entry("VAL_PARSE_ATTRIBUTE_CLOSE_PAREN", "zh-CN", "特性参数缺少右括号"),
        valkyrie_builtin_entry("VAL_PARSE_ATTRIBUTE_CLOSE_PAREN", "en-US", "Attribute argument list is missing the closing parenthesis."),
        valkyrie_builtin_entry("VAL_PARSE_ATTRIBUTE_CLOSE_PAREN", "ja-JP", "特性引数リストに右括弧がありません。"),
        valkyrie_builtin_entry("VAL_PARSE_ATTRIBUTE_CLOSE_BRACKET", "zh-CN", "特性标注缺少右方括号"),
        valkyrie_builtin_entry("VAL_PARSE_ATTRIBUTE_CLOSE_BRACKET", "en-US", "Attribute annotation is missing the closing bracket."),
        valkyrie_builtin_entry("VAL_PARSE_ATTRIBUTE_CLOSE_BRACKET", "ja-JP", "特性注釈に右角括弧がありません。"),
        valkyrie_builtin_entry("VAL_PARSE_USING_SEPARATOR_BRACE", "zh-CN", "using 绑定后缺少逗号或右大括号"),
        valkyrie_builtin_entry("VAL_PARSE_USING_SEPARATOR_BRACE", "en-US", "Expected a comma or closing brace after using binding."),
        valkyrie_builtin_entry("VAL_PARSE_USING_SEPARATOR_BRACE", "ja-JP", "using バインディングの後にカンマまたは右波括弧が必要です。"),
        valkyrie_builtin_entry("VAL_PARSE_USING_EMPTY", "zh-CN", "using 绑定列表为空"),
        valkyrie_builtin_entry("VAL_PARSE_USING_EMPTY", "en-US", "using binding list must not be empty."),
        valkyrie_builtin_entry("VAL_PARSE_USING_EMPTY", "ja-JP", "using バインディングリストが空です。"),
        valkyrie_builtin_entry("VAL_PARSE_USING_SEPARATOR_PAREN", "zh-CN", "using 绑定后缺少逗号或右括号"),
        valkyrie_builtin_entry("VAL_PARSE_USING_SEPARATOR_PAREN", "en-US", "Expected a comma or closing parenthesis after using binding."),
        valkyrie_builtin_entry("VAL_PARSE_USING_SEPARATOR_PAREN", "ja-JP", "using バインディングの後にカンマまたは右括弧が必要です。"),
        valkyrie_builtin_entry("VAL_PARSE_GENERIC_SEPARATOR", "zh-CN", "泛型参数后缺少逗号或结束括号"),
        valkyrie_builtin_entry("VAL_PARSE_GENERIC_SEPARATOR", "en-US", "Expected a comma or closing bracket after generic parameter."),
        valkyrie_builtin_entry("VAL_PARSE_GENERIC_SEPARATOR", "ja-JP", "ジェネリック引数の後にカンマまたは終端括弧が必要です。"),
        valkyrie_builtin_entry("VAL_PARSE_FUNCTION_DEFAULT_EXPR", "zh-CN", "参数默认值缺少表达式"),
        valkyrie_builtin_entry("VAL_PARSE_FUNCTION_DEFAULT_EXPR", "en-US", "Parameter default value is missing an expression."),
        valkyrie_builtin_entry("VAL_PARSE_FUNCTION_DEFAULT_EXPR", "ja-JP", "引数デフォルト値に式がありません。"),
        valkyrie_builtin_entry("VAL_PARSE_FUNCTION_PARAM_SEPARATOR", "zh-CN", "函数参数后缺少逗号或右括号"),
        valkyrie_builtin_entry("VAL_PARSE_FUNCTION_PARAM_SEPARATOR", "en-US", "Expected a comma or closing parenthesis after function parameter."),
        valkyrie_builtin_entry("VAL_PARSE_FUNCTION_PARAM_SEPARATOR", "ja-JP", "関数引数の後にカンマまたは右括弧が必要です。"),
        valkyrie_builtin_entry("VAL_PARSE_FUNCTION_RETURN_TYPE", "zh-CN", "返回类型缺失"),
        valkyrie_builtin_entry("VAL_PARSE_FUNCTION_RETURN_TYPE", "en-US", "Return type is missing."),
        valkyrie_builtin_entry("VAL_PARSE_FUNCTION_RETURN_TYPE", "ja-JP", "戻り値型がありません。"),
        valkyrie_builtin_entry("VAL_PARSE_STRUCTURE_POSITIONAL_TYPE", "zh-CN", "位置字段缺少类型"),
        valkyrie_builtin_entry("VAL_PARSE_STRUCTURE_POSITIONAL_TYPE", "en-US", "Positional field is missing a type."),
        valkyrie_builtin_entry("VAL_PARSE_STRUCTURE_POSITIONAL_TYPE", "ja-JP", "位置フィールドに型がありません。"),
        valkyrie_builtin_entry("VAL_PARSE_STRUCTURE_CLOSE", "zh-CN", "类型声明缺少右大括号"),
        valkyrie_builtin_entry("VAL_PARSE_STRUCTURE_CLOSE", "en-US", "Type declaration is missing the closing brace."),
        valkyrie_builtin_entry("VAL_PARSE_STRUCTURE_CLOSE", "ja-JP", "型宣言に右波括弧がありません。"),
        valkyrie_builtin_entry("VAL_PARSE_STRUCTURE_BODY", "zh-CN", "类型声明需要字段体"),
        valkyrie_builtin_entry("VAL_PARSE_STRUCTURE_BODY", "en-US", "Type declaration requires a field body."),
        valkyrie_builtin_entry("VAL_PARSE_STRUCTURE_BODY", "ja-JP", "型宣言にはフィールド本体が必要です。"),
        valkyrie_builtin_entry("VAL_PARSE_UNITE_OPEN", "zh-CN", "unite 声明缺少左大括号"),
        valkyrie_builtin_entry("VAL_PARSE_UNITE_OPEN", "en-US", "unite declaration is missing the opening brace."),
        valkyrie_builtin_entry("VAL_PARSE_UNITE_OPEN", "ja-JP", "unite 宣言に左波括弧がありません。"),
        valkyrie_builtin_entry("VAL_PARSE_UNITE_FIELD_CLOSE", "zh-CN", "unite 变体字段缺少右大括号"),
        valkyrie_builtin_entry("VAL_PARSE_UNITE_FIELD_CLOSE", "en-US", "unite variant field is missing the closing brace."),
        valkyrie_builtin_entry("VAL_PARSE_UNITE_FIELD_CLOSE", "ja-JP", "unite 変異体フィールドに右波括弧がありません。"),
        valkyrie_builtin_entry("VAL_PARSE_UNITE_VARIANT_CLOSE", "zh-CN", "unite 变体缺少右括号"),
        valkyrie_builtin_entry("VAL_PARSE_UNITE_VARIANT_CLOSE", "en-US", "unite variant is missing the closing parenthesis."),
        valkyrie_builtin_entry("VAL_PARSE_UNITE_VARIANT_CLOSE", "ja-JP", "unite 変異体に右括弧がありません。"),
        valkyrie_builtin_entry("VAL_PARSE_ENUM_OPEN", "zh-CN", "enums 声明缺少左大括号"),
        valkyrie_builtin_entry("VAL_PARSE_ENUM_OPEN", "en-US", "enums declaration is missing the opening brace."),
        valkyrie_builtin_entry("VAL_PARSE_ENUM_OPEN", "ja-JP", "enums 宣言に左波括弧がありません。"),
        valkyrie_builtin_entry("VAL_PARSE_FLAGS_OPEN", "zh-CN", "flags 声明缺少左大括号"),
        valkyrie_builtin_entry("VAL_PARSE_FLAGS_OPEN", "en-US", "flags declaration is missing the opening brace."),
        valkyrie_builtin_entry("VAL_PARSE_FLAGS_OPEN", "ja-JP", "flags 宣言に左波括弧がありません。"),
        valkyrie_builtin_entry("VAL_PARSE_TRAIT_OPEN", "zh-CN", "trait 声明缺少左大括号"),
        valkyrie_builtin_entry("VAL_PARSE_TRAIT_OPEN", "en-US", "trait declaration is missing the opening brace."),
        valkyrie_builtin_entry("VAL_PARSE_TRAIT_OPEN", "ja-JP", "trait 宣言に左波括弧がありません。"),
        valkyrie_builtin_entry("VAL_PARSE_IMPLY_OPEN", "zh-CN", "imply 声明缺少左大括号"),
        valkyrie_builtin_entry("VAL_PARSE_IMPLY_OPEN", "en-US", "imply declaration is missing the opening brace."),
        valkyrie_builtin_entry("VAL_PARSE_IMPLY_OPEN", "ja-JP", "imply 宣言に左波括弧がありません。"),
        valkyrie_builtin_entry("VAL_PARSE_BLOCK_OPEN", "zh-CN", "代码块缺少左大括号"),
        valkyrie_builtin_entry("VAL_PARSE_BLOCK_OPEN", "en-US", "Block is missing the opening brace."),
        valkyrie_builtin_entry("VAL_PARSE_BLOCK_OPEN", "ja-JP", "ブロックに左波括弧がありません。"),
        valkyrie_builtin_entry("VAL_PARSE_UNITE_EMPTY", "zh-CN", "unite 至少需要一个变体"),
        valkyrie_builtin_entry("VAL_PARSE_UNITE_EMPTY", "en-US", "unite requires at least one variant."),
        valkyrie_builtin_entry("VAL_PARSE_UNITE_EMPTY", "ja-JP", "unite には少なくとも 1 つの変異体が必要です。"),
        valkyrie_builtin_entry("VAL_PARSE_ENUM_EMPTY", "zh-CN", "enums 至少需要一个变体"),
        valkyrie_builtin_entry("VAL_PARSE_ENUM_EMPTY", "en-US", "enums requires at least one variant."),
        valkyrie_builtin_entry("VAL_PARSE_ENUM_EMPTY", "ja-JP", "enums には少なくとも 1 つの変異体が必要です。"),
        valkyrie_builtin_entry("VAL_PARSE_FLAGS_EMPTY", "zh-CN", "flags 至少需要一个成员"),
        valkyrie_builtin_entry("VAL_PARSE_FLAGS_EMPTY", "en-US", "flags requires at least one member."),
        valkyrie_builtin_entry("VAL_PARSE_FLAGS_EMPTY", "ja-JP", "flags には少なくとも 1 つのメンバーが必要です。"),
        valkyrie_builtin_entry("VAL_PARSE_CONSTANT_VALUE", "zh-CN", "常量声明需要类型标注或初始化表达式"),
        valkyrie_builtin_entry("VAL_PARSE_CONSTANT_VALUE", "en-US", "A constant declaration requires a type annotation or initializer."),
        valkyrie_builtin_entry("VAL_PARSE_CONSTANT_VALUE", "ja-JP", "定数宣言には型注釈または初期化式が必要です。"),
        valkyrie_builtin_entry("VAL_PARSE_TYPE_ALIAS_EQUALS", "zh-CN", "type 别名声明需要等号"),
        valkyrie_builtin_entry("VAL_PARSE_TYPE_ALIAS_EQUALS", "en-US", "A type alias declaration requires an equals sign."),
        valkyrie_builtin_entry("VAL_PARSE_TYPE_ALIAS_EQUALS", "ja-JP", "type エイリアス宣言には等号が必要です。"),
        valkyrie_builtin_entry("VAL_PARSE_TYPE_ALIAS_TARGET", "zh-CN", "type 别名缺少目标类型"),
        valkyrie_builtin_entry("VAL_PARSE_TYPE_ALIAS_TARGET", "en-US", "Type alias is missing its target type."),
        valkyrie_builtin_entry("VAL_PARSE_TYPE_ALIAS_TARGET", "ja-JP", "type エイリアスに対象型がありません。"),
        valkyrie_builtin_entry("VAL_PARSE_BLOCK_CLOSE", "zh-CN", "代码块缺少右大括号"),
        valkyrie_builtin_entry("VAL_PARSE_BLOCK_CLOSE", "en-US", "Block is missing the closing brace."),
        valkyrie_builtin_entry("VAL_PARSE_BLOCK_CLOSE", "ja-JP", "ブロックに右波括弧がありません。"),
        valkyrie_builtin_entry("VAL_PARSE_LET_TYPE", "zh-CN", "let 类型标注缺少类型"),
        valkyrie_builtin_entry("VAL_PARSE_LET_TYPE", "en-US", "A let type annotation is missing its type."),
        valkyrie_builtin_entry("VAL_PARSE_LET_TYPE", "ja-JP", "let の型注釈に型がありません。"),
        valkyrie_builtin_entry("VAL_PARSE_LET_VALUE", "zh-CN", "let 绑定需要类型标注或初始化表达式"),
        valkyrie_builtin_entry("VAL_PARSE_LET_VALUE", "en-US", "A let binding requires a type annotation or initializer."),
        valkyrie_builtin_entry("VAL_PARSE_LET_VALUE", "ja-JP", "let バインディングには型注釈または初期化式が必要です。"),
        valkyrie_builtin_entry("VAL_PARSE_LOOP_IN", "zh-CN", "loop 绑定后缺少 in"),
        valkyrie_builtin_entry("VAL_PARSE_LOOP_IN", "en-US", "A loop binding is missing the in keyword."),
        valkyrie_builtin_entry("VAL_PARSE_LOOP_IN", "ja-JP", "loop バインディングの後に in がありません。"),
        valkyrie_builtin_entry("VAL_PARSE_CALL_CLOSE_PAREN", "zh-CN", "函数调用缺少右括号"),
        valkyrie_builtin_entry("VAL_PARSE_CALL_CLOSE_PAREN", "en-US", "Function call is missing the closing parenthesis."),
        valkyrie_builtin_entry("VAL_PARSE_CALL_CLOSE_PAREN", "ja-JP", "関数呼び出しに右括弧がありません。"),
        valkyrie_builtin_entry("VAL_PARSE_INDEX_CLOSE", "zh-CN", "索引表达式缺少闭合括号"),
        valkyrie_builtin_entry("VAL_PARSE_INDEX_CLOSE", "en-US", "Index expression is missing its closing bracket."),
        valkyrie_builtin_entry("VAL_PARSE_INDEX_CLOSE", "ja-JP", "インデックス式に終端括弧がありません。"),
        valkyrie_builtin_entry("VAL_PARSE_CAST_TARGET", "zh-CN", "as 转换缺少目标类型"),
        valkyrie_builtin_entry("VAL_PARSE_CAST_TARGET", "en-US", "as cast is missing its target type."),
        valkyrie_builtin_entry("VAL_PARSE_CAST_TARGET", "ja-JP", "as 変換に対象型がありません。"),
        valkyrie_builtin_entry("VAL_PARSE_STRUCT_LITERAL_COLON", "zh-CN", "结构字面量字段名后缺少冒号"),
        valkyrie_builtin_entry("VAL_PARSE_STRUCT_LITERAL_COLON", "en-US", "Struct literal field name is missing a colon."),
        valkyrie_builtin_entry("VAL_PARSE_STRUCT_LITERAL_COLON", "ja-JP", "構造体リテラルのフィールド名の後にコロンがありません。"),
        valkyrie_builtin_entry("VAL_PARSE_STRUCT_LITERAL_CLOSE", "zh-CN", "结构字面量缺少右大括号"),
        valkyrie_builtin_entry("VAL_PARSE_STRUCT_LITERAL_CLOSE", "en-US", "Struct literal is missing the closing brace."),
        valkyrie_builtin_entry("VAL_PARSE_STRUCT_LITERAL_CLOSE", "ja-JP", "構造体リテラルに右波括弧がありません。"),
        valkyrie_builtin_entry("VAL_PARSE_TUPLE_CLOSE", "zh-CN", "元组表达式缺少右括号"),
        valkyrie_builtin_entry("VAL_PARSE_TUPLE_CLOSE", "en-US", "Tuple expression is missing the closing parenthesis."),
        valkyrie_builtin_entry("VAL_PARSE_TUPLE_CLOSE", "ja-JP", "タプル式に右括弧がありません。"),
        valkyrie_builtin_entry("VAL_PARSE_PAREN_CLOSE", "zh-CN", "括号表达式缺少右括号"),
        valkyrie_builtin_entry("VAL_PARSE_PAREN_CLOSE", "en-US", "Parenthesized expression is missing the closing parenthesis."),
        valkyrie_builtin_entry("VAL_PARSE_PAREN_CLOSE", "ja-JP", "括弧式に右括弧がありません。"),
        valkyrie_builtin_entry("VAL_PARSE_ARRAY_CLOSE", "zh-CN", "数组字面量缺少右方括号"),
        valkyrie_builtin_entry("VAL_PARSE_ARRAY_CLOSE", "en-US", "Array literal is missing the closing bracket."),
        valkyrie_builtin_entry("VAL_PARSE_ARRAY_CLOSE", "ja-JP", "配列リテラルに右角括弧がありません。"),
        valkyrie_builtin_entry("VAL_PARSE_LOCALE_KEY", "zh-CN", "locale 引用需要资源键"),
        valkyrie_builtin_entry("VAL_PARSE_LOCALE_KEY", "en-US", "A locale reference requires a resource key."),
        valkyrie_builtin_entry("VAL_PARSE_LOCALE_KEY", "ja-JP", "locale 参照にはリソースキーが必要です。"),
        valkyrie_builtin_entry("VAL_PARSE_LOCALE_KEY_SEGMENT", "zh-CN", "locale 资源键缺少后续段"),
        valkyrie_builtin_entry("VAL_PARSE_LOCALE_KEY_SEGMENT", "en-US", "Locale resource key is missing a following segment."),
        valkyrie_builtin_entry("VAL_PARSE_LOCALE_KEY_SEGMENT", "ja-JP", "locale リソースキーに後続セグメントがありません。"),
        valkyrie_builtin_entry("VAL_PARSE_LOCALE_CLOSE_PAREN", "zh-CN", "locale 引用参数缺少右括号"),
        valkyrie_builtin_entry("VAL_PARSE_LOCALE_CLOSE_PAREN", "en-US", "Locale reference arguments are missing the closing parenthesis."),
        valkyrie_builtin_entry("VAL_PARSE_LOCALE_CLOSE_PAREN", "ja-JP", "locale 参照引数に右括弧がありません。"),
        valkyrie_builtin_entry("VAL_PARSE_LAMBDA_PARAM_OPEN", "zh-CN", "lambda 参数列表缺少左括号"),
        valkyrie_builtin_entry("VAL_PARSE_LAMBDA_PARAM_OPEN", "en-US", "Lambda parameter list is missing the opening parenthesis."),
        valkyrie_builtin_entry("VAL_PARSE_LAMBDA_PARAM_OPEN", "ja-JP", "lambda 引数リストに左括弧がありません。"),
        valkyrie_builtin_entry("VAL_PARSE_LAMBDA_PARAM_SEPARATOR", "zh-CN", "lambda 参数后缺少逗号或右括号"),
        valkyrie_builtin_entry("VAL_PARSE_LAMBDA_PARAM_SEPARATOR", "en-US", "Expected a comma or closing parenthesis after lambda parameter."),
        valkyrie_builtin_entry("VAL_PARSE_LAMBDA_PARAM_SEPARATOR", "ja-JP", "lambda 引数の後にカンマまたは右括弧が必要です。"),
        valkyrie_builtin_entry("VAL_PARSE_LAMBDA_PARAM_CLOSE", "zh-CN", "lambda 参数列表缺少右括号"),
        valkyrie_builtin_entry("VAL_PARSE_LAMBDA_PARAM_CLOSE", "en-US", "Lambda parameter list is missing the closing parenthesis."),
        valkyrie_builtin_entry("VAL_PARSE_LAMBDA_PARAM_CLOSE", "ja-JP", "lambda 引数リストに右括弧がありません。"),
        valkyrie_builtin_entry("VAL_PARSE_LAMBDA_RETURN_TYPE", "zh-CN", "lambda 返回类型缺失"),
        valkyrie_builtin_entry("VAL_PARSE_LAMBDA_RETURN_TYPE", "en-US", "Lambda return type is missing."),
        valkyrie_builtin_entry("VAL_PARSE_LAMBDA_RETURN_TYPE", "ja-JP", "lambda の戻り値型がありません。"),
        valkyrie_builtin_entry("VAL_PARSE_LAMBDA_BODY_OPEN", "zh-CN", "lambda 缺少函数体左大括号"),
        valkyrie_builtin_entry("VAL_PARSE_LAMBDA_BODY_OPEN", "en-US", "Lambda is missing the opening brace of its body."),
        valkyrie_builtin_entry("VAL_PARSE_LAMBDA_BODY_OPEN", "ja-JP", "lambda に本体の左波括弧がありません。"),
        valkyrie_builtin_entry("VAL_PARSE_MATCH_OPEN", "zh-CN", "match 表达式缺少左大括号"),
        valkyrie_builtin_entry("VAL_PARSE_MATCH_OPEN", "en-US", "Match expression is missing the opening brace."),
        valkyrie_builtin_entry("VAL_PARSE_MATCH_OPEN", "ja-JP", "match 式に左波括弧がありません。"),
        valkyrie_builtin_entry("VAL_PARSE_MATCH_ELSE_COLON", "zh-CN", "match else 分支缺少冒号"),
        valkyrie_builtin_entry("VAL_PARSE_MATCH_ELSE_COLON", "en-US", "Match else arm is missing a colon."),
        valkyrie_builtin_entry("VAL_PARSE_MATCH_ELSE_COLON", "ja-JP", "match の else 分岐にコロンがありません。"),
        valkyrie_builtin_entry("VAL_PARSE_MATCH_CASE_COLON", "zh-CN", "match 分支缺少冒号"),
        valkyrie_builtin_entry("VAL_PARSE_MATCH_CASE_COLON", "en-US", "Match arm is missing a colon."),
        valkyrie_builtin_entry("VAL_PARSE_MATCH_CASE_COLON", "ja-JP", "match 分岐にコロンがありません。"),
        valkyrie_builtin_entry("VAL_PARSE_MATCH_CLOSE", "zh-CN", "match 表达式缺少右大括号"),
        valkyrie_builtin_entry("VAL_PARSE_MATCH_CLOSE", "en-US", "Match expression is missing the closing brace."),
        valkyrie_builtin_entry("VAL_PARSE_MATCH_CLOSE", "ja-JP", "match 式に右波括弧がありません。"),
        valkyrie_builtin_entry("VAL_MIR_UNKNOWN_EXPR", "zh-CN", "MIR 遇到未知表达式"),
        valkyrie_builtin_entry("VAL_MIR_UNKNOWN_EXPR", "en-US", "MIR encountered an unknown expression."),
        valkyrie_builtin_entry("VAL_MIR_UNKNOWN_EXPR", "ja-JP", "MIR で未知の式に遭遇しました。"),
        valkyrie_builtin_entry("VAL_MIR_MISSING_EXPR", "zh-CN", "MIR 遇到缺失表达式"),
        valkyrie_builtin_entry("VAL_MIR_MISSING_EXPR", "en-US", "MIR encountered a missing expression."),
        valkyrie_builtin_entry("VAL_MIR_MISSING_EXPR", "ja-JP", "MIR で欠落した式に遭遇しました。"),
        valkyrie_builtin_entry("VAL_MIR_UNKNOWN_MATCH_ARM", "zh-CN", "MIR 遇到未知 match 分支"),
        valkyrie_builtin_entry("VAL_MIR_UNKNOWN_MATCH_ARM", "en-US", "MIR encountered an unknown match arm."),
        valkyrie_builtin_entry("VAL_MIR_UNKNOWN_MATCH_ARM", "ja-JP", "MIR で未知の match 分岐に遭遇しました。"),
        valkyrie_builtin_entry("VAL_MIR_MISSING_RETURN", "zh-CN", "非 unit 函数缺少返回值：{0}"),
        valkyrie_builtin_entry("VAL_MIR_MISSING_RETURN", "en-US", "Non-unit function is missing a return value: {0}."),
        valkyrie_builtin_entry("VAL_MIR_MISSING_RETURN", "ja-JP", "unit 以外の関数に戻り値がありません：{0}"),
        valkyrie_builtin_entry("VAL_MIR_UNKNOWN_BLOCK", "zh-CN", "MIR 遇到未知代码块"),
        valkyrie_builtin_entry("VAL_MIR_UNKNOWN_BLOCK", "en-US", "MIR encountered an unknown block."),
        valkyrie_builtin_entry("VAL_MIR_UNKNOWN_BLOCK", "ja-JP", "MIR で未知のブロックに遭遇しました。"),
        valkyrie_builtin_entry("VAL_MIR_UNKNOWN_STATEMENT", "zh-CN", "MIR 遇到未知语句"),
        valkyrie_builtin_entry("VAL_MIR_UNKNOWN_STATEMENT", "en-US", "MIR encountered an unknown statement."),
        valkyrie_builtin_entry("VAL_MIR_UNKNOWN_STATEMENT", "ja-JP", "MIR で未知の文に遭遇しました。"),
        valkyrie_builtin_entry("VAL_MIR_COMPOUND_FIELD_ASSIGN", "zh-CN", "字段赋值不支持复合运算：{0}"),
        valkyrie_builtin_entry("VAL_MIR_COMPOUND_FIELD_ASSIGN", "en-US", "Field assignment does not support compound operators: {0}."),
        valkyrie_builtin_entry("VAL_MIR_COMPOUND_FIELD_ASSIGN", "ja-JP", "フィールド代入は複合演算をサポートしません：{0}"),
        valkyrie_builtin_entry("VAL_MIR_COMPOUND_INDEX_ASSIGN", "zh-CN", "索引赋值不支持复合运算：{0}"),
        valkyrie_builtin_entry("VAL_MIR_COMPOUND_INDEX_ASSIGN", "en-US", "Index assignment does not support compound operators: {0}."),
        valkyrie_builtin_entry("VAL_MIR_COMPOUND_INDEX_ASSIGN", "ja-JP", "インデックス代入は複合演算をサポートしません：{0}"),
        valkyrie_builtin_entry("VAL_MIR_INVALID_ASSIGN_TARGET", "zh-CN", "赋值目标必须是局部变量或字段"),
        valkyrie_builtin_entry("VAL_MIR_INVALID_ASSIGN_TARGET", "en-US", "Assignment target must be a local variable or field."),
        valkyrie_builtin_entry("VAL_MIR_INVALID_ASSIGN_TARGET", "ja-JP", "代入先はローカル変数またはフィールドでなければなりません。"),
        valkyrie_builtin_entry("VAL_MIR_BREAK_OUTSIDE_LOOP", "zh-CN", "break 出现在循环之外"),
        valkyrie_builtin_entry("VAL_MIR_BREAK_OUTSIDE_LOOP", "en-US", "break appears outside a loop."),
        valkyrie_builtin_entry("VAL_MIR_BREAK_OUTSIDE_LOOP", "ja-JP", "break がループの外にあります。"),
        valkyrie_builtin_entry("VAL_MIR_CONTINUE_OUTSIDE_LOOP", "zh-CN", "continue 出现在循环之外"),
        valkyrie_builtin_entry("VAL_MIR_CONTINUE_OUTSIDE_LOOP", "en-US", "continue appears outside a loop."),
        valkyrie_builtin_entry("VAL_MIR_CONTINUE_OUTSIDE_LOOP", "ja-JP", "continue がループの外にあります。"),
        valkyrie_builtin_entry("VAL_MIR_RESULT_OUT_OF_RANGE", "zh-CN", "MIR 指令结果值越界：{0}"),
        valkyrie_builtin_entry("VAL_MIR_RESULT_OUT_OF_RANGE", "en-US", "MIR instruction result value is out of range: {0}."),
        valkyrie_builtin_entry("VAL_MIR_RESULT_OUT_OF_RANGE", "ja-JP", "MIR 命令の結果値が範囲外です：{0}"),
        valkyrie_builtin_entry("VAL_MIR_UNARY_OPERAND_OUT_OF_RANGE", "zh-CN", "MIR 一元运算引用越界：{0}"),
        valkyrie_builtin_entry("VAL_MIR_UNARY_OPERAND_OUT_OF_RANGE", "en-US", "MIR unary operand reference is out of range: {0}."),
        valkyrie_builtin_entry("VAL_MIR_UNARY_OPERAND_OUT_OF_RANGE", "ja-JP", "MIR 単項演算の参照が範囲外です：{0}"),
        valkyrie_builtin_entry("VAL_MIR_BINARY_OPERAND_OUT_OF_RANGE", "zh-CN", "MIR 二元运算引用越界：{0}"),
        valkyrie_builtin_entry("VAL_MIR_BINARY_OPERAND_OUT_OF_RANGE", "en-US", "MIR binary operand reference is out of range: {0}."),
        valkyrie_builtin_entry("VAL_MIR_BINARY_OPERAND_OUT_OF_RANGE", "ja-JP", "MIR 二項演算の参照が範囲外です：{0}"),
        valkyrie_builtin_entry("VAL_MIR_CALL_MISSING_SYMBOL", "zh-CN", "MIR 调用缺少目标符号：{0}"),
        valkyrie_builtin_entry("VAL_MIR_CALL_MISSING_SYMBOL", "en-US", "MIR call is missing its target symbol: {0}."),
        valkyrie_builtin_entry("VAL_MIR_CALL_MISSING_SYMBOL", "ja-JP", "MIR 呼び出しにターゲットシンボルがありません：{0}"),
        valkyrie_builtin_entry("VAL_MIR_CALL_ARGUMENT_OUT_OF_RANGE", "zh-CN", "MIR 调用参数引用越界：{0}"),
        valkyrie_builtin_entry("VAL_MIR_CALL_ARGUMENT_OUT_OF_RANGE", "en-US", "MIR call argument reference is out of range: {0}."),
        valkyrie_builtin_entry("VAL_MIR_CALL_ARGUMENT_OUT_OF_RANGE", "ja-JP", "MIR 呼び出し引数の参照が範囲外です：{0}"),
        valkyrie_builtin_entry("VAL_MIR_FIELD_GET_OUT_OF_RANGE", "zh-CN", "MIR 字段访问引用越界：{0}"),
        valkyrie_builtin_entry("VAL_MIR_FIELD_GET_OUT_OF_RANGE", "en-US", "MIR field access reference is out of range: {0}."),
        valkyrie_builtin_entry("VAL_MIR_FIELD_GET_OUT_OF_RANGE", "ja-JP", "MIR フィールド参照の参照が範囲外です：{0}"),
        valkyrie_builtin_entry("VAL_MIR_FIELD_SET_OUT_OF_RANGE", "zh-CN", "MIR 字段写入引用越界：{0}"),
        valkyrie_builtin_entry("VAL_MIR_FIELD_SET_OUT_OF_RANGE", "en-US", "MIR field write reference is out of range: {0}."),
        valkyrie_builtin_entry("VAL_MIR_FIELD_SET_OUT_OF_RANGE", "ja-JP", "MIR フィールド書き込みの参照が範囲外です：{0}"),
        valkyrie_builtin_entry("VAL_MIR_INDEX_GET_OUT_OF_RANGE", "zh-CN", "MIR 索引访问引用越界：{0}"),
        valkyrie_builtin_entry("VAL_MIR_INDEX_GET_OUT_OF_RANGE", "en-US", "MIR index access reference is out of range: {0}."),
        valkyrie_builtin_entry("VAL_MIR_INDEX_GET_OUT_OF_RANGE", "ja-JP", "MIR インデックス参照の参照が範囲外です：{0}"),
        valkyrie_builtin_entry("VAL_MIR_INDEX_SET_OUT_OF_RANGE", "zh-CN", "MIR 索引写入引用越界：{0}"),
        valkyrie_builtin_entry("VAL_MIR_INDEX_SET_OUT_OF_RANGE", "en-US", "MIR index write reference is out of range: {0}."),
        valkyrie_builtin_entry("VAL_MIR_INDEX_SET_OUT_OF_RANGE", "ja-JP", "MIR インデックス書き込みの参照が範囲外です：{0}"),
        valkyrie_builtin_entry("VAL_MIR_STRUCT_NEW_OUT_OF_RANGE", "zh-CN", "MIR 结构构造引用越界：{0}"),
        valkyrie_builtin_entry("VAL_MIR_STRUCT_NEW_OUT_OF_RANGE", "en-US", "MIR struct construction reference is out of range: {0}."),
        valkyrie_builtin_entry("VAL_MIR_STRUCT_NEW_OUT_OF_RANGE", "ja-JP", "MIR 構造体構築の参照が範囲外です：{0}"),
        valkyrie_builtin_entry("VAL_MIR_ARRAY_LITERAL_OUT_OF_RANGE", "zh-CN", "MIR 数组字面量引用越界：{0}"),
        valkyrie_builtin_entry("VAL_MIR_ARRAY_LITERAL_OUT_OF_RANGE", "en-US", "MIR array literal reference is out of range: {0}."),
        valkyrie_builtin_entry("VAL_MIR_ARRAY_LITERAL_OUT_OF_RANGE", "ja-JP", "MIR 配列リテラルの参照が範囲外です：{0}"),
        valkyrie_builtin_entry("VAL_MIR_TUPLE_LITERAL_OUT_OF_RANGE", "zh-CN", "MIR 元组字面量引用越界：{0}"),
        valkyrie_builtin_entry("VAL_MIR_TUPLE_LITERAL_OUT_OF_RANGE", "en-US", "MIR tuple literal reference is out of range: {0}."),
        valkyrie_builtin_entry("VAL_MIR_TUPLE_LITERAL_OUT_OF_RANGE", "ja-JP", "MIR タプルリテラルの参照が範囲外です：{0}"),
        valkyrie_builtin_entry("VAL_MIR_VARIANT_CONSTRUCT_OUT_OF_RANGE", "zh-CN", "MIR 变体构造引用越界：{0}"),
        valkyrie_builtin_entry("VAL_MIR_VARIANT_CONSTRUCT_OUT_OF_RANGE", "en-US", "MIR variant construction reference is out of range: {0}."),
        valkyrie_builtin_entry("VAL_MIR_VARIANT_CONSTRUCT_OUT_OF_RANGE", "ja-JP", "MIR 変異体構築の参照が範囲外です：{0}"),
        valkyrie_builtin_entry("VAL_MIR_VARIANT_TEST_OUT_OF_RANGE", "zh-CN", "MIR 变体判定引用越界：{0}"),
        valkyrie_builtin_entry("VAL_MIR_VARIANT_TEST_OUT_OF_RANGE", "en-US", "MIR variant test reference is out of range: {0}."),
        valkyrie_builtin_entry("VAL_MIR_VARIANT_TEST_OUT_OF_RANGE", "ja-JP", "MIR 変異体判定の参照が範囲外です：{0}"),
        valkyrie_builtin_entry("VAL_MIR_VARIANT_FIELD_OUT_OF_RANGE", "zh-CN", "MIR 变体字段引用越界：{0}"),
        valkyrie_builtin_entry("VAL_MIR_VARIANT_FIELD_OUT_OF_RANGE", "en-US", "MIR variant field reference is out of range: {0}."),
        valkyrie_builtin_entry("VAL_MIR_VARIANT_FIELD_OUT_OF_RANGE", "ja-JP", "MIR 変異体フィールドの参照が範囲外です：{0}"),
        valkyrie_builtin_entry("VAL_MIR_CAST_OUT_OF_RANGE", "zh-CN", "MIR 转换引用越界：{0}"),
        valkyrie_builtin_entry("VAL_MIR_CAST_OUT_OF_RANGE", "en-US", "MIR cast reference is out of range: {0}."),
        valkyrie_builtin_entry("VAL_MIR_CAST_OUT_OF_RANGE", "ja-JP", "MIR 変換の参照が範囲外です：{0}"),
        valkyrie_builtin_entry("VAL_MIR_STORE_LOCAL_OUT_OF_RANGE", "zh-CN", "MIR 局部写入引用越界：{0}"),
        valkyrie_builtin_entry("VAL_MIR_STORE_LOCAL_OUT_OF_RANGE", "en-US", "MIR local store reference is out of range: {0}."),
        valkyrie_builtin_entry("VAL_MIR_STORE_LOCAL_OUT_OF_RANGE", "ja-JP", "MIR ローカル書き込みの参照が範囲外です：{0}"),
        valkyrie_builtin_entry("VAL_MIR_RETURN_OUT_OF_RANGE", "zh-CN", "MIR 返回值引用越界：{0}"),
        valkyrie_builtin_entry("VAL_MIR_RETURN_OUT_OF_RANGE", "en-US", "MIR return value reference is out of range: {0}."),
        valkyrie_builtin_entry("VAL_MIR_RETURN_OUT_OF_RANGE", "ja-JP", "MIR 戻り値の参照が範囲外です：{0}"),
        valkyrie_builtin_entry("VAL_MIR_CONDITION_OUT_OF_RANGE", "zh-CN", "MIR 条件引用越界：{0}"),
        valkyrie_builtin_entry("VAL_MIR_CONDITION_OUT_OF_RANGE", "en-US", "MIR condition reference is out of range: {0}."),
        valkyrie_builtin_entry("VAL_MIR_CONDITION_OUT_OF_RANGE", "ja-JP", "MIR 条件の参照が範囲外です：{0}"),
        valkyrie_builtin_entry("VAL_MIR_MISSING_ENTRY_BLOCK", "zh-CN", "MIR 缺少入口块：{0}"),
        valkyrie_builtin_entry("VAL_MIR_MISSING_ENTRY_BLOCK", "en-US", "MIR is missing the entry block: {0}."),
        valkyrie_builtin_entry("VAL_MIR_MISSING_ENTRY_BLOCK", "ja-JP", "MIR に入口ブロックがありません：{0}"),
        valkyrie_builtin_entry("VAL_MIR_JUMP_TARGET_MISSING", "zh-CN", "MIR 跳转目标块不存在：{0}"),
        valkyrie_builtin_entry("VAL_MIR_JUMP_TARGET_MISSING", "en-US", "MIR jump target block does not exist: {0}."),
        valkyrie_builtin_entry("VAL_MIR_JUMP_TARGET_MISSING", "ja-JP", "MIR のジャンプ先ブロックが存在しません：{0}"),
        valkyrie_builtin_entry("VAL_MIR_COND_BRANCH_TARGET_MISSING", "zh-CN", "MIR 条件分支目标块不存在：{0}"),
        valkyrie_builtin_entry("VAL_MIR_COND_BRANCH_TARGET_MISSING", "en-US", "MIR conditional branch target block does not exist: {0}."),
        valkyrie_builtin_entry("VAL_MIR_COND_BRANCH_TARGET_MISSING", "ja-JP", "MIR の条件分岐先ブロックが存在しません：{0}"),
        valkyrie_builtin_entry("valkyrie.prefer-match", "zh-CN", "同一绑定 {0} 对 {1} 个不同值做互斥判断，建议改用 match"),
        valkyrie_builtin_entry("valkyrie.prefer-match", "en-US", "Binding {0} is compared against {1} distinct values; consider using match."),
        valkyrie_builtin_entry("valkyrie.prefer-match", "ja-JP", "同じバインディング {0} が {1} 個の異なる値と比較されています。match の使用を検討してください。"),
        valkyrie_builtin_entry("valkyrie.raw-flags", "zh-CN", "绑定 {0} 对 {1} 个单比特掩码做裸位测试，建议改用同域 flags 类型"),
        valkyrie_builtin_entry("valkyrie.raw-flags", "en-US", "Binding {0} performs raw bit tests with {1} single-bit masks; consider using a domain flags type."),
        valkyrie_builtin_entry("valkyrie.raw-flags", "ja-JP", "バインディング {0} が {1} 個の単一ビットマスクで生ビットテストを行っています。同ドメインの flags 型を検討してください。"),
        valkyrie_builtin_entry("valkyrie.raw-discriminant", "zh-CN", "绑定 {0} 与 {1} 个裸字面量判别，建议改用领域 enums 或 unite"),
        valkyrie_builtin_entry("valkyrie.raw-discriminant", "en-US", "Binding {0} discriminates with {1} raw literals; consider a domain enums or unite type."),
        valkyrie_builtin_entry("valkyrie.raw-discriminant", "ja-JP", "バインディング {0} が {1} 個の生リテラルで判別しています。ドメインの enums または unite を検討してください。"),
        valkyrie_builtin_entry("legion.lint.file_lines_error", "zh-CN", "文件行数超过上限（错误阈值 {0}）"),
        valkyrie_builtin_entry("legion.lint.file_lines_error", "en-US", "File line count exceeds the error limit ({0})."),
        valkyrie_builtin_entry("legion.lint.file_lines_error", "ja-JP", "ファイル行数がエラー上限（{0}）を超えています。"),
        valkyrie_builtin_entry("legion.lint.file_lines_warning", "zh-CN", "文件行数超过建议上限（警告阈值 {0}）"),
        valkyrie_builtin_entry("legion.lint.file_lines_warning", "en-US", "File line count exceeds the recommended limit (warning threshold {0})."),
        valkyrie_builtin_entry("legion.lint.file_lines_warning", "ja-JP", "ファイル行数が推奨上限（警告しきい値 {0}）を超えています。"),
        valkyrie_builtin_entry("legion.check.read_file_failed", "zh-CN", "错误：无法读取源文件 - {0}"),
        valkyrie_builtin_entry("legion.check.read_file_failed", "en-US", "Error: cannot read source file - {0}."),
        valkyrie_builtin_entry("legion.check.read_file_failed", "ja-JP", "エラー：ソースファイルを読み込めません - {0}"),
        valkyrie_builtin_entry("legion.check.failed", "zh-CN", "检查未通过：存在超出错误阈值的源文件"),
        valkyrie_builtin_entry("legion.check.failed", "en-US", "Check failed: some source files exceed the error line limit."),
        valkyrie_builtin_entry("legion.check.failed", "ja-JP", "チェック失敗：エラー上限を超えるソースファイルがあります。"),
        valkyrie_builtin_entry("legion.check.passed", "zh-CN", "检查通过：{0}（{1} 个源文件）"),
        valkyrie_builtin_entry("legion.check.passed", "en-US", "Check passed: {0} ({1} source files)."),
        valkyrie_builtin_entry("legion.check.passed", "ja-JP", "チェック成功：{0}（{1} 個のソースファイル）"),
        valkyrie_builtin_entry("legion.check.plan_failed", "zh-CN", "错误：生成检查计划失败 - {0}"),
        valkyrie_builtin_entry("legion.check.plan_failed", "en-US", "Error: failed to generate the check plan - {0}"),
        valkyrie_builtin_entry("legion.check.plan_failed", "ja-JP", "エラー：チェック計画の生成に失敗しました - {0}"),
        valkyrie_builtin_entry("legion.check.context_failed", "zh-CN", "错误：生成检查上下文失败 - {0}"),
        valkyrie_builtin_entry("legion.check.context_failed", "en-US", "Error: failed to generate the check context - {0}"),
        valkyrie_builtin_entry("legion.check.context_failed", "ja-JP", "エラー：チェックコンテキストの生成に失敗しました - {0}"),
        valkyrie_builtin_entry("legion.check.parse_project_manifest_failed", "zh-CN", "错误：解析 legion.von 失败 - {0}"),
        valkyrie_builtin_entry("legion.check.parse_project_manifest_failed", "en-US", "Error: failed to parse legion.von - {0}"),
        valkyrie_builtin_entry("legion.check.parse_project_manifest_failed", "ja-JP", "エラー：legion.von の解析に失敗しました - {0}"),
        valkyrie_builtin_entry("legion.check.missing_workspace_manifest", "zh-CN", "错误：找不到 legions.von，无法执行 workspace 检查"),
        valkyrie_builtin_entry("legion.check.missing_workspace_manifest", "en-US", "Error: legions.von not found; cannot run the workspace check."),
        valkyrie_builtin_entry("legion.check.missing_workspace_manifest", "ja-JP", "エラー：legions.von が見つからないため workspace チェックを実行できません。"),
        valkyrie_builtin_entry("legion.check.empty_workspace_members", "zh-CN", "错误：legions.von 中无 members"),
        valkyrie_builtin_entry("legion.check.empty_workspace_members", "en-US", "Error: legions.von has no members."),
        valkyrie_builtin_entry("legion.check.empty_workspace_members", "ja-JP", "エラー：legions.von に members がありません。"),
        valkyrie_builtin_entry("legion.check.parse_workspace_manifest_failed", "zh-CN", "错误：解析 legions.von 失败 - {0}"),
        valkyrie_builtin_entry("legion.check.parse_workspace_manifest_failed", "en-US", "Error: failed to parse legions.von - {0}"),
        valkyrie_builtin_entry("legion.check.parse_workspace_manifest_failed", "ja-JP", "エラー：legions.von の解析に失敗しました - {0}"),
        valkyrie_builtin_entry("legion.check.missing_manifest", "zh-CN", "错误：找不到项目清单，请确认目录中存在 legion.von 或 legions.von"),
        valkyrie_builtin_entry("legion.check.missing_manifest", "en-US", "Error: project manifest not found; ensure legion.von or legions.von exists in the directory."),
        valkyrie_builtin_entry("legion.check.missing_manifest", "ja-JP", "エラー：プロジェクトマニフェストが見つかりません。ディレクトリに legion.von または legions.von があるか確認してください。"),
        valkyrie_builtin_entry("legion.check.completed", "zh-CN", "检查完成"),
        valkyrie_builtin_entry("legion.check.completed", "en-US", "Check completed."),
        valkyrie_builtin_entry("legion.check.completed", "ja-JP", "チェック完了"),
        valkyrie_builtin_entry("legion.pkg.install_failed", "zh-CN", "安装失败: {0}"),
        valkyrie_builtin_entry("legion.pkg.install_failed", "en-US", "Install failed: {0}"),
        valkyrie_builtin_entry("legion.pkg.install_failed", "ja-JP", "インストール失敗：{0}"),
        valkyrie_builtin_entry("legion.pkg.installed", "zh-CN", "已安装 {0}@{1}"),
        valkyrie_builtin_entry("legion.pkg.installed", "en-US", "Installed {0}@{1}"),
        valkyrie_builtin_entry("legion.pkg.installed", "ja-JP", "インストール済み：{0}@{1}"),
        valkyrie_builtin_entry("legion.pkg.dependencies_install_failed", "zh-CN", "依赖安装失败: {0}"),
        valkyrie_builtin_entry("legion.pkg.dependencies_install_failed", "en-US", "Dependency install failed: {0}"),
        valkyrie_builtin_entry("legion.pkg.dependencies_install_failed", "ja-JP", "依存関係のインストール失敗：{0}"),
        valkyrie_builtin_entry("legion.pkg.no_dependencies", "zh-CN", "没有需要安装的依赖"),
        valkyrie_builtin_entry("legion.pkg.no_dependencies", "en-US", "No dependencies to install."),
        valkyrie_builtin_entry("legion.pkg.no_dependencies", "ja-JP", "インストールが必要な依存関係はありません。"),
        valkyrie_builtin_entry("legion.pkg.dependencies_installed", "zh-CN", "依赖安装完成"),
        valkyrie_builtin_entry("legion.pkg.dependencies_installed", "en-US", "Dependencies installed."),
        valkyrie_builtin_entry("legion.pkg.dependencies_installed", "ja-JP", "依存関係のインストール完了"),
        valkyrie_builtin_entry("legion.pkg.remove_requires_name", "zh-CN", "错误：请指定要移除的包名"),
        valkyrie_builtin_entry("legion.pkg.remove_requires_name", "en-US", "Error: specify the package name to remove."),
        valkyrie_builtin_entry("legion.pkg.remove_requires_name", "ja-JP", "エラー：削除するパッケージ名を指定してください。"),
        valkyrie_builtin_entry("legion.pkg.removed", "zh-CN", "已移除依赖 {0}"),
        valkyrie_builtin_entry("legion.pkg.removed", "en-US", "Removed dependency {0}."),
        valkyrie_builtin_entry("legion.pkg.removed", "ja-JP", "依存関係を削除しました：{0}"),
        valkyrie_builtin_entry("legion.pkg.update_requires_name", "zh-CN", "错误：请指定要更新的包名"),
        valkyrie_builtin_entry("legion.pkg.update_requires_name", "en-US", "Error: specify the package name to update."),
        valkyrie_builtin_entry("legion.pkg.update_requires_name", "ja-JP", "エラー：更新するパッケージ名を指定してください。"),
        valkyrie_builtin_entry("legion.pkg.update_failed", "zh-CN", "更新失败: {0}"),
        valkyrie_builtin_entry("legion.pkg.update_failed", "en-US", "Update failed: {0}"),
        valkyrie_builtin_entry("legion.pkg.update_failed", "ja-JP", "更新失敗：{0}"),
        valkyrie_builtin_entry("legion.pkg.updated", "zh-CN", "已更新 {0}@{1}"),
        valkyrie_builtin_entry("legion.pkg.updated", "en-US", "Updated {0}@{1}"),
        valkyrie_builtin_entry("legion.pkg.updated", "ja-JP", "更新済み：{0}@{1}"),
        valkyrie_builtin_entry("legion.pkg.no_match", "zh-CN", "未找到匹配包"),
        valkyrie_builtin_entry("legion.pkg.no_match", "en-US", "No matching package found."),
        valkyrie_builtin_entry("legion.pkg.no_match", "ja-JP", "一致するパッケージが見つかりません。"),
        valkyrie_builtin_entry("legion.pkg.info_requires_name", "zh-CN", "错误：请指定包名"),
        valkyrie_builtin_entry("legion.pkg.info_requires_name", "en-US", "Error: specify a package name."),
        valkyrie_builtin_entry("legion.pkg.info_requires_name", "ja-JP", "エラー：パッケージ名を指定してください。"),
        valkyrie_builtin_entry("legion.pkg.query_failed", "zh-CN", "查询失败: {0}"),
        valkyrie_builtin_entry("legion.pkg.query_failed", "en-US", "Query failed: {0}"),
        valkyrie_builtin_entry("legion.pkg.query_failed", "ja-JP", "照会失敗：{0}"),
        valkyrie_builtin_entry("legion.vendor.usage", "zh-CN", "用法：legion vendor login|logout|list|whoami"),
        valkyrie_builtin_entry("legion.vendor.usage", "en-US", "Usage: legion vendor login|logout|list|whoami"),
        valkyrie_builtin_entry("legion.vendor.usage", "ja-JP", "使用方法：legion vendor login|logout|list|whoami"),
        valkyrie_builtin_entry("legion.vendor.logged_in", "zh-CN", "已登录 {0} 为 {1}"),
        valkyrie_builtin_entry("legion.vendor.logged_in", "en-US", "Logged in to {0} as {1}."),
        valkyrie_builtin_entry("legion.vendor.logged_in", "ja-JP", "{0} に {1} としてログインしました。"),
        valkyrie_builtin_entry("legion.vendor.login_failed", "zh-CN", "登录失败: {0}"),
        valkyrie_builtin_entry("legion.vendor.login_failed", "en-US", "Login failed: {0}"),
        valkyrie_builtin_entry("legion.vendor.login_failed", "ja-JP", "ログイン失敗：{0}"),
        valkyrie_builtin_entry("legion.vendor.unknown_subcommand", "zh-CN", "未知 vendor 子命令：{0}"),
        valkyrie_builtin_entry("legion.vendor.unknown_subcommand", "en-US", "Unknown vendor subcommand: {0}."),
        valkyrie_builtin_entry("legion.vendor.unknown_subcommand", "ja-JP", "未知の vendor サブコマンド：{0}")
    ]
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
