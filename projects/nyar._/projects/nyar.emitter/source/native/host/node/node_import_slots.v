namespace nyar.emitter.native.host.node;

using nyar.emitter.native.host.node;
using nyar.emitter.native.link.{EmitterImportBinder};

# Node-API 导入槽：宿主桥登记 N-API 符号到目标导入表，不涉及任何语言语义。

structure NodeHostImportSlots {
    create_function: usize
    set_property: usize
    create_bigint: usize
    get_boolean: usize
    get_cb_info: usize
    get_bigint: usize
    get_boolean_value: usize
    get_array_length: usize
    get_element: usize
    create_array: usize
    set_element: usize
    get_string_utf8: usize
    create_string_utf8: usize
    throw_type_error: usize
    throw_error: usize
    get_instance_data: usize
    set_instance_data: usize
}

micro node_host_import_slot(imports: EmitterImportBinder, function: utf8) -> usize {
    return imports.ensure("@node:" ++ function, "node.exe", function)
}

micro node_host_import_slots(imports: EmitterImportBinder) -> NodeHostImportSlots {
    return NodeHostImportSlots {
        create_function: node_host_import_slot(imports, "napi_create_function"),
        set_property: node_host_import_slot(imports, "napi_set_named_property"),
        create_bigint: node_host_import_slot(imports, "napi_create_bigint_int64"),
        get_boolean: node_host_import_slot(imports, "napi_get_boolean"),
        get_cb_info: node_host_import_slot(imports, "napi_get_cb_info"),
        get_bigint: node_host_import_slot(imports, "napi_get_value_bigint_int64"),
        get_boolean_value: node_host_import_slot(imports, "napi_get_value_bool"),
        get_array_length: node_host_import_slot(imports, "napi_get_array_length"),
        get_element: node_host_import_slot(imports, "napi_get_element"),
        create_array: node_host_import_slot(imports, "napi_create_array_with_length"),
        set_element: node_host_import_slot(imports, "napi_set_element"),
        get_string_utf8: node_host_import_slot(imports, "napi_get_value_string_utf8"),
        create_string_utf8: node_host_import_slot(imports, "napi_create_string_utf8"),
        throw_type_error: node_host_import_slot(imports, "napi_throw_type_error"),
        throw_error: node_host_import_slot(imports, "napi_throw_error"),
        get_instance_data: node_host_import_slot(imports, "napi_get_instance_data"),
        set_instance_data: node_host_import_slot(imports, "napi_set_instance_data")
    }
}