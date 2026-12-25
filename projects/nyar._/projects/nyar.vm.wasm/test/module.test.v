namespace nyar.vm.wasm;

using nyar.vm.wasm;
using std.types.{Result, Fine, Fail, Some, None};

micro module_empty_sig() -> WasmFuncType {
    return WasmFuncType { parameters: [], results: [] }
}

micro i32_to_i32_sig() -> WasmFuncType {
    return WasmFuncType { parameters: [I32], results: [I32] }
}

micro minimal_module() -> WasmModule {
    return WasmModule {
        types: [module_empty_sig()],
        imports: [],
        functions: [0],
        tables: [],
        memories: [],
        globals: [],
        exports: [],
        start: None
    }
}

micro expect_fail_kind(module: WasmModule, want: WasmModuleError) {
    match validate_module(module) {
        case Fine(checked): panic("module should not validate")
        case Fail(error):
            if !module_error_matches(error, want) { panic("unexpected validation error") }
    }
}

micro module_error_matches(left: WasmModuleError, right: WasmModuleError) -> bool {
    match left {
        case TypeIndexOutOfRange { index: a }:
            match right {
                case TypeIndexOutOfRange { index: b }: a == b
                else: false
            }
        case DuplicateImport { module: m, name: n }:
            match right {
                case DuplicateImport { module: rm, name: rn }: m == rm && n == rn
                else: false
            }
        case DuplicateExport { name: n }:
            match right {
                case DuplicateExport { name: rn }: n == rn
                else: false
            }
        case StartIndexOutOfRange { index: a }:
            match right {
                case StartIndexOutOfRange { index: b }: a == b
                else: false
            }
        case StartSignatureMismatch { index: a }:
            match right {
                case StartSignatureMismatch { index: b }: a == b
                else: false
            }
        case LimitsInvalid { index: a }:
            match right {
                case LimitsInvalid { index: b }: a == b
                else: false
            }
        case ExportIndexOutOfRange { name: n, index: a }:
            match right {
                case ExportIndexOutOfRange { name: rn, index: b }: n == rn && a == b
                else: false
            }
    }
}

[test]
micro valid_minimal_module_validates() {
    match validate_module(minimal_module()) {
        case Fine(checked):
            if checked.functions.length() != 1 { panic("module description lost") }
        case Fail(error): panic("valid module rejected")
    }
}

[test]
micro limits_invalid_memory_rejected() {
    let mut module: WasmModule = minimal_module()
    module.memories = [WasmMemoryType { limits: WasmLimits { minimum: 5, maximum: Some(3 as u64) } }]
    expect_fail_kind(module, LimitsInvalid { index: 0 })
}

[test]
micro type_index_out_of_range_rejected() {
    let mut module: WasmModule = minimal_module()
    module.functions = [5]
    expect_fail_kind(module, TypeIndexOutOfRange { index: 5 })
}

[test]
micro duplicate_export_name_rejected() {
    let mut module: WasmModule = minimal_module()
    module.exports = [
        WasmExport { name: "f", kind: Function, index: 0 },
        WasmExport { name: "f", kind: Function, index: 0 }
    ]
    expect_fail_kind(module, DuplicateExport { name: "f" })
}

[test]
micro duplicate_import_name_rejected() {
    let import_one: WasmImport = WasmImport {
        module: "env", name: "f", descriptor: ImportFunc { sig: module_empty_sig() }
    }
    let import_two: WasmImport = WasmImport {
        module: "env", name: "f", descriptor: ImportFunc { sig: module_empty_sig() }
    }
    let mut module: WasmModule = minimal_module()
    module.imports = [import_one, import_two]
    expect_fail_kind(module, DuplicateImport { module: "env", name: "f" })
}

[test]
micro start_index_out_of_range_rejected() {
    let mut module: WasmModule = minimal_module()
    module.start = Some(7)
    expect_fail_kind(module, StartIndexOutOfRange { index: 7 })
}

[test]
micro start_signature_mismatch_rejected() {
    let mut module: WasmModule = minimal_module()
    module.types = [i32_to_i32_sig()]
    module.start = Some(0)
    expect_fail_kind(module, StartSignatureMismatch { index: 0 })
}

[test]
micro export_index_out_of_range_rejected() {
    let mut module: WasmModule = minimal_module()
    module.exports = [WasmExport { name: "f", kind: Function, index: 9 }]
    expect_fail_kind(module, ExportIndexOutOfRange { name: "f", index: 9 })
}
