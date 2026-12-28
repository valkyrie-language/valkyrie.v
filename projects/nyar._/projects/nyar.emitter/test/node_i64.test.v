namespace nyar.emitter.native.host.node;

using nyar.emitter.native.host.node;
using nyar.emitter.native.x64.program;
using std.types.{Some, Result, Fine, Fail};

micro node_expect_invalid_export(result: Result<bool, utf8>) -> unit {
    match result {
        case Fine(_): panic("invalid Node export accepted")
        case Fail(_): ()
    }
}

[test]
micro test_node_host_names() -> unit {
    if node_host_public_name("pick_number", CamelCase) != "pickNumber" { panic("wrong camel case") }
    if node_host_public_name("pick_number", SnakeCase) != "pick_number" { panic("wrong snake case") }
    if node_host_public_name("pick_常量", CamelCase) != "pick常量" { panic("changed non-ASCII text") }
}

[test]
micro test_node_i64_export_contract() -> unit {
    let mut builder: X64ModuleBuilder = x64_builder()
    let inputs: [X64Scalar] = [I64]
    let function: X64FunctionId = builder.declare_function(X64Signature { parameters: inputs, returns: Some(I64) })
    let block: X64BlockId = builder.create_block(function).unwrap()
    let value: X64ValueId = builder.parameter(function, block, 0, I64).unwrap()
    builder.terminate(function, block, ReturnValue { value: value }).unwrap()
    let one: [NodeParameter] = [SignedBigInt]
    let none: [NodeParameter] = []
    let target: NodeExport = NodeExport { name: "identity", function: function, parameters: one }
    let valid: [NodeExport] = [target]
    let duplicate: [NodeExport] = [target, target]
    let wrong: [NodeExport] = [NodeExport { name: "bad", function: function, parameters: none }]
    node_expect_invalid_export(node_wrap_exports(builder, valid, "", false))
    node_expect_invalid_export(node_wrap_exports(builder, duplicate, "host", false))
    node_expect_invalid_export(node_wrap_exports(builder, wrong, "host", false))
    node_expect_invalid_export(node_wrap_exports(builder, valid, "host", true))
    if builder.imports.length() != 0 || builder.functions.length() != 1 { panic("rejection mutated module") }
    node_wrap_exports(builder, valid, "host", false).unwrap()
    let module: X64Module = builder.finish().unwrap()
    if module.exports.length() != 1 || module.exports⁅0⁆.name != "napi_register_module_v1" {
        panic("expected only the Node registration export")
    }
    if module.exports⁅0⁆.function.value != module.entry.value { panic("wrong Node module entry") }
    let mut index: usize = 0
    while index < module.imports.length() {
        if module.imports⁅index⁆.library != "host" { panic("ignored Node host import contract") }
        index = index + 1
    }
}

[test]
micro test_node_utf8_requires_two_words() -> unit {
    let mut builder: X64ModuleBuilder = x64_builder()
    let text: [NodeParameter] = [BorrowedUtf8]
    let incomplete: [X64Scalar] = [I64]
    let bad: X64FunctionId = builder.declare_function(X64Signature { parameters: incomplete, returns: Some(I64) })
    let start: X64BlockId = builder.create_block(bad).unwrap()
    let zero: X64ValueId = builder.integer_constant(bad, start, 0).unwrap()
    builder.terminate(bad, start, ReturnValue { value: zero }).unwrap()
    let wrong: [NodeExport] = [NodeExport { name: "bad", function: bad, parameters: text }]
    node_expect_invalid_export(node_wrap_exports(builder, wrong, "host", false))
    let words: [X64Scalar] = [I64, I64]
    let function: X64FunctionId = builder.declare_function(X64Signature { parameters: words, returns: Some(I64) })
    let entry: X64BlockId = builder.create_block(function).unwrap()
    let length: X64ValueId = builder.parameter(function, entry, 1, I64).unwrap()
    builder.terminate(function, entry, ReturnValue { value: length }).unwrap()
    let valid: [NodeExport] = [NodeExport { name: "byteLength", function: function, parameters: text }]
    node_wrap_exports(builder, valid, "host", false).unwrap()
    let module: X64Module = builder.finish().unwrap()
    let mut index: usize = 0
    while index < module.imports.length() {
        if module.imports⁅index⁆.symbol == "napi_get_value_bigint_int64" { panic("unused BigInt input dependency") }
        index = index + 1
    }
}
