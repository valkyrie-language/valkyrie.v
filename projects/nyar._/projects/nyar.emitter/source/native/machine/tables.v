namespace nyar.emitter.native.machine;

using nyar.emitter.native.machine;
using std.collection.{ArrayList};
using std.types.{Result};

# Native 目标的身份域与表：各类 ID 只在各自表内有效，通过显式记录关联，禁止互相假设编号一致。

structure NativeSignatureId {
    value: u32
}

structure NativeGlobalId {
    value: u32
}

structure NativeDataId {
    value: u32
}

structure NativeImportId {
    value: u32
}

structure NativeExportId {
    value: u32
}

structure NativeFixupId {
    value: u32
}

structure NativeExport {
    id: NativeExportId
    function: NativeFunctionId
    name: utf8
}

structure NativeImportRequest {
    id: NativeImportId
    library: utf8
    symbol: utf8
}

structure NativeGlobalDecl {
    id: NativeGlobalId
    size: u32
    data: NativeDataId
    offset: u32
}

structure NativeDataSection {
    id: NativeDataId
    bytes: [u8]
    writable: bool
}

structure NativeRelocation {
    id: NativeFixupId
    site: u32
    symbol: NativeDataId
}

structure NativeModuleTables {
    functions: [NativeFunction]
    imports: [NativeImportRequest]
    globals: [NativeGlobalDecl]
    data_sections: [NativeDataSection]
    relocations: [NativeRelocation]
}

micro native_import_request(id_value: u32, library: utf8, symbol: utf8) -> NativeImportRequest {
    return NativeImportRequest {
        id: NativeImportId { value: id_value },
        library: library,
        symbol: symbol
    }
}

micro native_module_tables_lookup_function(tables: NativeModuleTables, id: NativeFunctionId) -> i32 {
    let mut index: usize = 0
    while index < tables.functions.length() {
        if tables.functions⁅index⁆.id.value == id.value {
            return index as i32
        }
        index = index + 1
    }
    return -1
}

micro native_module_tables_lookup_import(tables: NativeModuleTables, library: utf8, symbol: utf8) -> i32 {
    let mut index: usize = 0
    while index < tables.imports.length() {
        let item: NativeImportRequest = tables.imports⁅index⁆
        if item.library == library && item.symbol == symbol {
            return index as i32
        }
        index = index + 1
    }
    return -1
}
