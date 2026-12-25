namespace nyar.vm.clr;

using nyar.vm.clr;
using std.types.{Fine, Fail};

[test]
micro same_token_does_not_alias_other_modules() {
    let context: ClrLoadContextId = ClrLoadContextId { value: 9 }
    let a: ClrModuleScope = ClrModuleScope { context: context, module: ClrModuleId { value: 1 }, method_count: 1 }
    let b: ClrModuleScope = ClrModuleScope { context: context, module: ClrModuleId { value: 2 }, method_count: 1 }
    let args: ClrGenericContextId = ClrGenericContextId { value: 4 }
    let row: ClrMethodRow = ClrMethodRow { value: 1 }
    let left: ClrMethodKey = clr_method_key(a, row, args).unwrap()
    let right: ClrMethodKey = clr_method_key(b, row, args).unwrap()
    if clr_same_method(left, right) { panic("module lost") }
    match clr_method_key(a, ClrMethodRow { value: 2 }, args) {
        case Fail(reason): ()
        else: panic("out of range")
    }
}
