namespace nyar.vm.wasm;

using nyar.vm.wasm;
using std.types.{Some, None};

[test]
micro unbounded_import_does_not_satisfy_a_maximum() {
    let wanted: WasmLimits = WasmLimits { minimum: 1, maximum: Some(8 as u64) }
    let open: WasmLimits = WasmLimits { minimum: 2, maximum: None }
    let smaller: WasmLimits = WasmLimits { minimum: 2, maximum: Some(4 as u64) }
    if wasm_limits_match(wanted, open) { panic("missing maximum") }
    if !wasm_limits_match(wanted, smaller) { panic("valid import") }
    if !wasm_memory_range(32, 32, 0) || wasm_memory_range(32, 32, 1) { panic("end boundary") }
    if wasm_memory_range(32, 31, 18446744073709551615 as u64) { panic("wrapped range") }
}
