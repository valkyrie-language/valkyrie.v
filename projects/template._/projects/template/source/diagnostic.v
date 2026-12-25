namespace template;

using std.diagnostic::{Diagnostic, Severity, Span, Error, new_span};

# template 包唯一诊断码表：变体决定稳定 code、严重度与展示文案。
# 同一 code 的不同文案拆为独立变体；运行期拼接的文案以 `detail` 载荷承载。
unite TemplateDiagnostic {
    RenderMaxDepthExceededNodes
    RenderUnassembledExtends
    RenderUnassembledSuper
    RenderUnassembledImport
    RenderBrokenNodeMissing
    RenderBrokenNodePoison
    RenderInvalidIterable
    RenderInvalidIncludePath
    RenderIncludeWithNotObject
    RenderIncludeCycle
    RenderUnresolvedInclude
    RenderPartialSourceNotObject
    [constructor]
    RenderMissingParameterPartial { detail: utf8 }
    [constructor]
    RenderUnknownParameterPartial { detail: utf8 }
    RenderBrokenExpressionCallTarget
    [constructor]
    RenderMissingParameterMacro { detail: utf8 }
    RenderUnknownParameterMacroArity
    [constructor]
    RenderUnknownMacro { detail: utf8 }
    RenderInvalidMacroCall
    RenderNumberFraction
    RenderCallerUnavailable
    RenderCallerArity
    RenderMaxDepthExceededEvaluation
    RenderBrokenExpressionHandle
    RenderUndefinedVariable
    RenderBrokenExpressionMissing
    RenderBrokenExpressionPoison
    RenderMemberCall
    AssembleExtendsCycle
    AssembleImportWithoutCatalog
    AssembleBrokenExtends
    AssembleExtendsNotLiteral
    AssembleSuperWithoutParent
    AssembleBrokenImport
    [constructor]
    AssembleUnknownImport { detail: utf8 }
    AssembleImportNotLiteral
    FilterUnknown
    FilterArity
    FilterUnknownFunction
    FilterFunctionArity
    FilterUnknownTest
    FilterTestArity
    LoaderInvalidRefEmpty
    LoaderInvalidRefCanonical
    [constructor]
    LoaderUnknownScheme { detail: utf8 }
    LoaderRelativeEscapeRoot
    LoaderRelativeWithoutFrom
    [constructor]
    LoaderTemplateNotFound { detail: utf8 }
    [constructor]
    LoaderHostCapability { detail: utf8 }
}

micro template_diagnostic_code(kind: TemplateDiagnostic) -> utf8 {
    match kind {
        case RenderMaxDepthExceededNodes: "template.render.max_depth_exceeded"
        case RenderUnassembledExtends: "template.render.unassembled_extends"
        case RenderUnassembledSuper: "template.render.unassembled_super"
        case RenderUnassembledImport: "template.render.unassembled_import"
        case RenderBrokenNodeMissing: "template.render.broken_node"
        case RenderBrokenNodePoison: "template.render.broken_node"
        case RenderInvalidIterable: "template.render.invalid_iterable"
        case RenderInvalidIncludePath: "template.render.invalid_include_path"
        case RenderIncludeWithNotObject: "template.render.context_not_object"
        case RenderIncludeCycle: "template.render.include_cycle"
        case RenderUnresolvedInclude: "template.render.unresolved_include"
        case RenderPartialSourceNotObject: "template.render.context_not_object"
        case RenderMissingParameterPartial(_): "template.render.missing_parameter"
        case RenderUnknownParameterPartial(_): "template.render.unknown_parameter"
        case RenderBrokenExpressionCallTarget: "template.render.broken_expression"
        case RenderMissingParameterMacro(_): "template.render.missing_parameter"
        case RenderUnknownParameterMacroArity: "template.render.unknown_parameter"
        case RenderUnknownMacro(_): "template.render.unknown_macro"
        case RenderInvalidMacroCall: "template.render.invalid_macro_call"
        case RenderNumberFraction: "template.render.number_fraction"
        case RenderCallerUnavailable: "template.render.caller_unavailable"
        case RenderCallerArity: "template.render.caller_arity"
        case RenderMaxDepthExceededEvaluation: "template.render.max_depth_exceeded"
        case RenderBrokenExpressionHandle: "template.render.broken_expression"
        case RenderUndefinedVariable: "template.render.undefined_variable"
        case RenderBrokenExpressionMissing: "template.render.broken_expression"
        case RenderBrokenExpressionPoison: "template.render.broken_expression"
        case RenderMemberCall: "template.render.member_call"
        case AssembleExtendsCycle: "template.assemble.extends_cycle"
        case AssembleImportWithoutCatalog: "template.assemble.import_without_catalog"
        case AssembleBrokenExtends: "template.assemble.broken_extends"
        case AssembleExtendsNotLiteral: "template.assemble.extends_not_literal"
        case AssembleSuperWithoutParent: "template.assemble.super_without_parent"
        case AssembleBrokenImport: "template.assemble.broken_import"
        case AssembleUnknownImport(_): "template.assemble.unknown_import"
        case AssembleImportNotLiteral: "template.assemble.import_not_literal"
        case FilterUnknown: "template.render.unknown_filter"
        case FilterArity: "template.render.filter_arity"
        case FilterUnknownFunction: "template.render.unknown_function"
        case FilterFunctionArity: "template.render.function_arity"
        case FilterUnknownTest: "template.render.unknown_test"
        case FilterTestArity: "template.render.test_arity"
        case LoaderInvalidRefEmpty: "template.loader.invalid_ref"
        case LoaderInvalidRefCanonical: "template.loader.invalid_ref"
        case LoaderUnknownScheme(_): "template.loader.unknown_scheme"
        case LoaderRelativeEscapeRoot: "template.loader.relative_escape_root"
        case LoaderRelativeWithoutFrom: "template.loader.relative_without_from"
        case LoaderTemplateNotFound(_): "template.loader.template_not_found"
        case LoaderHostCapability(_): "template.loader.host_capability"
    }
}

micro template_diagnostic_severity(kind: TemplateDiagnostic) -> Severity {
    match kind {
        case RenderMaxDepthExceededNodes: Error
        case RenderUnassembledExtends: Error
        case RenderUnassembledSuper: Error
        case RenderUnassembledImport: Error
        case RenderBrokenNodeMissing: Error
        case RenderBrokenNodePoison: Error
        case RenderInvalidIterable: Error
        case RenderInvalidIncludePath: Error
        case RenderIncludeWithNotObject: Error
        case RenderIncludeCycle: Error
        case RenderUnresolvedInclude: Error
        case RenderPartialSourceNotObject: Error
        case RenderMissingParameterPartial(_): Error
        case RenderUnknownParameterPartial(_): Error
        case RenderBrokenExpressionCallTarget: Error
        case RenderMissingParameterMacro(_): Error
        case RenderUnknownParameterMacroArity: Error
        case RenderUnknownMacro(_): Error
        case RenderInvalidMacroCall: Error
        case RenderNumberFraction: Error
        case RenderCallerUnavailable: Error
        case RenderCallerArity: Error
        case RenderMaxDepthExceededEvaluation: Error
        case RenderBrokenExpressionHandle: Error
        case RenderUndefinedVariable: Error
        case RenderBrokenExpressionMissing: Error
        case RenderBrokenExpressionPoison: Error
        case RenderMemberCall: Error
        case AssembleExtendsCycle: Error
        case AssembleImportWithoutCatalog: Error
        case AssembleBrokenExtends: Error
        case AssembleExtendsNotLiteral: Error
        case AssembleSuperWithoutParent: Error
        case AssembleBrokenImport: Error
        case AssembleUnknownImport(_): Error
        case AssembleImportNotLiteral: Error
        case FilterUnknown: Error
        case FilterArity: Error
        case FilterUnknownFunction: Error
        case FilterFunctionArity: Error
        case FilterUnknownTest: Error
        case FilterTestArity: Error
        case LoaderInvalidRefEmpty: Error
        case LoaderInvalidRefCanonical: Error
        case LoaderUnknownScheme(_): Error
        case LoaderRelativeEscapeRoot: Error
        case LoaderRelativeWithoutFrom: Error
        case LoaderTemplateNotFound(_): Error
        case LoaderHostCapability(_): Error
    }
}

micro template_diagnostic_message(kind: TemplateDiagnostic) -> utf8 {
    match kind {
        case RenderMaxDepthExceededNodes: "渲染嵌套深度超限"
        case RenderUnassembledExtends: "extends 未经装配展开"
        case RenderUnassembledSuper: "super 未经装配展开"
        case RenderUnassembledImport: "import 未经装配登记"
        case RenderBrokenNodeMissing: "渲染遇到缺席占位节点"
        case RenderBrokenNodePoison: "渲染遇到污染节点"
        case RenderInvalidIterable: "loop 的 iterable 必须是数组"
        case RenderInvalidIncludePath: "include 路径必须求值为文本"
        case RenderIncludeWithNotObject: "include 的 with 必须是对象或 null"
        case RenderIncludeCycle: "include 存在循环"
        case RenderUnresolvedInclude: "include 目标未经装配入运行时"
        case RenderPartialSourceNotObject: "partial 绑定源必须是对象或 null"
        case RenderMissingParameterPartial(payload): payload
        case RenderUnknownParameterPartial(payload): payload
        case RenderBrokenExpressionCallTarget: "调用目标句柄越界"
        case RenderMissingParameterMacro(payload): payload
        case RenderUnknownParameterMacroArity: "宏实参多于参数"
        case RenderUnknownMacro(payload): payload
        case RenderInvalidMacroCall: "call 目标必须是 `name(args)` 形的宏调用"
        case RenderNumberFraction: "非整数/非有限数字的字符串化当前未支持"
        case RenderCallerUnavailable: "`caller` 只在带块宏调用内可用"
        case RenderCallerArity: "`caller` 实参与 caller 参数数量不符"
        case RenderMaxDepthExceededEvaluation: "表达式求值深度超限"
        case RenderBrokenExpressionHandle: "表达式句柄越界"
        case RenderUndefinedVariable: "未定义的标识符"
        case RenderBrokenExpressionMissing: "求值遇到缺席占位表达式"
        case RenderBrokenExpressionPoison: "求值遇到污染表达式"
        case RenderMemberCall: "只接受裸标识符调用，成员调用一律拒绝"
        case AssembleExtendsCycle: "模板继承链存在循环"
        case AssembleImportWithoutCatalog: "无模板目录，`from`/`import` 不可解析"
        case AssembleBrokenExtends: "extends 表达式句柄越界"
        case AssembleExtendsNotLiteral: "extends 路径必须是字符串字面量"
        case AssembleSuperWithoutParent: "`super` 没有可引用的父版本块"
        case AssembleBrokenImport: "import 路径句柄越界"
        case AssembleUnknownImport(payload): payload
        case AssembleImportNotLiteral: "import 路径必须是字符串字面量"
        case FilterUnknown: "未知过滤器"
        case FilterArity: "过滤器参数个数越界"
        case FilterUnknownFunction: "未知函数"
        case FilterFunctionArity: "函数参数个数越界"
        case FilterUnknownTest: "未知测试"
        case FilterTestArity: "内置测试不接受参数"
        case LoaderInvalidRefEmpty: "模板引用为空"
        case LoaderInvalidRefCanonical: "基准模板规范 id 形态非法"
        case LoaderUnknownScheme(payload): payload
        case LoaderRelativeEscapeRoot: "模板引用越过根"
        case LoaderRelativeWithoutFrom: "相对模板引用缺少基准模板"
        case LoaderTemplateNotFound(payload): payload
        case LoaderHostCapability(payload): payload
    }
}

micro template_diagnostic(kind: TemplateDiagnostic, span: Span) -> Diagnostic {
    return Diagnostic {
        code: template_diagnostic_code(kind),
        severity: template_diagnostic_severity(kind),
        message: template_diagnostic_message(kind),
        span: span,
        related: new_span(0, 0)
    }
}

micro template_diagnostic_related(kind: TemplateDiagnostic, span: Span, related: Span) -> Diagnostic {
    return Diagnostic {
        code: template_diagnostic_code(kind),
        severity: template_diagnostic_severity(kind),
        message: template_diagnostic_message(kind),
        span: span,
        related: related
    }
}

# ── 诊断记录（合同 §9.4）──
# 外层资源身份 + std.diagnostic.Diagnostic（code / severity / message / span）。
# TemplateDiagnostic unite 继续是诊断码唯一 owner；新增码先进本表。
# span 保持字节偏移语义（std.diagnostic.Span 半开区间），本层不解释单位。
structure TemplateDiagnosticRecord {
    resource: TemplateResourceId
    diagnostic: Diagnostic
}

micro template_diagnostic_record(resource: TemplateResourceId, diagnostic: Diagnostic) -> TemplateDiagnosticRecord {
    return TemplateDiagnosticRecord { resource: resource, diagnostic: diagnostic }
}

# 诊断记录列表载体：渲染 / 装配报告可携带资源身份归因后的诊断记录。
# 旧 `template_render` / `template_render_catalog` 返回形状保持不变；本报告 API
# 为过渡载体（blocked）：资源身份归因端到端接入求值栈待 provider 回路可用后收口。
structure TemplateDiagnosticReport {
    records: [TemplateDiagnosticRecord]
}

micro template_diagnostic_report(records: [TemplateDiagnosticRecord]) -> TemplateDiagnosticReport {
    return TemplateDiagnosticReport { records: records }
}
