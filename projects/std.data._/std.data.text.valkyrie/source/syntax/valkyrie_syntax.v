namespace std.data.text.valkyrie;

using std.data.text.valkyrie;

# 词法类别与结构类别分开：`ValkyrieTokenKind` 只描述叶子的词法事实，
# `ValkyrieSyntaxKind` 只描述 CST 容器的语法结构；两者不互转、不共用一个枚举。
# CST 节点覆盖完整语法结构（声明/类型/表达式/语句/模式/插值），Parser 只发事件，
# 类型化 AST 由独立 Builder 从 CST 提取。
enums ValkyrieSyntaxKind {
    File
    Declaration
    Function
    FunctionKeyword
    FunctionName
    ParameterList
    Parameter
    ParameterName
    ParameterType
    ReturnType
    TypeName
    ArgumentList
    Block
    ReturnStatement
    ExpressionStatement
    BlockTail
    CallExpression
    FieldExpression
    IndexExpression
    DerefExpression
    CastExpression
    BinaryExpression
    NameExpression
    IntegerLiteral
    StringLiteral
    GroupExpression
    TupleExpression
    InterpolationExpression
    MacroDefinition
    MacroCall
    MacroInsertionPoint
    AssignmentStatement
    ErrorRegion
    NamespaceDeclaration
    UsingDeclaration
    Attribute
    AttributeArgumentList
    AttributeArgument
    AttributeDeclaration
    StructureDeclaration
    Field
    UniteDeclaration
    Variant
    EnumDeclaration
    FlagsDeclaration
    FlagMember
    ConstantDeclaration
    TraitDeclaration
    AssociatedType
    ImplyDeclaration
    TypeAliasDeclaration
    TypeParameters
    TypeParameter
    BoundsClause
    BoundArguments
    BoundArgument
    TypeBound
    WhereClause
    WherePredicate
    TypeApply
    TypePointer
    TypeReference
    TypeFunction
    TypeFunctionParameter
    TypeArray
    TypeTuple
    TypeUnit
    TypeOptional
    TypeArguments
    FloatLiteral
    CharacterLiteral
    ByteLiteral
    BoolLiteral
    NullLiteral
    UnitLiteral
    PrefixExpression
    StructLiteral
    ArrayLiteral
    LambdaExpression
    IfExpression
    MatchExpression
    MatchArm
    Pattern
    LocaleExpression
    BlockExpression
    LetStatement
    RaiseStatement
    IfStatement
    WhileStatement
    LoopInStatement
    BreakStatement
    ContinueStatement
}

# 具名规则身份独立于节点类别和 token 类别；规则可以产生多个节点。
# 整文件、声明、类型、模式、语句、表达式与有界函数片段复用同一规则图及入口
# 上下文；函数片段只限制起始规则/上下文/终止条件，不另建语法/树/事件/退出码。
structure ValkyrieRuleIdentity {
    index: usize
}
