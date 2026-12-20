namespace nyar.language.valkyrie;

using std.data.text.valkyrie;
using std.collection::{ArrayList};

# 语义 lint 初筛：基于解析后的 AST 与绑定前的结构事实，不按字段名或正则定罪。
# 首条规则 `valkyrie.prefer-match` 只报告同一稳定绑定在同一个块内对三个及以上
# 不同字面量做 `==` 互斥判断的审查候选，不自动改写源码。

structure ValkyrieLintFinding {
    rule: utf8
    path: utf8
    message: utf8
    line: usize
    column: usize
    span: ValkyrieSpan
}

micro valkyrie_lint_comparison_name(module: ValkyrieModule, expr_id: i32) -> utf8 {
    if expr_id < 0 || expr_id as usize >= module.expressions.length() {
        return ""
    }
    let expr: ValkyrieExpression = module.expressions⁅expr_id as usize⁆
    match expr.kind {
        case Binary { op, left, right }:
            if op != "==" {
                return ""
            }
            let left_expr: ValkyrieExpression = module.expressions⁅left as usize⁆
            match left_expr.kind {
                case Name { path }:
                    return path
                else:
                    ()
            }
            let right_expr: ValkyrieExpression = module.expressions⁅right as usize⁆
            match right_expr.kind {
                case Name { path }:
                    return path
                else:
                    ()
            }
            return ""
        else:
            return ""
    }
}

micro valkyrie_lint_comparison_literal(module: ValkyrieModule, expr_id: i32) -> utf8 {
    if expr_id < 0 || expr_id as usize >= module.expressions.length() {
        return ""
    }
    let expr: ValkyrieExpression = module.expressions⁅expr_id as usize⁆
    match expr.kind {
        case Binary { op, left, right }:
            if op != "==" {
                return ""
            }
            let left_expr: ValkyrieExpression = module.expressions⁅left as usize⁆
            match left_expr.kind {
                case IntegerLiteral { value }:
                    return "int:" ++ value
                case StringLiteral { value }:
                    return "str:" ++ value
                case CharacterLiteral { value }:
                    return "char:" ++ value
                else:
                    ()
            }
            let right_expr: ValkyrieExpression = module.expressions⁅right as usize⁆
            match right_expr.kind {
                case IntegerLiteral { value }:
                    return "int:" ++ value
                case StringLiteral { value }:
                    return "str:" ++ value
                case CharacterLiteral { value }:
                    return "char:" ++ value
                else:
                    ()
            }
            return ""
        else:
            return ""
    }
}

micro valkyrie_lint_contains_pair(names: [utf8], literals: [utf8], name: utf8, literal: utf8) -> bool {
    let mut index: usize = 0
    while index < names.length() {
        if names⁅index⁆ == name && literals⁅index⁆ == literal {
            return true
        }
        index = index + 1
    }
    return false
}

micro valkyrie_lint_count_literals(names: [utf8], literals: [utf8], name: utf8) -> usize {
    let mut count: usize = 0
    let mut index: usize = 0
    while index < names.length() {
        if names⁅index⁆ == name {
            count = count + 1
        }
        index = index + 1
    }
    return count
}

micro valkyrie_lint_span_for_name(module: ValkyrieModule, names: [utf8], spans: [ValkyrieSpan], name: utf8) -> ValkyrieSpan {
    let mut index: usize = 0
    while index < names.length() {
        if names⁅index⁆ == name {
            return spans⁅index⁆
        }
        index = index + 1
    }
    return ValkyrieSpan { start: 0, stop: 0 }
}

micro valkyrie_lint_contains_text(items: [utf8], value: utf8) -> bool {
    let mut index: usize = 0
    while index < items.length() {
        if items⁅index⁆ == value {
            return true
        }
        index = index + 1
    }
    return false
}

micro valkyrie_lint_block(
    module: ValkyrieModule,
    block_id: i32,
    path: utf8,
    source: utf8,
    findings: [ValkyrieLintFinding]
) -> [ValkyrieLintFinding] {
    if block_id < 0 || block_id as usize >= module.blocks.length() {
        return findings
    }
    let block: ValkyrieBlock = module.blocks⁅block_id as usize⁆
    let mut names: [utf8] = []
    let mut literals: [utf8] = []
    let mut spans: [ValkyrieSpan] = []
    let mut reported: [utf8] = []
    let mut result: [ValkyrieLintFinding] = findings
    let mut index: usize = 0
    while index < block.statements.length() {
        let stmt_id: i32 = block.statements⁅index⁆
        if stmt_id < 0 || stmt_id as usize >= module.statements.length() {
            index = index + 1
            continue
        }
        let stmt: ValkyrieStatement = module.statements⁅stmt_id as usize⁆
        match stmt.kind {
            case If { condition, then_block, has_else, else_block }:
                let name: utf8 = valkyrie_lint_comparison_name(module, condition)
                let literal: utf8 = valkyrie_lint_comparison_literal(module, condition)
                if name.length() > 0 && literal.length() > 0 {
                    if !valkyrie_lint_contains_pair(names, literals, name, literal) {
                        names = valkan_push(names, name)
                        literals = valkan_push(literals, literal)
                        spans = valkan_push(spans, stmt.span)
                    }
                    let count: usize = valkyrie_lint_count_literals(names, literals, name)
                    if count >= 3 && !valkyrie_lint_contains_text(reported, name) {
                        reported = valkan_push(reported, name)
                        let span: ValkyrieSpan = valkyrie_lint_span_for_name(module, names, spans, name)
                        let position: TextPosition = valkyrie_position_at(source, span.start)
                        result = valkan_push(result, ValkyrieLintFinding {
                            rule: "valkyrie.prefer-match",
                            path: path,
                            message: "同一绑定 " ++ name ++ " 对 " ++ "{count}" ++ " 个不同值做互斥判断，建议改用 match",
                            line: position.line,
                            column: position.column,
                            span: span
                        })
                    }
                }
                result = valkyrie_lint_block(module, then_block, path, source, result)
                if has_else && else_block >= 0 {
                    result = valkyrie_lint_block(module, else_block, path, source, result)
                }
            case While { condition, body }:
                let ignored_condition: i32 = condition
                result = valkyrie_lint_block(module, body, path, source, result)
            case LoopIn { name, iterable, body }:
                let ignored_name: utf8 = name
                let ignored_iterable: i32 = iterable
                result = valkyrie_lint_block(module, body, path, source, result)
            else:
                ()
        }
        index = index + 1
    }
    return result
}

micro valkyrie_lint_module(module: ValkyrieModule, path: utf8, source: utf8) -> [ValkyrieLintFinding] {
    let mut findings: [ValkyrieLintFinding] = []
    let mut function_index: usize = 0
    while function_index < module.functions.length() {
        let function_decl: ValkyrieFunction = module.functions⁅function_index⁆
        if function_decl.has_body {
            findings = valkyrie_lint_block(module, function_decl.body_block, path, source, findings)
        }
        function_index = function_index + 1
    }
    return findings
}

micro valkyrie_lint_units(units: [ValkyrieSourceUnit], modules: [ValkyrieModule]) -> [ValkyrieLintFinding] {
    let mut findings: [ValkyrieLintFinding] = []
    let mut index: usize = 0
    while index < modules.length() {
        let path: utf8 = if index < units.length() { units⁅index⁆.path } else { "" }
        let source: utf8 = if index < units.length() { units⁅index⁆.source } else { "" }
        let module_findings: [ValkyrieLintFinding] = valkyrie_lint_module(modules⁅index⁆, path, source)
        let mut finding_index: usize = 0
        while finding_index < module_findings.length() {
            findings = valkan_push(findings, module_findings⁅finding_index⁆)
            finding_index = finding_index + 1
        }
        index = index + 1
    }
    return findings
}
