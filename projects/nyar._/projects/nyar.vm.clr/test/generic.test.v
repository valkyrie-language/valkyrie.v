namespace nyar.vm.clr;

using nyar.vm.clr;
using std.types.{Result, Fine, Fail};

micro allow_all(definition: ClrGenericDefinition, argument: ClrGenericArg) -> bool {
    return true
}

micro deny_signature(definition: ClrGenericDefinition, argument: ClrGenericArg) -> bool {
    return false
}

micro deny_constraint(definition: ClrGenericDefinition, argument: ClrGenericArg) -> bool {
    return false
}

micro sample_definition() -> ClrGenericDefinition {
    return ClrGenericDefinition {
        token: ClrToken { table: MethodDef, row: 1 },
        arity: 1,
        signature: ClrSignatureId { value: 5 }
    }
}

micro type_arg(row: u32, signature: u64) -> ClrGenericArg {
    return Type {
        target: ClrTypeRef {
            token: ClrToken { table: TypeDef, row: row },
            signature: ClrSignatureId { value: signature }
        }
    }
}

micro policy_allow() -> ClrGenericPolicy {
    return ClrGenericPolicy {
        constraint: micro(def: ClrGenericDefinition, arg: ClrGenericArg) -> bool { return allow_all(def, arg) },
        signature: micro(def: ClrGenericDefinition, arg: ClrGenericArg) -> bool { return allow_all(def, arg) }
    }
}

[test]
micro different_closures_are_not_interchangeable() {
    let policy: ClrGenericPolicy = policy_allow()
    let left: ClrGenericClosure = clr_instantiate_checked(
        sample_definition(), [type_arg(1, 2)], ClrGenericContextId { value: 4 }, policy
    ).unwrap()
    let right: ClrGenericClosure = clr_instantiate_checked(
        sample_definition(), [type_arg(2, 3)], ClrGenericContextId { value: 4 }, policy
    ).unwrap()
    if clr_same_closure(left, right) { panic("different closures mixed") }
}

[test]
micro instantiate_rejects_arity_mismatch() {
    let policy: ClrGenericPolicy = policy_allow()
    match clr_instantiate_checked(sample_definition(), [], ClrGenericContextId { value: 4 }, policy) {
        case Fail(reason):
            match reason {
                case ArityMismatch: ()
                else: panic("wrong rejection")
            }
        case Fine(_): panic("arity mismatch accepted")
    }
}

[test]
micro instantiate_rejects_signature_and_constraint() {
    let signature_policy: ClrGenericPolicy = ClrGenericPolicy {
        constraint: micro(def: ClrGenericDefinition, arg: ClrGenericArg) -> bool { return allow_all(def, arg) },
        signature: micro(def: ClrGenericDefinition, arg: ClrGenericArg) -> bool { return deny_signature(def, arg) }
    }
    match clr_instantiate_checked(sample_definition(), [type_arg(1, 2)], ClrGenericContextId { value: 4 }, signature_policy) {
        case Fail(reason):
            match reason {
                case SignatureMismatch: ()
                else: panic("wrong rejection")
            }
        case Fine(_): panic("signature mismatch accepted")
    }
    let constraint_policy: ClrGenericPolicy = ClrGenericPolicy {
        constraint: micro(def: ClrGenericDefinition, arg: ClrGenericArg) -> bool { return deny_constraint(def, arg) },
        signature: micro(def: ClrGenericDefinition, arg: ClrGenericArg) -> bool { return allow_all(def, arg) }
    }
    match clr_instantiate_checked(sample_definition(), [type_arg(1, 2)], ClrGenericContextId { value: 4 }, constraint_policy) {
        case Fail(reason):
            match reason {
                case ConstraintViolation: ()
                else: panic("wrong rejection")
            }
        case Fine(_): panic("constraint violation accepted")
    }
}
