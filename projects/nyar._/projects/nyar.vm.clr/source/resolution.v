namespace nyar.vm.clr;

using nyar.vm.clr;
using std.types.{Result, Fine, Fail, Option, Some, None};

# 模块实例身份在装载上下文内分配，不复用已卸载模块的身份。
# 元数据读取器已把 MethodDef token 解为对应表的行号。这里只处理该表，不按名字绑定。
# 不同模块的同行号不是同一方法；同一方法的不同泛型闭合实参也属于不同键，未核对约束与签名前不能授予调用权限。
structure ClrLoadContextId { value: u64 }
structure ClrModuleId { value: u64 }
structure ClrMethodRow { value: u32 }
structure ClrGenericContextId { value: u64 }

structure ClrModuleScope {
    context: ClrLoadContextId
    module: ClrModuleId
    method_count: u32
}

structure ClrMethodKey {
    context: ClrLoadContextId
    module: ClrModuleId
    definition: ClrMethodRow
    arguments: ClrGenericContextId
}

enums ClrResolutionError {
    NilMethod
    MethodOutsideModule
}

# 行号从 1 开始。成功只建立解析键，不授予调用权限；实际调用还须检查签名与泛型约束。
micro clr_method_key(scope: ClrModuleScope, row: ClrMethodRow, arguments: ClrGenericContextId) -> Result<ClrMethodKey, ClrResolutionError> {
    if row.value == 0 { return Fail(NilMethod) }
    if row.value > scope.method_count { return Fail(MethodOutsideModule) }
    return Fine(ClrMethodKey {
        context: scope.context, module: scope.module, definition: row, arguments: arguments
    })
}

micro clr_same_method(left: ClrMethodKey, right: ClrMethodKey) -> bool {
    return left.context.value == right.context.value && left.module.value == right.module.value
        && left.definition.value == right.definition.value && left.arguments.value == right.arguments.value
}

# 类型/字段解析复用同一作用域与行号规则；错误独立分类，不改动既有 ClrResolutionError 语义。
enums ClrMemberResolveError {
    NilRow
    RowOutsideModule
    UnknownTable
}

# 方法解析：先在模块成员表内按表种类 + 行号定位，再装配解析键；不按名字绑定。
# 泛型闭合身份由实例化阶段填入；未通过实例化检查的闭合不带入调用键。
micro clr_resolve_method(
    scope: ClrModuleScope,
    token: ClrToken,
    arguments: ClrGenericContextId,
    table: ClrMemberTable
) -> Result<ClrMethodKey, ClrResolutionError> {
    match table.method(token) {
        case Some(definition):
            return clr_method_key(scope, ClrMethodRow { value: definition.token.row }, arguments)
        case None: return Fail(MethodOutsideModule)
    }
}

micro clr_resolve_type(scope: ClrModuleScope, token: ClrToken, table: ClrMemberTable) -> Result<ClrTypeRef, ClrMemberResolveError> {
    match token.table {
        case TypeDef: ()
        else: return Fail(UnknownTable)
    }
    if token.row == 0 { return Fail(NilRow) }
    match table.type(token) {
        case Some(row): return Fine(ClrTypeRef { token: row.token, signature: row.signature })
        case None: return Fail(RowOutsideModule)
    }
}

micro clr_resolve_field(scope: ClrModuleScope, token: ClrToken, table: ClrMemberTable) -> Result<ClrFieldRow, ClrMemberResolveError> {
    match token.table {
        case Field: ()
        else: return Fail(UnknownTable)
    }
    if token.row == 0 { return Fail(NilRow) }
    match table.field(token) {
        case Some(row): return Fine(row)
        case None: return Fail(RowOutsideModule)
    }
}
