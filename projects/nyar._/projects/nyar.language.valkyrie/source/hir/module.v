namespace nyar.language.valkyrie.hir;
using nyar.analysis.integer.{ExactInteger, IntegerMagnitude};
using nyar.analysis.floating.{BinaryConstant};
using nyar.language.valkyrie.hir;
using nyar.language.valkyrie.type_table;

using std.data.text.valkyrie;
using std.types.{Option, Some, None};

# Valkyrie HIR：绑定与类型检查后的语言私有中间表示。
# 表达式/语句/块同样以模块级索引承载；Call 已解析出目标符号，表达式已带类型。

# Indices are dense within a single declaration. Lexical scope exit never recycles a slot.
structure LocalId {
    owner: DeclarationId
    index: usize
}

structure CaptureFieldId {
    owner: DeclarationId
    index: usize
}

structure HirCapture {
    source: LocalId
    field: CaptureFieldId
    local: LocalId
    ty: TypeId
    shared: bool
}

structure HirParam {
    local: LocalId
    ty: TypeId
    is_mutable: bool
    is_self: bool
}

structure HirField {
    name: utf8
    ty: TypeId
    is_mutable: bool
}

structure HirVariant {
    name: utf8
    fields: [HirField]
}

structure HirStruct {
    declaration: TypeDeclId
    name: utf8
    namespace_name: utf8
    type_parameters: [utf8]
    fields: [HirField]
    is_class: bool
}

structure HirUnite {
    declaration: TypeDeclId
    name: utf8
    namespace_name: utf8
    type_parameters: [utf8]
    variants: [HirVariant]
}

structure HirEnum {
    declaration: TypeDeclId
    name: utf8
    namespace_name: utf8
    variants: [utf8]
}

structure HirFlagMember {
    name: utf8
    value: IntegerMagnitude
}

structure HirFlags {
    declaration: TypeDeclId
    name: utf8
    namespace_name: utf8
    members: [HirFlagMember]
}

unite HirPatternValue {
    [constructor]
    PatternInteger { value: ExactInteger }
    [constructor]
    PatternFloat { value: BinaryConstant }
    [constructor]
    PatternText { value: utf8 }
    [constructor]
    PatternChar { value: char }
    [constructor]
    PatternBool { value: bool }
}

structure HirVariantPattern {
    variant: TypeVariantId
    condition_type: TypeId
}

structure HirPatternBinding {
    local: LocalId
    field: VariantFieldId
    ty: TypeId
}

structure HirMatchPattern {
    kind: ValkyriePatternKind
    text: utf8
    literal: Option<HirPatternValue>
    variant: Option<HirVariantPattern>
    bindings: [HirPatternBinding]
}

micro hir_pattern_is_literal(pattern: HirMatchPattern) -> bool {
    match pattern.kind {
        case Literal:
            return true
        case Wildcard | VariantName | VariantPositional | VariantRecord:
            return false
    }
}

micro hir_pattern_is_wildcard(pattern: HirMatchPattern) -> bool {
    match pattern.kind {
        case Wildcard:
            return true
        case Literal | VariantName | VariantPositional | VariantRecord:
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
structure DeclarationId {
    index: usize
}


unite HirExprKind {
    [constructor]
    IntegerLiteral { value: ExactInteger }
    [constructor]
    FloatLiteral { value: BinaryConstant }
    [constructor]
    StringLiteral { value: utf8 }
    [constructor]
    CharLiteral { value: char }
    [constructor]
    BoolLiteral { value: bool }
    UnitLiteral
    NullLiteral
    NullDataPointer
    [constructor]
    Local { local: LocalId }
    [constructor]
    CaptureField { field: CaptureFieldId }
    [constructor]
    InvokeDirect { declaration: DeclarationId, arguments: [i32] }
    [constructor]
    MessageReference { key: utf8, arguments: [i32] }
    [constructor]
    InvokeValue { callee: i32, arguments: [i32] }
    [constructor]
    Field { object: i32, field: TypeFieldId }
    [constructor]
    TupleField { object: i32, index: u32 }
    [constructor]
    Deref { value: i32, mutable: bool }
    [constructor]
    Cast { value: i32, ty: TypeId }
    [constructor]
    StructLiteral { declaration: TypeDeclId, field_ids: [TypeFieldId], field_values: [i32] }
    [constructor]
    ArrayLiteral { elements: [i32] }
    [constructor]
    TupleLiteral { elements: [i32] }
    [constructor]
    CallableReference { declaration: DeclarationId, captures: [HirCapture] }
    [constructor]
    Block { block: i32 }
    [constructor]
    If { condition: i32, then_block: i32, has_else: bool, else_block: i32 }
    [constructor]
    EnumVariant { variant: TypeVariantId }
    [constructor]
    FlagRead { member: FlagMemberId }
    [constructor]
    VariantConstruct { variant: TypeVariantId, field_ids: [VariantFieldId], field_values: [i32] }
    [constructor]
    Match { scrutinee: i32, arms: [i32] }
    Missing
}

structure HirExpr {
    kind: HirExprKind
    ty: TypeId
    span: ValkyrieSpan
}

unite HirStmtKind {
    [constructor]
    Raise { value: i32 }
    [constructor]
    Let { is_mutable: bool, local: LocalId, ty: TypeId, has_init: bool, init: i32 }
    [constructor]
    Assign { target: i32, value: i32 }
    [constructor]
    Expr { expr: i32 }
    [constructor]
    Return { has_value: bool, value: i32 }
    [constructor]
    If { condition: i32, then_block: i32, has_else: bool, else_block: i32 }
    [constructor]
    While { condition: i32, body: i32, falls_through: bool }
    [constructor]
    LoopIn {
        local: LocalId
        iterable: i32
        body: i32
        iterator_type: TypeId
        item_type: TypeId
        option_type: TypeId
        condition_type: TypeId
        into_iterator_declaration: DeclarationId
        next_declaration: DeclarationId
        some_variant: TypeVariantId
        some_field: VariantFieldId
    }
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

structure ForeignCImport {
    library: utf8
    symbol: utf8
    span: ValkyrieSpan
}

# The declaration fixes one implementation source before specialization.
unite CallableSource {
    SourceBody
    ContractSource
    [constructor] ImportedC { binding: ForeignCImport }
}

imply CallableSource {
    micro is_contract(self) -> bool {
        match self {
            case ContractSource: return true
            else: return false
        }
    }

    micro has_body(self) -> bool {
        match self {
            case SourceBody: return true
            else: return false
        }
    }

    micro c_import(self) -> Option<ForeignCImport> {
        match self {
            case ImportedC { binding }: return Some(binding)
            else: return None
        }
    }
}

structure HirFunction {
    implementation: CallableSource
    # 本函数在符号表中的声明身份下标，与调用点 `Call.declaration` 同一 `_symbols` 空间，
    # 供目标层把已绑定调用解析回目标函数，取代按 `symbol` 文本匹配。
    declaration: DeclarationId
    symbol: utf8
    name: utf8
    package_name: utf8
    namespace_name: utf8
    owner_type: utf8
    type_parameters: [utf8]
    params: [HirParam]
    captures: [HirCapture]
    local_count: usize
    return_type: TypeId
    body_block: Option<i32>
    export_case: utf8
    is_private: bool
    is_exported: bool
    span: ValkyrieSpan
}

structure HirModule {
    source_index: usize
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
    types: TypeTable
}

micro empty_hir_module(package_name: utf8, name: utf8, source_index: usize) -> HirModule {
    return HirModule {
        source_index: source_index, package_name: package_name,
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
        match_arms: [],
        types: type_table_new()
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

micro hir_expr_integer(value: ExactInteger) -> HirExprKind {
    return IntegerLiteral { value: value }
}

micro hir_expr_float(value: BinaryConstant) -> HirExprKind {
    return FloatLiteral { value: value }
}

micro hir_expr_string(value: utf8) -> HirExprKind {
    return StringLiteral { value: value }
}

micro hir_expr_char(value: char) -> HirExprKind {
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

micro hir_expr_call(arguments: [i32], declaration: Option<DeclarationId>) -> HirExprKind {
    match declaration {
        case Some(id): return InvokeDirect { declaration: id, arguments: arguments }
        case None: return Missing
    }
}

micro hir_expr_field(object: i32, field: TypeFieldId) -> HirExprKind {
    return Field { object: object, field: field }
}

micro hir_expr_tuple_field(object: i32, index: u32) -> HirExprKind {
    return TupleField { object: object, index: index }
}

micro hir_expr_deref(value: i32, mutable: bool) -> HirExprKind {
    return Deref { value: value, mutable: mutable }
}

micro hir_expr_cast(value: i32, ty: TypeId) -> HirExprKind {
    return Cast { value: value, ty: ty }
}

micro hir_expr_struct_literal(declaration: TypeDeclId, field_ids: [TypeFieldId], field_values: [i32]) -> HirExprKind {
    return StructLiteral { declaration: declaration, field_ids: field_ids, field_values: field_values }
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

micro hir_expr_callable_reference(declaration: DeclarationId, captures: [HirCapture]) -> HirExprKind {
    return CallableReference { declaration: declaration, captures: captures }
}

micro hir_expr_enum_variant(variant: TypeVariantId) -> HirExprKind {
    return EnumVariant { variant: variant }
}

micro hir_expr_variant_construct(variant: TypeVariantId, field_ids: [VariantFieldId], field_values: [i32]) -> HirExprKind {
    return VariantConstruct { variant: variant, field_ids: field_ids, field_values: field_values }
}

micro hir_expr_match(scrutinee: i32, arms: [i32]) -> HirExprKind {
    return Match { scrutinee: scrutinee, arms: arms }
}

micro hir_expr_missing() -> HirExprKind {
    return Missing
}

micro hir_stmt_let(is_mutable: bool, local: LocalId, ty: TypeId, has_init: bool, init: i32) -> HirStmtKind {
    return Let { is_mutable: is_mutable, local: local, ty: ty, has_init: has_init, init: init }
}

micro hir_stmt_assign(target: i32, value: i32) -> HirStmtKind {
    return Assign { target: target, value: value }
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

micro hir_stmt_while(condition: i32, body: i32, falls_through: bool) -> HirStmtKind {
    return While { condition: condition, body: body, falls_through: falls_through }
}

micro hir_stmt_loop_in(
    local: LocalId,
    iterable: i32,
    body: i32,
    iterator_type: TypeId,
    item_type: TypeId,
    option_type: TypeId,
    condition_type: TypeId,
    into_iterator_declaration: DeclarationId,
    next_declaration: DeclarationId,
    some_variant: TypeVariantId,
    some_field: VariantFieldId
) -> HirStmtKind {
    return LoopIn {
        local: local,
        iterable: iterable,
        body: body,
        iterator_type: iterator_type,
        item_type: item_type,
        option_type: option_type,
        condition_type: condition_type,
        into_iterator_declaration: into_iterator_declaration,
        next_declaration: next_declaration,
        some_variant: some_variant,
        some_field: some_field
    }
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
