namespace nyar.vm.clr;

using nyar.vm.clr;
using std.types.{Result, Fine, Fail, Option, Some, None};

micro valid_table() -> ClrMemberTable {
    let method: ClrMethodDefRow = ClrMethodDefRow {
        token: ClrToken { table: MethodDef, row: 1 },
        arity: 0,
        signature: ClrSignatureId { value: 3 },
        declaring_type: ClrToken { table: TypeDef, row: 1 }
    }
    return ClrMemberTable { types: [], methods: [method], fields: [] }
}

micro valid_description() -> ClrModuleDescription {
    return ClrModuleDescription {
        token: ClrToken { table: Module, row: 1 },
        assembly: ClrSignatureId { value: 2 },
        type_count: 0,
        method_count: 1,
        field_count: 0
    }
}

[test]
micro failed_load_publishes_no_half_module() {
    let mut registry: ClrLoadRegistry = ClrLoadRegistry::new(ClrLoadContextId { value: 1 })
    let empty_table: ClrMemberTable = ClrMemberTable { types: [], methods: [], fields: [] }
    match registry.load_and_validate(valid_description(), empty_table) {
        case Fine(_): panic("half module published")
        case Fail(reason):
            match reason {
                case ValidationFailed: ()
                else: panic("wrong rejection")
            }
    }
    if registry.modules.length() != 0 { panic("partial entry kept") }
}

[test]
micro stale_handle_rejected_after_module_unload() {
    let mut registry: ClrLoadRegistry = ClrLoadRegistry::new(ClrLoadContextId { value: 1 })
    let scope: ClrModuleScope = registry.load_and_validate(valid_description(), valid_table()).unwrap()
    match registry.lookup(scope.module) {
        case Some(_): ()
        case None: panic("loaded module missing")
    }
    match registry.unload_module(scope.module) {
        case Fine(_): ()
        case Fail(_): panic("unload failed")
    }
    match registry.lookup(scope.module) {
        case Some(_): panic("stale handle alive after unload")
        case None: ()
    }
    let reloaded: ClrModuleScope = registry.load_and_validate(valid_description(), valid_table()).unwrap()
    if reloaded.module.value == scope.module.value { panic("module id reused after reload") }
    match registry.lookup(scope.module) {
        case Some(_): panic("old handle revived")
        case None: ()
    }
}

[test]
micro unloaded_context_rejects_old_tokens() {
    let mut registry: ClrLoadRegistry = ClrLoadRegistry::new(ClrLoadContextId { value: 1 })
    let scope: ClrModuleScope = registry.load_and_validate(valid_description(), valid_table()).unwrap()
    registry.unload_context()
    match registry.lookup(scope.module) {
        case Some(_): panic("module revived after context unload")
        case None: ()
    }
    match registry.load_and_validate(valid_description(), valid_table()) {
        case Fine(_): panic("load accepted after context unload")
        case Fail(reason):
            match reason {
                case ContextUnloaded: ()
                else: panic("wrong rejection")
            }
    }
}

[test]
micro same_row_in_two_modules_is_not_aliased() {
    let mut registry: ClrLoadRegistry = ClrLoadRegistry::new(ClrLoadContextId { value: 1 })
    let first: ClrModuleScope = registry.load_and_validate(valid_description(), valid_table()).unwrap()
    let second: ClrModuleScope = registry.load_and_validate(valid_description(), valid_table()).unwrap()
    let row: ClrMethodRow = ClrMethodRow { value: 1 }
    let args: ClrGenericContextId = ClrGenericContextId { value: 4 }
    let left: ClrMethodKey = clr_method_key(first, row, args).unwrap()
    let right: ClrMethodKey = clr_method_key(second, row, args).unwrap()
    if clr_same_method(left, right) { panic("module isolation lost") }
}
