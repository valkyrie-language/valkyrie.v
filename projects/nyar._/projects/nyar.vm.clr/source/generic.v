namespace nyar.vm.clr;

using nyar.vm.clr;
using std.types.{Result, Fine, Fail};

# 类型实参引用已解析类型；值实参引用已绑定的常量身份。格式层解码结果以这些身份传入，
# 本包不解析字节，也不内置可闭合类型表。
structure ClrTypeRef {
    token: ClrToken
    signature: ClrSignatureId
}

structure ClrGenericValueId { value: u64 }

unite ClrGenericArg {
    Type { target: ClrTypeRef }
    Value { constant: ClrGenericValueId }
}

# 泛型定义的可闭合描述：声明 arity 与形式签名；约束与签名匹配由注入谓词判定。
structure ClrGenericDefinition {
    token: ClrToken
    arity: u32
    signature: ClrSignatureId
}

# 通过检查的闭合才发布；未通过检查的实参组合不进入调用上下文。
structure ClrGenericClosure {
    definition: ClrToken
    signature: ClrSignatureId
    arguments: [ClrGenericArg]
    context: ClrGenericContextId
}

enums ClrGenericError {
    ArityMismatch
    SignatureMismatch
    ConstraintViolation
}

# 谓词由宿主/关系层提供：编译器不据声明推断类型类别、约束或运算能力。
structure ClrGenericPolicy {
    constraint: micro(ClrGenericDefinition, ClrGenericArg) -> bool
    signature: micro(ClrGenericDefinition, ClrGenericArg) -> bool
}

micro clr_table_kind_same(left: ClrTableKind, right: ClrTableKind) -> bool {
    match left {
        case Assembly:
            match right {
                case Assembly: ()
                else: return false
            }
        case Module:
            match right {
                case Module: ()
                else: return false
            }
        case TypeDef:
            match right {
                case TypeDef: ()
                else: return false
            }
        case Field:
            match right {
                case Field: ()
                else: return false
            }
        case MethodDef:
            match right {
                case MethodDef: ()
                else: return false
            }
    }
    return true
}

micro clr_generic_arg_same(left: ClrGenericArg, right: ClrGenericArg) -> bool {
    match left {
        case Type { target: l_target }:
            match right {
                case Type { target: r_target }:
                    if l_target.signature.value != r_target.signature.value { return false }
                    if !clr_table_kind_same(l_target.token.table, r_target.token.table) { return false }
                    return l_target.token.row == r_target.token.row
                else: return false
            }
        case Value { constant: l_constant }:
            match right {
                case Value { constant: r_constant }: return l_constant.value == r_constant.value
                else: return false
            }
    }
}

# 同一方法/类型定义以不同实参闭合属于不同调用上下文；闭包身份包含定义 + 实参。
micro clr_same_closure(left: ClrGenericClosure, right: ClrGenericClosure) -> bool {
    if left.signature.value != right.signature.value { return false }
    if !clr_table_kind_same(left.definition.table, right.definition.table) { return false }
    if left.definition.row != right.definition.row { return false }
    if left.arguments.length() != right.arguments.length() { return false }
    let mut index: usize = 0
    while index < left.arguments.length() {
        if !clr_generic_arg_same(left.arguments⁅index⁆, right.arguments⁅index⁆) { return false }
        index = index + 1
    }
    return true
}

# 实例化检查：先核对 arity，再逐实参核对签名与约束；只有全部通过才发布闭合。
# 任一检查失败都返回错误，不产出半成品闭合，也不重试。
micro clr_instantiate_checked(
    definition: ClrGenericDefinition,
    arguments: [ClrGenericArg],
    context: ClrGenericContextId,
    policy: ClrGenericPolicy
) -> Result<ClrGenericClosure, ClrGenericError> {
    if arguments.length() as u32 != definition.arity { return Fail(ArityMismatch) }
    let mut index: usize = 0
    while index < arguments.length() {
        let argument: ClrGenericArg = arguments⁅index⁆
        if !policy.signature(definition, argument) { return Fail(SignatureMismatch) }
        if !policy.constraint(definition, argument) { return Fail(ConstraintViolation) }
        index = index + 1
    }
    return Fine(ClrGenericClosure {
        definition: definition.token,
        signature: definition.signature,
        arguments: arguments,
        context: context
    })
}
