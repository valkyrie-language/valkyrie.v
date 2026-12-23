namespace nyar.language.valkyrie.hir;

using nyar.language.valkyrie.hir;

using std.data.text.valkyrie;

# Valkyrie HIR：绑定与类型检查后的语言私有中间表示。
# 表达式/语句/块同样以模块级索引承载；Call 已解析出目标符号，表达式已带类型。

structure HirParam {
    name: utf8
    ty: utf8
    is_mutable: bool
    is_self: bool
}

structure HirField {
    name: utf8
    ty: utf8
    is_mutable: bool
}

structure HirVariant {
    name: utf8
    fields: [HirField]
}

structure HirStruct {
    name: utf8
    namespace_name: utf8
    type_parameters: [utf8]
    fields: [HirField]
    is_class: bool
}

structure HirUnite {
    name: utf8
    namespace_name: utf8
    type_parameters: [utf8]
    variants: [HirVariant]
}

structure HirEnum {
    name: utf8
    namespace_name: utf8
    variants: [utf8]
}

structure HirFlagMember {
    name: utf8
    value: utf8
}

structure HirFlags {
    name: utf8
    namespace_name: utf8
    members: [HirFlagMember]
}

# 模式绑定布局：type_name 为已解析的枚举/联合类型基名，
# binding_fields 与 bindings 平行，给出每个绑定对应的源字段名。
structure HirMatchPattern {
    kind: ValkyriePatternKind
    text: utf8
    type_name: utf8
    bindings: [utf8]
    binding_types: [utf8]
    binding_fields: [utf8]
}

micro hir_pattern_is_literal(pattern: HirMatchPattern) -> bool {
    match pattern.kind {
        case Literal:
            return true
        case VariantName | VariantPositional | VariantRecord:
            return false
    }
}

structure HirMatchArm {
    pattern: i32
    guard: i32
    body: i32
}

# 目标实现绑定的结构化操作：按已验证的 provider 声明绑定一次性结算，
# HIR/MIR 与后端只消费该结构值，不按符号文本前后缀重新分派。
enums ProviderOperation {
    NoProvider
    ReferenceCompareEqual
    IntegerAdd
    IntegerSubtract
    IntegerMultiply
    IntegerDivide
    IntegerDivideUnsigned
    IntegerRemainder
    IntegerRemainderUnsigned
    IntegerNegate
    IntegerAnd
    IntegerOr
    IntegerXor
    IntegerShiftLeft
    IntegerShiftRight
    IntegerShiftRightUnsigned
    IntegerCompareEqual
    IntegerCompareLessThan
    IntegerCompareLessThanUnsigned
    BuiltinRaise
    BuiltinIsEmpty
    BuiltinArrayPush
    ArrayNew
    ArrayLength
    ArrayGet
    ArraySet
    ClosureLocalCall
    FlagsContains
    FlagsIntersects
    FlagsInsert
    FlagsRemove
    FlagsIsEmpty
    FlagsBits
    FlagsFromBits
    FlagsMember
    LocaleResolve
}

unite HirExprKind {
    [constructor]
    IntegerLiteral { value: utf8 }
    [constructor]
    FloatLiteral { value: utf8 }
    [constructor]
    StringLiteral { value: utf8 }
    [constructor]
    CharLiteral { value: utf8 }
    [constructor]
    BoolLiteral { value: bool }
    UnitLiteral
    NullLiteral
    [constructor]
    Name { path: utf8 }
    [constructor]
    Unary { op: ValkyrieUnaryOperator, operand: i32 }
    [constructor]
    Binary { op: ValkyrieBinaryOperator, left: i32, right: i32 }
    [constructor]
    Call { arguments: [i32], declaration: i32, provider: ProviderOperation }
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
    Lambda { function_name: utf8 }
    [constructor]
    Block { block: i32 }
    [constructor]
    If { condition: i32, then_block: i32, has_else: bool, else_block: i32 }
    [constructor]
    EnumVariant { type_name: utf8, variant: utf8 }
    [constructor]
    VariantConstruct { type_name: utf8, variant: utf8, field_names: [utf8], field_values: [i32] }
    [constructor]
    Match { scrutinee: i32, arms: [i32] }
    Missing
}

structure HirExpr {
    kind: HirExprKind
    ty: utf8
    span: ValkyrieSpan
}

unite HirStmtKind {
    [constructor]
    Let { is_mutable: bool, name: utf8, ty: utf8, has_init: bool, init: i32 }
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
    Nop
}

structure HirStatement {
    kind: HirStmtKind
    span: ValkyrieSpan
}

structure HirBlock {
    statements: [i32]
    has_tail: bool
    tail: i32
    span: ValkyrieSpan
}

structure HirImport {
    path: utf8
    bindings: [utf8]
    glob: bool
    alias: utf8
}

structure HirFunction {
    # 本函数在符号表中的声明身份下标，与调用点 `Call.declaration` 同一 `_symbols` 空间，
    # 供目标层把已绑定调用解析回目标函数，取代按 `symbol` 文本匹配。
    declaration: i32
    symbol: utf8
    name: utf8
    package_name: utf8
    namespace_name: utf8
    owner_type: utf8
    type_parameters: [utf8]
    params: [HirParam]
    return_type: utf8
    body_block: i32
    attributes: [ValkyrieAttribute]
    is_private: bool
    is_exported: bool
    span: ValkyrieSpan
}

structure HirModule {
    package_name: utf8
    name: utf8
    namespace_name: utf8
    imports: [HirImport]
    functions: [HirFunction]
    structures: [HirStruct]
    unites: [HirUnite]
    enum_declarations: [HirEnum]
    flags: [HirFlags]
    expressions: [HirExpr]
    statements: [HirStatement]
    blocks: [HirBlock]
    match_patterns: [HirMatchPattern]
    match_arms: [HirMatchArm]
}

micro empty_hir_module(package_name: utf8, name: utf8) -> HirModule {
    return HirModule {
        package_name: package_name,
        name: name,
        namespace_name: "",
        imports: [],
        functions: [],
        structures: [],
        unites: [],
        enum_declarations: [],
        flags: [],
        expressions: [],
        statements: [],
        blocks: [],
        match_patterns: [],
        match_arms: []
    }
}

micro hir_function_is_exported(attributes: [ValkyrieAttribute]) -> bool {
    let mut index: usize = 0
    while index < attributes.length() {
        if attributes⁅index⁆.name == "export" {
            return true
        }
        index = index + 1
    }
    return false
}

micro hir_expr_integer(value: utf8) -> HirExprKind {
    return IntegerLiteral { value: value }
}

micro hir_expr_float(value: utf8) -> HirExprKind {
    return FloatLiteral { value: value }
}

micro hir_expr_string(value: utf8) -> HirExprKind {
    return StringLiteral { value: value }
}

micro hir_expr_char(value: utf8) -> HirExprKind {
    return CharLiteral { value: value }
}

micro hir_expr_bool(value: bool) -> HirExprKind {
    return BoolLiteral { value: value }
}

micro hir_expr_unit() -> HirExprKind {
    return UnitLiteral
}

micro hir_expr_null() -> HirExprKind {
    return NullLiteral
}

micro hir_expr_name(path: utf8) -> HirExprKind {
    return Name { path: path }
}

micro hir_expr_unary(op: ValkyrieUnaryOperator, operand: i32) -> HirExprKind {
    return Unary { op: op, operand: operand }
}

micro hir_expr_binary(op: ValkyrieBinaryOperator, left: i32, right: i32) -> HirExprKind {
    return Binary { op: op, left: left, right: right }
}

micro hir_expr_call(arguments: [i32], declaration: i32, provider: ProviderOperation) -> HirExprKind {
    return Call { arguments: arguments, declaration: declaration, provider: provider }
}

micro hir_expr_field(object: i32, field: utf8) -> HirExprKind {
    return Field { object: object, field: field }
}

micro hir_expr_deref(value: i32, mutable: bool) -> HirExprKind {
    return Deref { value: value, mutable: mutable }
}

micro hir_expr_index(object: i32, index: i32, cardinal: bool) -> HirExprKind {
    return Index { object: object, index: index, cardinal: cardinal }
}

micro hir_expr_cast(value: i32, ty: utf8) -> HirExprKind {
    return Cast { value: value, ty: ty }
}

micro hir_expr_struct_literal(type_name: utf8, field_names: [utf8], field_values: [i32]) -> HirExprKind {
    return StructLiteral { type_name: type_name, field_names: field_names, field_values: field_values }
}

micro hir_expr_block(block: i32) -> HirExprKind {
    return Block { block: block }
}

micro hir_expr_if(condition: i32, then_block: i32, has_else: bool, else_block: i32) -> HirExprKind {
    return If { condition: condition, then_block: then_block, has_else: has_else, else_block: else_block }
}

micro hir_expr_array_literal(elements: [i32]) -> HirExprKind {
    return ArrayLiteral { elements: elements }
}

micro hir_expr_tuple_literal(elements: [i32]) -> HirExprKind {
    return TupleLiteral { elements: elements }
}

micro hir_expr_lambda(function_name: utf8) -> HirExprKind {
    return Lambda { function_name: function_name }
}

micro hir_expr_enum_variant(type_name: utf8, variant: utf8) -> HirExprKind {
    return EnumVariant { type_name: type_name, variant: variant }
}

micro hir_expr_variant_construct(type_name: utf8, variant: utf8, field_names: [utf8], field_values: [i32]) -> HirExprKind {
    return VariantConstruct { type_name: type_name, variant: variant, field_names: field_names, field_values: field_values }
}

micro hir_expr_match(scrutinee: i32, arms: [i32]) -> HirExprKind {
    return Match { scrutinee: scrutinee, arms: arms }
}

micro hir_expr_missing() -> HirExprKind {
    return Missing
}

micro hir_stmt_let(is_mutable: bool, name: utf8, ty: utf8, has_init: bool, init: i32) -> HirStmtKind {
    return Let { is_mutable: is_mutable, name: name, ty: ty, has_init: has_init, init: init }
}

micro hir_stmt_assign(target: i32, op: ValkyrieAssignOperator, value: i32) -> HirStmtKind {
    return Assign { target: target, op: op, value: value }
}

micro hir_stmt_expr(expr: i32) -> HirStmtKind {
    return Expr { expr: expr }
}

micro hir_stmt_return(has_value: bool, value: i32) -> HirStmtKind {
    return Return { has_value: has_value, value: value }
}

micro hir_stmt_if(condition: i32, then_block: i32, has_else: bool, else_block: i32) -> HirStmtKind {
    return If { condition: condition, then_block: then_block, has_else: has_else, else_block: else_block }
}

micro hir_stmt_while(condition: i32, body: i32) -> HirStmtKind {
    return While { condition: condition, body: body }
}

micro hir_stmt_loop_in(name: utf8, iterable: i32, body: i32) -> HirStmtKind {
    return LoopIn { name: name, iterable: iterable, body: body }
}

micro hir_stmt_break() -> HirStmtKind {
    return Break
}

micro hir_stmt_continue() -> HirStmtKind {
    return Continue
}

micro hir_stmt_nop() -> HirStmtKind {
    return Nop
}
