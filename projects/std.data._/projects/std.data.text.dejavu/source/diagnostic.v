namespace std.data.text.dejavu;

using std.diagnostic::{Diagnostic, Severity, Span, Error, Warning, new_span};

# dejavu（模板文本）包唯一诊断码表：变体决定稳定 code、严重度与展示文案。
# 同一 code 的不同文案拆为独立变体；运行期文案以 `detail` 载荷承载。
unite DejavuDiagnostic {
    LexUnclosedComment
    LexUnclosedString
    LexSinglePipe
    LexIllegalCodePoint
    LexBinarySource
    BuildMissingExpressionInterpolation
    BuildMissingExpressionExtends
    BuildMissingExpressionInclude
    BuildMissingExpressionCall
    BuildMissingExpressionFrom
    BuildDuplicateParameterCaller
    BuildDuplicateParameter
    BuildCallerReserved
    BuildMaxDepthExceeded
    BuildUnexpectedNode
    BuildUnexpectedToken
    BuildMissingOperator
    BuildMissingFilter
    BuildDuplicateKey
    BuildBinarySource
    ParseBlockRequiresNameContent
    ParseBlockRequiresNameExactly
    ParseCallRequiresMacro
    ParseCallerParamDefault
    ParseCloserTrimMarker
    ParseControlOutsideLoop
    ParseDefaultMustBeLiteral
    ParseEmptyCodeTag
    ParseExpectedFilterName
    ParseExpectedPropertyName
    ParseExpectedTestName
    ParseExtendsTrimMarker
    ParseFromAsRequiresName
    ParseFromRequiresImport
    ParseFromRequiresNameIdentifier
    ParseFromRequiresNameAfterComma
    ParseFromRequiresPath
    ParseIncludeRequiresPath
    ParseIncludeWithRequiresExpression
    ParseIncludeWithoutRequiresContext
    ParseLoopRequiresIn
    ParseLoopRequiresItem
    ParseMacroRequiresName
    ParseMacroRequiresParentheses
    ParseMaxDepthExceeded
    ParseMissingEndBlock
    ParseMissingEndCall
    ParseMissingEndIf
    ParseMissingEndLoop
    ParseMissingEndMacro
    ParseMissingEndPartial
    ParsePartialNested
    ParsePartialRequiresParameter
    ParseSuperOutsideBlock
    ParseTrailingInputAfterExpression
    ParseTrailingInputAfterCall
    ParseTrailingInputAfterInclude
    ParseUnclosedCodeTag
    ParseUnclosedExpressionParameters
    ParseUnclosedExpressionObject
    ParseUnclosedExpressionGrouping
    ParseUnclosedExpressionIndex
    ParseUnclosedExpressionCallerParameters
    ParseUnclosedExpressionMacroParameters
    ParseUnexpectedTokenAfterElse
    ParseUnexpectedTokenAfterSuper
    ParseUnexpectedTokenCompareOperand
    ParseUnexpectedTokenAfterCloser
    ParseUnexpectedTokenExpression
    ParseUnexpectedTokenParameterList
    ParseUnexpectedTokenImportList
    ParseUnexpectedTokenObjectKeyColon
    ParseUnexpectedTokenObjectKey
    ParseUnexpectedTokenBinaryOperand
    ParseUnexpectedTokenIllegal
    ParseUnexpectedTokenParenEmpty
    ParseUnexpectedTokenColonParams
    ParseUnexpectedTokenCloserNotAtStart
    ParseUnexpectedTokenMissingExpression
    ParseUnexpectedTokenMissingObjectValue
    ParseUnexpectedTokenIndexExpression
    ParseUnexpectedTokenUnaryOperand
    ParseUnexpectedTokenAfterBreakContinue
    ParseUnexpectedTokenCallerBareIdentifier
    ParseUnmatchedCloser
    [constructor]
    ParseUnsupportedStatement { detail: utf8 }
}

micro dejavu_diagnostic_code(kind: DejavuDiagnostic) -> utf8 {
    match kind {
        case LexUnclosedComment: "template.lex.unclosed_comment"
        case LexUnclosedString: "template.lex.unclosed_string"
        case LexSinglePipe: "template.lex.single_pipe"
        case LexIllegalCodePoint: "template.lex.illegal_code_point"
        case LexBinarySource: "template.lex.binary_source"
        case BuildMissingExpressionInterpolation: "template.build.missing_expression"
        case BuildMissingExpressionExtends: "template.build.missing_expression"
        case BuildMissingExpressionInclude: "template.build.missing_expression"
        case BuildMissingExpressionCall: "template.build.missing_expression"
        case BuildMissingExpressionFrom: "template.build.missing_expression"
        case BuildDuplicateParameterCaller: "template.build.duplicate_parameter"
        case BuildDuplicateParameter: "template.build.duplicate_parameter"
        case BuildCallerReserved: "template.build.caller_reserved"
        case BuildMaxDepthExceeded: "template.build.max_depth_exceeded"
        case BuildUnexpectedNode: "template.build.unexpected_node"
        case BuildUnexpectedToken: "template.build.unexpected_token"
        case BuildMissingOperator: "template.build.missing_operator"
        case BuildMissingFilter: "template.build.missing_filter"
        case BuildDuplicateKey: "template.build.duplicate_key"
        case BuildBinarySource: "template.build.binary_source"
        case ParseBlockRequiresNameContent: "template.parse.block_requires_name"
        case ParseBlockRequiresNameExactly: "template.parse.block_requires_name"
        case ParseCallRequiresMacro: "template.parse.call_requires_macro"
        case ParseCallerParamDefault: "template.parse.caller_param_default"
        case ParseCloserTrimMarker: "template.parse.closer_trim_marker"
        case ParseControlOutsideLoop: "template.parse.control_outside_loop"
        case ParseDefaultMustBeLiteral: "template.parse.default_must_be_literal"
        case ParseEmptyCodeTag: "template.parse.empty_code_tag"
        case ParseExpectedFilterName: "template.parse.expected_filter_name"
        case ParseExpectedPropertyName: "template.parse.expected_property_name"
        case ParseExpectedTestName: "template.parse.expected_test_name"
        case ParseExtendsTrimMarker: "template.parse.extends_trim_marker"
        case ParseFromAsRequiresName: "template.parse.from_as_requires_name"
        case ParseFromRequiresImport: "template.parse.from_requires_import"
        case ParseFromRequiresNameIdentifier: "template.parse.from_requires_name"
        case ParseFromRequiresNameAfterComma: "template.parse.from_requires_name"
        case ParseFromRequiresPath: "template.parse.from_requires_path"
        case ParseIncludeRequiresPath: "template.parse.include_requires_path"
        case ParseIncludeWithRequiresExpression: "template.parse.include_with_requires_expression"
        case ParseIncludeWithoutRequiresContext: "template.parse.include_without_requires_context"
        case ParseLoopRequiresIn: "template.parse.loop_requires_in"
        case ParseLoopRequiresItem: "template.parse.loop_requires_item"
        case ParseMacroRequiresName: "template.parse.macro_requires_name"
        case ParseMacroRequiresParentheses: "template.parse.macro_requires_parentheses"
        case ParseMaxDepthExceeded: "template.parse.max_depth_exceeded"
        case ParseMissingEndBlock: "template.parse.missing_end_block"
        case ParseMissingEndCall: "template.parse.missing_end_call"
        case ParseMissingEndIf: "template.parse.missing_end_if"
        case ParseMissingEndLoop: "template.parse.missing_end_loop"
        case ParseMissingEndMacro: "template.parse.missing_end_macro"
        case ParseMissingEndPartial: "template.parse.missing_end_partial"
        case ParsePartialNested: "template.parse.partial_nested"
        case ParsePartialRequiresParameter: "template.parse.partial_requires_parameter"
        case ParseSuperOutsideBlock: "template.parse.super_outside_block"
        case ParseTrailingInputAfterExpression: "template.parse.trailing_input"
        case ParseTrailingInputAfterCall: "template.parse.trailing_input"
        case ParseTrailingInputAfterInclude: "template.parse.trailing_input"
        case ParseUnclosedCodeTag: "template.parse.unclosed_code_tag"
        case ParseUnclosedExpressionParameters: "template.parse.unclosed_expression"
        case ParseUnclosedExpressionObject: "template.parse.unclosed_expression"
        case ParseUnclosedExpressionGrouping: "template.parse.unclosed_expression"
        case ParseUnclosedExpressionIndex: "template.parse.unclosed_expression"
        case ParseUnclosedExpressionCallerParameters: "template.parse.unclosed_expression"
        case ParseUnclosedExpressionMacroParameters: "template.parse.unclosed_expression"
        case ParseUnexpectedTokenAfterElse: "template.parse.unexpected_token"
        case ParseUnexpectedTokenAfterSuper: "template.parse.unexpected_token"
        case ParseUnexpectedTokenCompareOperand: "template.parse.unexpected_token"
        case ParseUnexpectedTokenAfterCloser: "template.parse.unexpected_token"
        case ParseUnexpectedTokenExpression: "template.parse.unexpected_token"
        case ParseUnexpectedTokenParameterList: "template.parse.unexpected_token"
        case ParseUnexpectedTokenImportList: "template.parse.unexpected_token"
        case ParseUnexpectedTokenObjectKeyColon: "template.parse.unexpected_token"
        case ParseUnexpectedTokenObjectKey: "template.parse.unexpected_token"
        case ParseUnexpectedTokenBinaryOperand: "template.parse.unexpected_token"
        case ParseUnexpectedTokenIllegal: "template.parse.unexpected_token"
        case ParseUnexpectedTokenParenEmpty: "template.parse.unexpected_token"
        case ParseUnexpectedTokenColonParams: "template.parse.unexpected_token"
        case ParseUnexpectedTokenCloserNotAtStart: "template.parse.unexpected_token"
        case ParseUnexpectedTokenMissingExpression: "template.parse.unexpected_token"
        case ParseUnexpectedTokenMissingObjectValue: "template.parse.unexpected_token"
        case ParseUnexpectedTokenIndexExpression: "template.parse.unexpected_token"
        case ParseUnexpectedTokenUnaryOperand: "template.parse.unexpected_token"
        case ParseUnexpectedTokenAfterBreakContinue: "template.parse.unexpected_token"
        case ParseUnexpectedTokenCallerBareIdentifier: "template.parse.unexpected_token"
        case ParseUnmatchedCloser: "template.parse.unmatched_closer"
        case ParseUnsupportedStatement(_): "template.parse.unsupported_statement"
    }
}

micro dejavu_diagnostic_severity(kind: DejavuDiagnostic) -> Severity {
    match kind {
        case LexUnclosedComment: Error
        case LexUnclosedString: Warning
        case LexSinglePipe: Warning
        case LexIllegalCodePoint: Warning
        case LexBinarySource: Error
        case BuildMissingExpressionInterpolation: Error
        case BuildMissingExpressionExtends: Error
        case BuildMissingExpressionInclude: Error
        case BuildMissingExpressionCall: Error
        case BuildMissingExpressionFrom: Error
        case BuildDuplicateParameterCaller: Error
        case BuildDuplicateParameter: Error
        case BuildCallerReserved: Error
        case BuildMaxDepthExceeded: Error
        case BuildUnexpectedNode: Error
        case BuildUnexpectedToken: Error
        case BuildMissingOperator: Error
        case BuildMissingFilter: Error
        case BuildDuplicateKey: Error
        case BuildBinarySource: Error
        case ParseBlockRequiresNameContent: Error
        case ParseBlockRequiresNameExactly: Error
        case ParseCallRequiresMacro: Error
        case ParseCallerParamDefault: Error
        case ParseCloserTrimMarker: Error
        case ParseControlOutsideLoop: Error
        case ParseDefaultMustBeLiteral: Error
        case ParseEmptyCodeTag: Error
        case ParseExpectedFilterName: Error
        case ParseExpectedPropertyName: Error
        case ParseExpectedTestName: Error
        case ParseExtendsTrimMarker: Error
        case ParseFromAsRequiresName: Error
        case ParseFromRequiresImport: Error
        case ParseFromRequiresNameIdentifier: Error
        case ParseFromRequiresNameAfterComma: Error
        case ParseFromRequiresPath: Error
        case ParseIncludeRequiresPath: Error
        case ParseIncludeWithRequiresExpression: Error
        case ParseIncludeWithoutRequiresContext: Error
        case ParseLoopRequiresIn: Error
        case ParseLoopRequiresItem: Error
        case ParseMacroRequiresName: Error
        case ParseMacroRequiresParentheses: Error
        case ParseMaxDepthExceeded: Error
        case ParseMissingEndBlock: Error
        case ParseMissingEndCall: Error
        case ParseMissingEndIf: Error
        case ParseMissingEndLoop: Error
        case ParseMissingEndMacro: Error
        case ParseMissingEndPartial: Error
        case ParsePartialNested: Error
        case ParsePartialRequiresParameter: Error
        case ParseSuperOutsideBlock: Error
        case ParseTrailingInputAfterExpression: Error
        case ParseTrailingInputAfterCall: Error
        case ParseTrailingInputAfterInclude: Error
        case ParseUnclosedCodeTag: Error
        case ParseUnclosedExpressionParameters: Error
        case ParseUnclosedExpressionObject: Error
        case ParseUnclosedExpressionGrouping: Error
        case ParseUnclosedExpressionIndex: Error
        case ParseUnclosedExpressionCallerParameters: Error
        case ParseUnclosedExpressionMacroParameters: Error
        case ParseUnexpectedTokenAfterElse: Error
        case ParseUnexpectedTokenAfterSuper: Error
        case ParseUnexpectedTokenCompareOperand: Error
        case ParseUnexpectedTokenAfterCloser: Error
        case ParseUnexpectedTokenExpression: Error
        case ParseUnexpectedTokenParameterList: Error
        case ParseUnexpectedTokenImportList: Error
        case ParseUnexpectedTokenObjectKeyColon: Error
        case ParseUnexpectedTokenObjectKey: Error
        case ParseUnexpectedTokenBinaryOperand: Error
        case ParseUnexpectedTokenIllegal: Error
        case ParseUnexpectedTokenParenEmpty: Error
        case ParseUnexpectedTokenColonParams: Error
        case ParseUnexpectedTokenCloserNotAtStart: Error
        case ParseUnexpectedTokenMissingExpression: Error
        case ParseUnexpectedTokenMissingObjectValue: Error
        case ParseUnexpectedTokenIndexExpression: Error
        case ParseUnexpectedTokenUnaryOperand: Error
        case ParseUnexpectedTokenAfterBreakContinue: Error
        case ParseUnexpectedTokenCallerBareIdentifier: Error
        case ParseUnmatchedCloser: Error
        case ParseUnsupportedStatement(_): Error
    }
}

micro dejavu_diagnostic_message(kind: DejavuDiagnostic) -> utf8 {
    match kind {
        case LexUnclosedComment: "注释定界 `<#` 未闭合"
        case LexUnclosedString: "字符串字面量未闭合"
        case LexSinglePipe: "单独的 `|` 不是管道，管道写作 `|>`"
        case LexIllegalCodePoint: "代码区内无法识别的码位"
        case LexBinarySource: "模板是文本格式，不接受字节源"
        case BuildMissingExpressionInterpolation: "插值缺少表达式子树"
        case BuildMissingExpressionExtends: "extends 缺少父模板表达式"
        case BuildMissingExpressionInclude: "include 缺少路径表达式"
        case BuildMissingExpressionCall: "call 缺少宏调用表达式"
        case BuildMissingExpressionFrom: "`from` 缺少路径"
        case BuildDuplicateParameterCaller: "caller 参数名重复"
        case BuildDuplicateParameter: "参数名重复"
        case BuildCallerReserved: "`caller` 为保留名，不可用作参数"
        case BuildMaxDepthExceeded: "表达式嵌套深度超限"
        case BuildUnexpectedNode: "表达式位出现非表达式节点"
        case BuildUnexpectedToken: "表达式位的意外 token"
        case BuildMissingOperator: "二元表达式缺少运算符"
        case BuildMissingFilter: "管道缺少过滤器名"
        case BuildDuplicateKey: "对象字面量键重复"
        case BuildBinarySource: "模板是文本格式，不接受字节源"
        case ParseBlockRequiresNameContent: "block 名称后不接受其他内容"
        case ParseBlockRequiresNameExactly: "block 需要恰好一个名称标识符"
        case ParseCallRequiresMacro: "call 需要 `name(args)` 形的宏调用"
        case ParseCallerParamDefault: "caller 参数不允许默认值"
        case ParseCloserTrimMarker: "闭合标记禁止携带 trim marker"
        case ParseControlOutsideLoop: "break/continue 只可用于同一词法单元内的 loop"
        case ParseDefaultMustBeLiteral: "参数默认值只许字面量"
        case ParseEmptyCodeTag: "标签内缺少表达式"
        case ParseExpectedFilterName: "管道后需要过滤器名"
        case ParseExpectedPropertyName: "`.` 后需要属性名"
        case ParseExpectedTestName: "`is` 后需要测试名"
        case ParseExtendsTrimMarker: "`extends` 只允许左侧 trim marker"
        case ParseFromAsRequiresName: "`as` 需要本地名"
        case ParseFromRequiresImport: "`from` 后需要 `import`"
        case ParseFromRequiresNameIdentifier: "导入名列表需要标识符"
        case ParseFromRequiresNameAfterComma: "逗号后需要标识符"
        case ParseFromRequiresPath: "`from` 需要字符串路径"
        case ParseIncludeRequiresPath: "include 需要路径表达式"
        case ParseIncludeWithRequiresExpression: "`with` 需要上下文表达式"
        case ParseIncludeWithoutRequiresContext: "`without` 需要 `context`"
        case ParseLoopRequiresIn: "loop 需要 `item in iterable`"
        case ParseLoopRequiresItem: "loop 需要 item 标识符"
        case ParseMacroRequiresName: "macro 需要名称标识符"
        case ParseMacroRequiresParentheses: "macro 参数必须写在括号内"
        case ParseMaxDepthExceeded: "表达式嵌套深度超限"
        case ParseMissingEndBlock: "block 缺少 `end block`"
        case ParseMissingEndCall: "call 缺少 `end call`"
        case ParseMissingEndIf: "if 语句缺少 `end if`"
        case ParseMissingEndLoop: "loop 缺少 `end loop`"
        case ParseMissingEndMacro: "macro 缺少 `end macro`"
        case ParseMissingEndPartial: "partial 缺少 `end partial`"
        case ParsePartialNested: "partial 只可用于模板顶层"
        case ParsePartialRequiresParameter: "partial 至少需要一个参数"
        case ParseSuperOutsideBlock: "`super` 只可用于覆盖中的 block"
        case ParseTrailingInputAfterExpression: "表达式后存在多余内容"
        case ParseTrailingInputAfterCall: "call 宏调用后存在多余内容"
        case ParseTrailingInputAfterInclude: "include 修饰后存在多余内容"
        case ParseUnclosedCodeTag: "代码标签未闭合"
        case ParseUnclosedExpressionParameters: "参数列表缺少 `)`"
        case ParseUnclosedExpressionObject: "对象字面量缺少 `\}`"
        case ParseUnclosedExpressionGrouping: "分组缺少 `)`"
        case ParseUnclosedExpressionIndex: "下标缺少 `]`"
        case ParseUnclosedExpressionCallerParameters: "caller 参数缺少 `)`"
        case ParseUnclosedExpressionMacroParameters: "macro 参数列表缺少 `)`"
        case ParseUnexpectedTokenAfterElse: "`else` 后不接受其他内容"
        case ParseUnexpectedTokenAfterSuper: "`super` 后不接受其他内容"
        case ParseUnexpectedTokenCompareOperand: "比较运算符缺少右操作数"
        case ParseUnexpectedTokenAfterCloser: "闭合标记后不接受其他内容"
        case ParseUnexpectedTokenExpression: "表达式中的意外 token"
        case ParseUnexpectedTokenParameterList: "参数列表中的意外内容"
        case ParseUnexpectedTokenImportList: "导入名列表中的意外内容"
        case ParseUnexpectedTokenObjectKeyColon: "对象键后需要 `:`"
        case ParseUnexpectedTokenObjectKey: "对象字面量需要键"
        case ParseUnexpectedTokenBinaryOperand: "二元运算符缺少右操作数"
        case ParseUnexpectedTokenIllegal: "非法 token 不能参与表达式"
        case ParseUnexpectedTokenParenEmpty: "括号内缺少表达式"
        case ParseUnexpectedTokenColonParams: "冒号形式缺少参数"
        case ParseUnexpectedTokenCloserNotAtStart: "内部状态错误：closer 校验不在标签起点"
        case ParseUnexpectedTokenMissingExpression: "缺少表达式"
        case ParseUnexpectedTokenMissingObjectValue: "缺少对象值"
        case ParseUnexpectedTokenIndexExpression: "下标缺少表达式"
        case ParseUnexpectedTokenUnaryOperand: "一元运算符缺少操作数"
        case ParseUnexpectedTokenAfterBreakContinue: "break/continue 后不接受其他内容"
        case ParseUnexpectedTokenCallerBareIdentifier: "caller 参数只许裸标识符"
        case ParseUnmatchedCloser: "闭合标记没有匹配的开放结构"
        case ParseUnsupportedStatement(payload): payload.detail
    }
}

micro dejavu_diagnostic(kind: DejavuDiagnostic, span: Span) -> Diagnostic {
    return Diagnostic {
        code: dejavu_diagnostic_code(kind),
        severity: dejavu_diagnostic_severity(kind),
        message: dejavu_diagnostic_message(kind),
        span: span,
        related: new_span(0, 0)
    }
}

micro dejavu_diagnostic_related(kind: DejavuDiagnostic, span: Span, related: Span) -> Diagnostic {
    return Diagnostic {
        code: dejavu_diagnostic_code(kind),
        severity: dejavu_diagnostic_severity(kind),
        message: dejavu_diagnostic_message(kind),
        span: span,
        related: related
    }
}
