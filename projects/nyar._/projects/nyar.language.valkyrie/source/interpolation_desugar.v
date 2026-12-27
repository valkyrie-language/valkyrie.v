namespace nyar.language.valkyrie;

using nyar.language.valkyrie;
using std.collection.{ArrayList};
using std.data.text.valkyrie;

# 语言层插值展开：数据读取层只给出 `Interpolation { segments }`；
# `display` 方法名、`++` 运算符拼写以及求值顺序由 Valkyrie 前端在此确定，
# 随后由统一成员 Binder 绑定实际声明，不在数据层提前决定语义。
micro valkyrie_desugar_module_interpolations(module: ValkyrieModule) -> ValkyrieModule {
    let mut out: ArrayList<ValkyrieExpression> = ArrayList::new(module.expressions.length())
    let mut index: usize = 0
    while index < module.expressions.length() {
        out.push(module.expressions⁅index⁆)
        index = index + 1
    }
    index = 0
    while index < module.expressions.length() {
        let original: ValkyrieExpression = module.expressions⁅index⁆
        match original.kind {
            case Interpolation { segments }:
                let mut converted: ArrayList<i32> = ArrayList::new(segments.length())
                let mut segment_index: usize = 0
                while segment_index < segments.length() {
                    let segment_id: i32 = segments⁅segment_index⁆
                    let segment_expr: ValkyrieExpression = out⁅segment_id as usize⁆
                    match segment_expr.kind {
                        case InterpolationHole { value }:
                            let field_id: i32 = out.length() as i32
                            out.push(ValkyrieExpression {
                                kind: Field { object: value, field: "display" },
                                span: segment_expr.span,
                                form: Ordinary
                            })
                            let call_id: i32 = out.length() as i32
                            out.push(ValkyrieExpression {
                                kind: Call { callee: field_id, arguments: [] },
                                span: segment_expr.span,
                                form: Ordinary
                            })
                            converted.push(call_id)
                        else:
                            converted.push(segment_id)
                    }
                    segment_index = segment_index + 1
                }
                if converted.length() == 0 {
                    out⁅index⁆ = ValkyrieExpression {
                        kind: StringLiteral { value: "", quote: '\u0022', quote_prefix: "", template: true },
                        span: original.span,
                        form: original.form
                    }
                }
                else if converted.length() == 1 {
                    let only: ValkyrieExpression = out⁅converted⁅0⁆ as usize⁆
                    out⁅index⁆ = ValkyrieExpression {
                        kind: only.kind,
                        span: original.span,
                        form: original.form
                    }
                }
                else {
                    let mut result_id: i32 = converted⁅0⁆
                    segment_index = 1
                    while segment_index < converted.length() {
                        let right_id: i32 = converted⁅segment_index⁆
                        let right_expr: ValkyrieExpression = out⁅right_id as usize⁆
                        let is_last: bool = segment_index + 1 == converted.length()
                        if is_last {
                            out⁅index⁆ = ValkyrieExpression {
                                kind: InfixCall {
                                    spelling: "++",
                                    operator_span: right_expr.span,
                                    left: result_id,
                                    right: right_id
                                },
                                span: original.span,
                                form: Infix
                            }
                            result_id = index as i32
                        }
                        else {
                            let next_id: i32 = out.length() as i32
                            out.push(ValkyrieExpression {
                                kind: InfixCall {
                                    spelling: "++",
                                    operator_span: right_expr.span,
                                    left: result_id,
                                    right: right_id
                                },
                                span: original.span,
                                form: Infix
                            })
                            result_id = next_id
                        }
                        segment_index = segment_index + 1
                    }
                }
            else:
                ()
        }
        index = index + 1
    }
    return ValkyrieModule {
        file_attributes: module.file_attributes,
        attributes: module.attributes,
        path: module.path,
        namespace_path: module.namespace_path,
        is_primary_namespace: module.is_primary_namespace,
        imports: module.imports,
        functions: module.functions,
        structures: module.structures,
        unites: module.unites,
        enum_declarations: module.enum_declarations,
        flag_declarations: module.flag_declarations,
        traits: module.traits,
        trait_impls: module.trait_impls,
        constants: module.constants,
        expressions: out.to_array(),
        statements: module.statements,
        blocks: module.blocks,
        patterns: module.patterns,
        match_arms: module.match_arms,
        type_syntaxes: module.type_syntaxes
    }
}
