namespace std.data.text.valkyrie;

using std.data.text.valkyrie;

# Valkyrie 语法树声明层。表达式/语句通过模块级索引数组承载，
# 避免自举阶段递归联合类型的布局问题。

structure IdentifierNode {
    name: utf8
    span: ValkyrieSpan
}

micro new_identifier_node(name: utf8, start: usize, stop: usize) -> IdentifierNode {
    return IdentifierNode {
        name: name,
        span: ValkyrieSpan { start: start, stop: stop }
    }
}

structure ValkyrieAttributeArgument {
    label: utf8
    expression: i32
    span: ValkyrieSpan
}

class ValkyrieAttribute {
    name: utf8
    arguments: [ValkyrieAttributeArgument]
    span: ValkyrieSpan
}

class ValkyrieImport {
    path: utf8
    bindings: [utf8]
    glob: bool
    alias: utf8
    is_primary: bool
    span: ValkyrieSpan
}

# 类型语法节点：类型位置与表达式一样走模块级索引表，递归经子节点下标表达，
# 保留 token 边界、每层指针权限与原始区间。`-1` 表示缺省子节点。
unite ValkyrieTypeSyntaxKind {
    [constructor]
    TyNamed { path: utf8 }
    [constructor]
    TyApply { base: utf8, arguments: [i32] }
    [constructor]
    TyPointer { writable: bool, pointee: i32 }
    [constructor]
    TyReference { mutable: bool, target: i32 }
    [constructor]
    TyFunction { keyword: utf8, parameters: [i32], writable: [bool], returns: i32 }
    [constructor]
    TyArray { element: i32 }
    [constructor]
    TyTuple { elements: [i32] }
    TyUnit
    [constructor]
    TyOptional { inner: i32 }
    TyInfer
    TySyntaxError
}

class ValkyrieTypeSyntax {
    kind: ValkyrieTypeSyntaxKind
    span: ValkyrieSpan
}

# 一次类型标注的解析结果：结构化节点下标与由节点渲染的规范显示文本。
class ValkyrieTypeAnnotation {
    text: utf8
    syntax: i32
}

class ValkyrieParameter {
    name: IdentifierNode
    ty: utf8
    ty_syntax: i32
    is_mutable: bool
    is_self: bool
    default_text: utf8
    span: ValkyrieSpan
}

class ValkyrieField {
    name: utf8
    ty: utf8
    ty_syntax: i32
    is_mutable: bool
    span: ValkyrieSpan
}

class ValkyrieVariant {
    name: utf8
    attributes: [ValkyrieAttribute]
    fields: [ValkyrieField]
    has_payload: bool
    span: ValkyrieSpan
}

structure ValkyrieBoundArgument {
    label: utf8
    ty: utf8
    span: ValkyrieSpan
}

structure ValkyrieTypeBound {
    parameter: utf8
    trait_name: utf8
    arguments: [ValkyrieBoundArgument]
    span: ValkyrieSpan
}

# 成员声明的语法形式：普通函数/方法与可重载运算符分开参与成员查询。
enums ValkyrieFunctionForm {
    Ordinary
    Infix
    Prefix
    Postfix
    Suffix
    # A quoted member reference carries no declaration fixity of its own.
    OperatorMember
}

micro valkyrie_function_form_from_keyword(keyword: utf8) -> ValkyrieFunctionForm {
    if keyword == "infix" {
        return Infix
    }
    if keyword == "prefix" {
        return Prefix
    }
    if keyword == "postfix" {
        return Postfix
    }
    if keyword == "suffix" {
        return Suffix
    }
    return Ordinary
}

micro valkyrie_function_form_is_ordinary(form: ValkyrieFunctionForm) -> bool {
    match form {
        case Ordinary:
            return true
        else:
            return false
    }
}

micro valkyrie_function_form_matches(actual: ValkyrieFunctionForm, required: ValkyrieFunctionForm) -> bool {
    match actual {
        case Ordinary:
            match required {
                case Ordinary:
                    return true
                else:
                    return false
            }
        case Infix:
            match required {
                case Infix:
                    return true
                else:
                    return false
            }
        case Prefix:
            match required {
                case Prefix:
                    return true
                else:
                    return false
            }
        case Postfix:
            match required {
                case Postfix:
                    return true
                else:
                    return false
            }
        case OperatorMember: return false
        case Suffix:
            match required {
                case Suffix:
                    return true
                else:
                    return false
            }
    }
}

class ValkyrieFunction {
    name: IdentifierNode
    keyword: utf8
    form: ValkyrieFunctionForm
    owner_type: utf8
    namespace_path: utf8
    type_parameters: [utf8]
    parameters: [ValkyrieParameter]
    return_type: utf8
    return_type_syntax: i32
    bounds: [ValkyrieTypeBound]
    has_body: bool
    body_block: i32
    attributes: [ValkyrieAttribute]
    is_private: bool
    # 匿名函数（lambda）的结构标记：语义层不靠名字前缀识别。
    is_lambda: bool
    span: ValkyrieSpan
}

class ValkyrieStructure {
    is_alias: bool
    is_private: bool
    name: IdentifierNode
    namespace_path: utf8
    type_parameters: [utf8]
    bounds: [ValkyrieTypeBound]
    fields: [ValkyrieField]
    is_class: bool
    attributes: [ValkyrieAttribute]
    span: ValkyrieSpan
}

class ValkyrieUnite {
    name: IdentifierNode
    namespace_path: utf8
    type_parameters: [utf8]
    bounds: [ValkyrieTypeBound]
    variants: [ValkyrieVariant]
    span: ValkyrieSpan
}

class ValkyrieEnum {
    name: IdentifierNode
    namespace_path: utf8
    variants: [utf8]
    span: ValkyrieSpan
}

class ValkyrieFlagMember {
    name: utf8
    value_expr: i32
    span: ValkyrieSpan
}

class ValkyrieFlags {
    name: IdentifierNode
    namespace_path: utf8
    members: [ValkyrieFlagMember]
    span: ValkyrieSpan
}

# An index into the functions of the same syntax module.
structure ValkyrieFunctionSyntaxId {
    index: usize
}

class ValkyrieTrait {
    members: [ValkyrieFunctionSyntaxId]
    name: IdentifierNode
    namespace_path: utf8
    type_parameters: [utf8]
    bounds: [ValkyrieTypeBound]
    assoc_names: [utf8]
    span: ValkyrieSpan
}

class ValkyrieTraitImpl {
    span: ValkyrieSpan
    members: [ValkyrieFunctionSyntaxId]
    owner_type: utf8
    trait_name: utf8
    namespace_path: utf8
    assoc_names: [utf8]
    assoc_types: [utf8]
}

# 保留旧名作为模块别名，避免外部仅做导入时立即失效。
class ValkyrieConstant {
    name: IdentifierNode
    namespace_path: utf8
    ty: utf8
    ty_syntax: i32
    has_type: bool
    has_init: bool
    init: i32
    span: ValkyrieSpan
}

structure ValkyrieRoot {
    statements: [i32]
}

class ValkyrieModule {
    # Only attributes on the file namespace belong to every declaration.
    file_attributes: [ValkyrieAttribute]
    attributes: [ValkyrieAttribute]
    path: utf8
    namespace_path: utf8
    is_primary_namespace: bool
    imports: [ValkyrieImport]
    functions: [ValkyrieFunction]
    structures: [ValkyrieStructure]
    unites: [ValkyrieUnite]
    enum_declarations: [ValkyrieEnum]
    flag_declarations: [ValkyrieFlags]
    traits: [ValkyrieTrait]
    trait_impls: [ValkyrieTraitImpl]
    constants: [ValkyrieConstant]
    expressions: [ValkyrieExpression]
    statements: [ValkyrieStatement]
    blocks: [ValkyrieBlock]
    patterns: [ValkyriePattern]
    match_arms: [ValkyrieMatchArm]
    type_syntaxes: [ValkyrieTypeSyntax]
}

micro empty_valkyrie_module(path: utf8) -> ValkyrieModule {
    return ValkyrieModule {
        file_attributes: [],
        attributes: [],
        path: path,
        namespace_path: "",
        is_primary_namespace: false,
        imports: [],
        functions: [],
        structures: [],
        unites: [],
        enum_declarations: [],
        flag_declarations: [],
        traits: [],
        trait_impls: [],
        constants: [],
        expressions: [],
        statements: [],
        blocks: [],
        patterns: [],
        match_arms: [],
        type_syntaxes: []
    }
}
