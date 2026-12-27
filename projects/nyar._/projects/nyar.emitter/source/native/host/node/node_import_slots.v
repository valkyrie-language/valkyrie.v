namespace nyar.emitter.native.host.node;

using nyar.emitter.native.x64.program.{X64ModuleBuilder, X64ImportId};
using std.types.{Result, Fine, Fail};

# 仅登记本组回调实际消费的宿主符号。导入身份由本模块的构建器统一分配。
structure NodeCallbackImports {
    create_function: X64ImportId
    set_property: X64ImportId
    create_bigint: X64ImportId
    get_cb_info: X64ImportId
    library: utf8
    throw_type_error: X64ImportId
    throw_error: X64ImportId
}

micro node_callback_imports(mut builder: X64ModuleBuilder, library: utf8) -> Result<NodeCallbackImports, utf8> {
    let create_function: X64ImportId = match builder.declare_import(library, "napi_create_function") {
        case Fine(value): value
        case Fail(error): return Fail(error)
    }
    let set_property: X64ImportId = match builder.declare_import(library, "napi_set_named_property") {
        case Fine(value): value
        case Fail(error): return Fail(error)
    }
    let create_bigint: X64ImportId = match builder.declare_import(library, "napi_create_bigint_int64") {
        case Fine(value): value
        case Fail(error): return Fail(error)
    }
    let get_cb_info: X64ImportId = match builder.declare_import(library, "napi_get_cb_info") {
        case Fine(value): value
        case Fail(error): return Fail(error)
    }
    let throw_type_error: X64ImportId = match builder.declare_import(library, "napi_throw_type_error") {
        case Fine(value): value
        case Fail(error): return Fail(error)
    }
    let throw_error: X64ImportId = match builder.declare_import(library, "napi_throw_error") {
        case Fine(value): value
        case Fail(error): return Fail(error)
    }
    return Fine(NodeCallbackImports {
        create_function: create_function,
        set_property: set_property,
        create_bigint: create_bigint,
        get_cb_info: get_cb_info,
        library: library,
        throw_type_error: throw_type_error,
        throw_error: throw_error
    })
}
