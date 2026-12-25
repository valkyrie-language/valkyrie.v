namespace nyar.vm.wasm;

using nyar.vm.wasm;
using std.types.{Result, Fine, Fail, Option, Some, None};

micro add_sig() -> WasmFuncType {
    return WasmFuncType { parameters: [I32, I32], results: [I32] }
}

micro mismatched_sig() -> WasmFuncType {
    return WasmFuncType { parameters: [I64], results: [I32] }
}

micro func_request(sig: WasmFuncType) -> WasmImport {
    return WasmImport {
        module: "env", name: "add", descriptor: ImportFunc { sig: sig }
    }
}

micro func_provider(sig: WasmFuncType) -> WasmHostImport {
    return WasmHostImport {
        module: "env", name: "add", descriptor: ImportFunc { sig: sig }
    }
}

micro expect_import_fail(requests: [WasmImport], providers: [WasmHostImport], want: WasmImportMatchError) {
    match wasm_match_imports(requests, providers) {
        case Fine(bound): panic("import should not bind")
        case Fail(error):
            if !import_error_matches(error, want) { panic("unexpected import match error") }
    }
}

micro import_error_matches(left: WasmImportMatchError, right: WasmImportMatchError) -> bool {
    match left {
        case MissingImport { module: m, name: n }:
            match right {
                case MissingImport { module: rm, name: rn }: m == rm && n == rn
                else: false
            }
        case KindMismatch { module: m, name: n }:
            match right {
                case KindMismatch { module: rm, name: rn }: m == rm && n == rn
                else: false
            }
        case FunctionTypeMismatch { module: m, name: n }:
            match right {
                case FunctionTypeMismatch { module: rm, name: rn }: m == rm && n == rn
                else: false
            }
        case LimitsMismatch { module: m, name: n }:
            match right {
                case LimitsMismatch { module: rm, name: rn }: m == rm && n == rn
                else: false
            }
        case GlobalTypeMismatch { module: m, name: n }:
            match right {
                case GlobalTypeMismatch { module: rm, name: rn }: m == rm && n == rn
                else: false
            }
        case TableElementTypeMismatch { module: m, name: n }:
            match right {
                case TableElementTypeMismatch { module: rm, name: rn }: m == rm && n == rn
                else: false
            }
        case MutabilityMismatch { module: m, name: n }:
            match right {
                case MutabilityMismatch { module: rm, name: rn }: m == rm && n == rn
                else: false
            }
    }
}

[test]
micro missing_import_fails_before_start() {
    let request: WasmImport = func_request(add_sig())
    expect_import_fail([request], [], MissingImport { module: "env", name: "add" })
}

[test]
micro function_signature_mismatch_rejected() {
    let request: WasmImport = func_request(add_sig())
    let provider: WasmHostImport = func_provider(mismatched_sig())
    expect_import_fail([request], [provider], FunctionTypeMismatch { module: "env", name: "add" })
}

[test]
micro memory_minimum_smaller_rejected() {
    let request: WasmImport = WasmImport {
        module: "env", name: "mem",
        descriptor: ImportMemory { memory: WasmMemoryType { limits: WasmLimits { minimum: 2, maximum: Some(8 as u64) } } }
    }
    let provider: WasmHostImport = WasmHostImport {
        module: "env", name: "mem",
        descriptor: ImportMemory { memory: WasmMemoryType { limits: WasmLimits { minimum: 1, maximum: Some(8 as u64) } } }
    }
    expect_import_fail([request], [provider], LimitsMismatch { module: "env", name: "mem" })
}

[test]
micro memory_unlimited_provider_rejected_for_bounded_requirement() {
    let request: WasmImport = WasmImport {
        module: "env", name: "mem",
        descriptor: ImportMemory { memory: WasmMemoryType { limits: WasmLimits { minimum: 2, maximum: Some(8 as u64) } } }
    }
    let provider: WasmHostImport = WasmHostImport {
        module: "env", name: "mem",
        descriptor: ImportMemory { memory: WasmMemoryType { limits: WasmLimits { minimum: 2, maximum: None } } }
    }
    expect_import_fail([request], [provider], LimitsMismatch { module: "env", name: "mem" })
}

[test]
micro global_mutability_mismatch_rejected() {
    let request: WasmImport = WasmImport {
        module: "env", name: "g",
        descriptor: ImportGlobal { global: WasmGlobalType { value_type: I32, mutable: true } }
    }
    let provider: WasmHostImport = WasmHostImport {
        module: "env", name: "g",
        descriptor: ImportGlobal { global: WasmGlobalType { value_type: I32, mutable: false } }
    }
    expect_import_fail([request], [provider], MutabilityMismatch { module: "env", name: "g" })
}

[test]
micro global_type_mismatch_rejected() {
    let request: WasmImport = WasmImport {
        module: "env", name: "g",
        descriptor: ImportGlobal { global: WasmGlobalType { value_type: I32, mutable: true } }
    }
    let provider: WasmHostImport = WasmHostImport {
        module: "env", name: "g",
        descriptor: ImportGlobal { global: WasmGlobalType { value_type: I64, mutable: true } }
    }
    expect_import_fail([request], [provider], GlobalTypeMismatch { module: "env", name: "g" })
}

[test]
micro table_element_type_mismatch_rejected() {
    let request: WasmImport = WasmImport {
        module: "env", name: "tbl",
        descriptor: ImportTable { table: WasmTableType { element_type: FuncRef, limits: WasmLimits { minimum: 1, maximum: None } } }
    }
    let provider: WasmHostImport = WasmHostImport {
        module: "env", name: "tbl",
        descriptor: ImportTable { table: WasmTableType { element_type: ExternRef, limits: WasmLimits { minimum: 1, maximum: None } } }
    }
    expect_import_fail([request], [provider], TableElementTypeMismatch { module: "env", name: "tbl" })
}

[test]
micro kind_mismatch_rejected() {
    let request: WasmImport = func_request(add_sig())
    let provider: WasmHostImport = WasmHostImport {
        module: "env", name: "add",
        descriptor: ImportMemory { memory: WasmMemoryType { limits: WasmLimits { minimum: 1, maximum: None } } }
    }
    expect_import_fail([request], [provider], KindMismatch { module: "env", name: "add" })
}

[test]
micro matching_imports_bind_successfully() {
    let request: WasmImport = func_request(add_sig())
    let provider: WasmHostImport = func_provider(add_sig())
    match wasm_match_imports([request], [provider]) {
        case Fine(bound):
            if bound.length() != 1 { panic("binding lost") }
        case Fail(error): panic("compatible import rejected")
    }
}
