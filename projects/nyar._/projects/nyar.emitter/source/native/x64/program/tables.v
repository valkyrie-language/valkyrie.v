namespace nyar.emitter.native.x64.program;

using nyar.emitter.native.x64.program;
using std.collection.{ArrayList};
using std.types.{Result};

# Native 目标的身份域与表：各类 ID 只在各自表内有效，通过显式记录关联，禁止互相假设编号一致。

structure X64SignatureId {
    value: u32
}

structure X64GlobalId {
    value: u32
}

structure X64DataId {
    value: u32
}

structure X64ImportId {
    value: u32
}

structure X64ExportId {
    value: u32
}

structure X64FixupId {
    value: u32
}

structure X64Export {
    id: X64ExportId
    function: X64FunctionId
    name: utf8
}

structure X64ImportRequest {
    id: X64ImportId
    library: utf8
    symbol: utf8
}

structure X64GlobalDecl {
    id: X64GlobalId
    size: u32
    data: X64DataId
    offset: u32
}

structure X64DataSection {
    id: X64DataId
    bytes: [u8]
    writable: bool
}

structure X64Relocation {
    id: X64FixupId
    site: u32
    symbol: X64DataId
}

structure X64ModuleTables {
    functions: [X64Function]
    imports: [X64ImportRequest]
    globals: [X64GlobalDecl]
    data_sections: [X64DataSection]
    relocations: [X64Relocation]
}

micro x64_import_request(id_value: u32, library: utf8, symbol: utf8) -> X64ImportRequest {
    return X64ImportRequest {
        id: X64ImportId { value: id_value },
        library: library,
        symbol: symbol
    }
}

micro x64_module_tables_lookup_function(tables: X64ModuleTables, id: X64FunctionId) -> i32 {
    let mut index: usize = 0
    while index < tables.functions.length() {
        if tables.functions⁅index⁆.id.value == id.value {
            return index as i32
        }
        index = index + 1
    }
    return -1
}

micro x64_module_tables_lookup_import(tables: X64ModuleTables, library: utf8, symbol: utf8) -> i32 {
    let mut index: usize = 0
    while index < tables.imports.length() {
        let item: X64ImportRequest = tables.imports⁅index⁆
        if item.library == library && item.symbol == symbol {
            return index as i32
        }
        index = index + 1
    }
    return -1
}
