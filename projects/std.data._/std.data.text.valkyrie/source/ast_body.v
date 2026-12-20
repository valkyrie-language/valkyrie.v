namespace std.data.text.valkyrie;

# Valkyrie 表达式/语句层：全部以模块级索引引用，递归关系由数组索引表达。

unite ValkyrieExprKind {
    [constructor]
    IntegerLiteral { value: utf8 }
    [constructor]
    FloatLiteral { value: utf8 }
    [constructor]
    StringLiteral { value: utf8 }
    [constructor]
    CharacterLiteral { value: utf8 }
    [constructor]
    BoolLiteral { value: bool }
    UnitLiteral
    NullLiteral
    [constructor]
    Name { path: utf8 }
    [constructor]
    LocaleRef { key: utf8, arguments: [i32] }
    [constructor]
    Unary { op: utf8, operand: i32 }
    [constructor]
    Binary { op: utf8, left: i32, right: i32 }
    [constructor]
    Call { callee: i32, arguments: [i32] }
    [constructor]
    Field { object: i32, field: utf8 }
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

structure ValkyrieExpression {
    kind: ValkyrieExprKind
    span: ValkyrieSpan
}

unite ValkyrieStmtKind {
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
    Assign { target: i32, op: utf8, value: i32 }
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

structure ValkyrieStatement {
    kind: ValkyrieStmtKind
    span: ValkyrieSpan
}

structure ValkyrieBlock {
    statements: [i32]
    has_tail: bool
    tail: i32
    span: ValkyrieSpan
}

enums ValkyriePatternKind {
    Literal
    VariantName
    VariantPositional
    VariantRecord
}

structure ValkyriePattern {
    kind: ValkyriePatternKind
    text: utf8
    bindings: [utf8]
    binding_fields: [utf8]
    span: ValkyrieSpan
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

structure ValkyrieMatchArm {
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
