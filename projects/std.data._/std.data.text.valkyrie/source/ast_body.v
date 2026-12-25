namespace std.data.text.valkyrie;

using std.data.text.valkyrie;

# Valkyrie 表达式/语句层：全部以模块级索引引用，递归关系由数组索引表达。

enums ValkyrieUnaryOperator {
    Negate
    LogicalNot
}

enums ValkyrieBinaryOperator {
    LogicalOr
    LogicalAnd
    Equal
    NotEqual
    IdentityEqual
    IdentityNotEqual
    Less
    LessEqual
    Greater
    GreaterEqual
    Range
    BitOr
    BitXor
    BitAnd
    ShiftLeft
    ShiftRight
    Add
    Subtract
    Concat
    Multiply
    Divide
    Remainder
}

micro valkyrie_unary_operator_text(op: ValkyrieUnaryOperator) -> utf8 {
    match op {
        case Negate:
            return "-"
        case LogicalNot:
            return "!"
    }
}

micro valkyrie_binary_operator_text(op: ValkyrieBinaryOperator) -> utf8 {
    match op {
        case LogicalOr:
            return "||"
        case LogicalAnd:
            return "&&"
        case Equal:
            return "=="
        case NotEqual:
            return "!="
        case IdentityEqual:
            return "==="
        case IdentityNotEqual:
            return "=!="
        case Less:
            return "<"
        case LessEqual:
            return "<="
        case Greater:
            return ">"
        case GreaterEqual:
            return ">="
        case Range:
            return ".."
        case BitOr:
            return "|"
        case BitXor:
            return "^"
        case BitAnd:
            return "&"
        case ShiftLeft:
            return "<<"
        case ShiftRight:
            return ">>"
        case Add:
            return "+"
        case Subtract:
            return "-"
        case Concat:
            return "++"
        case Multiply:
            return "*"
        case Divide:
            return "/"
        case Remainder:
            return "%"
    }
}

micro valkyrie_binary_operator_is_logical(op: ValkyrieBinaryOperator) -> bool {
    match op {
        case LogicalAnd:
            return true
        case LogicalOr:
            return true
        else:
            return false
    }
}

micro valkyrie_binary_operator_is_comparison(op: ValkyrieBinaryOperator) -> bool {
    match op {
        case Equal:
            return true
        case NotEqual:
            return true
        case IdentityEqual:
            return true
        case IdentityNotEqual:
            return true
        case Less:
            return true
        case LessEqual:
            return true
        case Greater:
            return true
        case GreaterEqual:
            return true
        else:
            return false
    }
}

micro valkyrie_binary_operator_is_range(op: ValkyrieBinaryOperator) -> bool {
    match op {
        case Range:
            return true
        else:
            return false
    }
}

micro valkyrie_binary_operator_is_concat(op: ValkyrieBinaryOperator) -> bool {
    match op {
        case Concat:
            return true
        else:
            return false
    }
}

micro valkyrie_binary_operator_is_flags_combine(op: ValkyrieBinaryOperator) -> bool {
    match op {
        case BitAnd:
            return true
        case BitOr:
            return true
        case BitXor:
            return true
        else:
            return false
    }
}

micro valkyrie_binary_operator_is_equal(op: ValkyrieBinaryOperator) -> bool {
    match op {
        case Equal:
            return true
        else:
            return false
    }
}

micro valkyrie_binary_operator_is_bit_and(op: ValkyrieBinaryOperator) -> bool {
    match op {
        case BitAnd:
            return true
        else:
            return false
    }
}

micro valkyrie_binary_operator_is_equality(op: ValkyrieBinaryOperator) -> bool {
    match op {
        case Equal:
            return true
        case NotEqual:
            return true
        case IdentityEqual:
            return true
        case IdentityNotEqual:
            return true
        else:
            return false
    }
}

micro valkyrie_binary_operator_is_bitwise(op: ValkyrieBinaryOperator) -> bool {
    match op {
        case BitAnd:
            return true
        case BitOr:
            return true
        case BitXor:
            return true
        case ShiftLeft:
            return true
        case ShiftRight:
            return true
        else:
            return false
    }
}

enums ValkyrieAssignOperator {
    Assign
    AddAssign
    SubtractAssign
    MultiplyAssign
    DivideAssign
    RemainderAssign
}

micro parse_valkyrie_assign_operator(text: utf8) -> ValkyrieAssignOperator {
    if text == "+=" {
        return AddAssign
    }
    if text == "-=" {
        return SubtractAssign
    }
    if text == "*=" {
        return MultiplyAssign
    }
    if text == "/=" {
        return DivideAssign
    }
    if text == "%=" {
        return RemainderAssign
    }
    return Assign
}

micro valkyrie_assign_operator_text(op: ValkyrieAssignOperator) -> utf8 {
    match op {
        case Assign:
            return "="
        case AddAssign:
            return "+="
        case SubtractAssign:
            return "-="
        case MultiplyAssign:
            return "*="
        case DivideAssign:
            return "/="
        case RemainderAssign:
            return "%="
    }
}

micro valkyrie_assign_operator_is_plain(op: ValkyrieAssignOperator) -> bool {
    match op {
        case Assign:
            return true
        else:
            return false
    }
}

unite ValkyrieExprKind {
    [constructor]
    IntegerLiteral { value: utf8 }
    [constructor]
    FloatLiteral { value: utf8 }
    [constructor]
    StringLiteral { value: utf8, quote: char, quote_prefix: utf8, template: bool }
    [constructor]
    BoolLiteral { value: bool }
    UnitLiteral
    NullLiteral
    [constructor]
    Name { path: utf8 }
    [constructor]
    LocaleRef { key: utf8, arguments: [i32] }
    [constructor]
    Unary { op: ValkyrieUnaryOperator, operand: i32 }
    [constructor]
    Binary { op: ValkyrieBinaryOperator, left: i32, right: i32 }
    [constructor]
    Call { callee: i32, arguments: [i32] }
    [constructor]
    Field { object: i32, field: utf8 }
    [constructor]
    Deref { value: i32, mutable: bool }
    [constructor]
    Index { object: i32, index: i32, cardinal: bool }
    [constructor]
    Cast { value: i32, ty: utf8 }
    [constructor]
    StructLiteral { type_name: utf8, field_names: [utf8], field_values: [i32] }
    [constructor]
    ArrayLiteral { elements: [i32] }
    [constructor]
    TupleLiteral { elements: [i32] }
    [constructor]
    Lambda { function_index: i32 }
    [constructor]
    IfExpr { condition: i32, then_block: i32, has_else: bool, else_block: i32 }
    [constructor]
    BlockExpr { block: i32 }
    [constructor]
    MatchExpr { scrutinee: i32, arms: [i32] }
    Missing
}

class ValkyrieExpression {
    kind: ValkyrieExprKind
    span: ValkyrieSpan
}

unite ValkyrieStmtKind {
    [constructor]
    Raise { value: i32 }
    [constructor]
    Let {
        is_mutable: bool
        name: utf8
        ty: utf8
        has_type: bool
        has_init: bool
        init: i32
    }
    [constructor]
    Assign { target: i32, op: ValkyrieAssignOperator, value: i32 }
    [constructor]
    Expr { expr: i32 }
    [constructor]
    Return { has_value: bool, value: i32 }
    [constructor]
    If { condition: i32, then_block: i32, has_else: bool, else_block: i32 }
    [constructor]
    While { condition: i32, body: i32 }
    [constructor]
    LoopIn { name: utf8, iterable: i32, body: i32 }
    Break
    Continue
    [constructor]
    NestedFunction { function_index: i32 }
}

class ValkyrieStatement {
    kind: ValkyrieStmtKind
    span: ValkyrieSpan
}

class ValkyrieBlock {
    statements: [i32]
    has_tail: bool
    tail: i32
    span: ValkyrieSpan
}

enums ValkyriePatternKind {
    Literal
    Wildcard
    VariantName
    VariantPositional
    VariantRecord
}

class ValkyriePattern {
    kind: ValkyriePatternKind
    text: utf8
    bindings: [utf8]
    binding_fields: [utf8]
    span: ValkyrieSpan
}

micro val_pattern_is_wildcard(pattern: ValkyriePattern) -> bool {
    match pattern.kind {
        case Wildcard:
            return true
        else:
            return false
    }
}

micro val_pattern_is_literal(pattern: ValkyriePattern) -> bool {
    match pattern.kind {
        case Literal:
            return true
        else:
            return false
    }
}

micro val_pattern_is_variant_name(pattern: ValkyriePattern) -> bool {
    match pattern.kind {
        case VariantName:
            return true
        else:
            return false
    }
}

micro val_pattern_is_variant_positional(pattern: ValkyriePattern) -> bool {
    match pattern.kind {
        case VariantPositional:
            return true
        else:
            return false
    }
}

micro val_pattern_is_variant_record(pattern: ValkyriePattern) -> bool {
    match pattern.kind {
        case VariantRecord:
            return true
        else:
            return false
    }
}

class ValkyrieMatchArm {
    pattern: i32
    guard: i32
    body: i32
    span: ValkyrieSpan
}

micro empty_span() -> ValkyrieSpan {
    return ValkyrieSpan { start: 0, stop: 0 }
}

micro empty_valkyrie_expression() -> ValkyrieExpression {
    return ValkyrieExpression {
        kind: Missing,
        span: empty_span()
    }
}

micro empty_valkyrie_block() -> ValkyrieBlock {
    return ValkyrieBlock {
        statements: [],
        has_tail: false,
        tail: -1,
        span: empty_span()
    }
}
