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

structure ValkyrieAttribute {
    name: utf8
    arguments: [utf8]
    span: ValkyrieSpan
}

structure ValkyrieImport {
    path: utf8
    bindings: [utf8]
    glob: bool
    alias: utf8
    is_primary: bool
    span: ValkyrieSpan
}

structure ValkyrieParameter {
    name: IdentifierNode
    ty: utf8
    is_mutable: bool
    is_self: bool
    default_text: utf8
    span: ValkyrieSpan
}

structure ValkyrieField {
    name: utf8
    ty: utf8
    is_mutable: bool
    span: ValkyrieSpan
}

structure ValkyrieVariant {
    name: utf8
    attributes: [ValkyrieAttribute]
    fields: [ValkyrieField]
    has_payload: bool
    span: ValkyrieSpan
}

structure ValkyrieTypeBound {
    parameter: utf8
    trait_name: utf8
}

structure ValkyrieFunction {
    name: IdentifierNode
    keyword: utf8
    owner_type: utf8
    namespace_path: utf8
    type_parameters: [utf8]
    parameters: [ValkyrieParameter]
    return_type: utf8
    bounds: [ValkyrieTypeBound]
    has_body: bool
    body_block: i32
    attributes: [ValkyrieAttribute]
    is_private: bool
    span: ValkyrieSpan
}

structure ValkyrieStructure {
    name: IdentifierNode
    namespace_path: utf8
    type_parameters: [utf8]
    fields: [ValkyrieField]
    is_class: bool
    span: ValkyrieSpan
}

structure ValkyrieUnite {
    name: IdentifierNode
    namespace_path: utf8
    type_parameters: [utf8]
    variants: [ValkyrieVariant]
    span: ValkyrieSpan
}

structure ValkyrieEnum {
    name: IdentifierNode
    namespace_path: utf8
    variants: [utf8]
    span: ValkyrieSpan
}

structure ValkyrieFlagMember {
    name: utf8
    value_expr: i32
    span: ValkyrieSpan
}

structure ValkyrieFlags {
    name: IdentifierNode
    namespace_path: utf8
    members: [ValkyrieFlagMember]
    span: ValkyrieSpan
}

structure ValkyrieTrait {
    name: IdentifierNode
    namespace_path: utf8
    type_parameters: [utf8]
    assoc_names: [utf8]
    span: ValkyrieSpan
}

structure ValkyrieTraitImpl {
    owner_type: utf8
    trait_name: utf8
    namespace_path: utf8
    assoc_names: [utf8]
    assoc_types: [utf8]
}

# 保留旧名作为模块别名，避免外部仅做导入时立即失效。
structure ValkyrieConstant {
    name: IdentifierNode
    namespace_path: utf8
    ty: utf8
    has_type: bool
    has_init: bool
    init: i32
    span: ValkyrieSpan
}

structure ValkyrieRoot {
    statements: [i32]
}

structure ValkyrieModule {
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
}

micro empty_valkyrie_module(path: utf8) -> ValkyrieModule {
    return ValkyrieModule {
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
        match_arms: []
    }
}
