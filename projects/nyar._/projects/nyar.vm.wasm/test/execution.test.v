namespace nyar.vm.wasm;

using nyar.vm.wasm;
using std.types.{Result, Fine, Fail, Option, Some, None};
using std.collection.{ArrayList};

micro exec_empty_sig() -> WasmFuncType {
    return WasmFuncType { parameters: [], results: [] }
}

micro i32_sig() -> WasmFuncType {
    return WasmFuncType { parameters: [I32], results: [] }
}

micro plain_module() -> WasmModule {
    return WasmModule {
        types: [exec_empty_sig()],
        imports: [],
        functions: [0],
        tables: [],
        memories: [],
        globals: [],
        exports: [],
        start: None
    }
}

micro publish_plain_instance(mut store: WasmStore) -> Result<WasmInstance, WasmInstantiationError> {
    match wasm_begin_instantiation(plain_module(), []) {
        case Fine(prov):
            let mut provisional: WasmProvisional = prov
            match wasm_run_start(provisional, micro(state: WasmProvisional) -> Result<unit, WasmTrap> { return Fine(unit) }) {
                case Fine(unit): return wasm_publish(store, provisional)
                case Fail(error): return Fail(error)
            }
        case Fail(error): return Fail(error)
    }
}

micro result_failed<T>(result: Result<T, WasmTrap>) -> bool {
    match result {
        case Fine(value): false
        case Fail(trap): true
    }
}

micro result_is_trap<T>(result: Result<T, WasmTrap>, want: WasmTrap) -> bool {
    match result {
        case Fine(value): false
        case Fail(trap):
            match want {
                case MemoryOutOfBounds:
                    match trap {
                        case MemoryOutOfBounds: true
                        else: false
                    }
                case TableOutOfBounds:
                    match trap {
                        case TableOutOfBounds: true
                        else: false
                    }
                case NullTableEntry:
                    match trap {
                        case NullTableEntry: true
                        else: false
                    }
                case IndirectCallTypeMismatch:
                    match trap {
                        case IndirectCallTypeMismatch: true
                        else: false
                    }
                case StackExhausted:
                    match trap {
                        case StackExhausted: true
                        else: false
                    }
                case ArgumentMismatch:
                    match trap {
                        case ArgumentMismatch: true
                        else: false
                    }
                case IdentityMismatch:
                    match trap {
                        case IdentityMismatch: true
                        else: false
                    }
                else: false
            }
    }
}

[test]
micro memory_check_accepts_in_range_and_rejects_out_of_bounds() {
    let memory: WasmMemoryInstance = WasmMemoryInstance {
        limits: WasmLimits { minimum: 1, maximum: None },
        size: 32
    }
    if result_failed(wasm_memory_check(memory, 0, 32)) { panic("full range trapped") }
    if result_failed(wasm_memory_check(memory, 32, 0)) { panic("end offset zero length trapped") }
    let past_end: Result<unit, WasmTrap> = wasm_memory_check(memory, 32, 1)
    if !result_is_trap(past_end, MemoryOutOfBounds) { panic("one past end not MemoryOutOfBounds") }
    let wrapped: Result<unit, WasmTrap> = wasm_memory_check(memory, 31, 18446744073709551615 as u64)
    if !result_is_trap(wrapped, MemoryOutOfBounds) { panic("wrapped access not MemoryOutOfBounds") }
}

[test]
micro table_entry_checks_range_and_null() {
    let mut entries: ArrayList<Option<u32>> = ArrayList::new(2)
    entries.push(None)
    entries.push(Some(3 as u32))
    let table: WasmTableInstance = WasmTableInstance {
        element_type: FuncRef,
        limits: WasmLimits { minimum: 2, maximum: None },
        size: 2,
        entries: entries
    }
    match wasm_table_entry(table, 1) {
        case Fine(entry):
            match entry {
                Some(function): if function != 3 { panic("table entry lost") }
                None: panic("expected populated entry")
            }
        case Fail(trap): panic("in-range table entry trapped")
    }
    match wasm_table_entry(table, 0) {
        case Fine(entry):
            let is_null: bool = match entry {
                case None: true
                else: false
            }
            if !is_null { panic("expected null entry") }
        case Fail(trap): panic("null entry lookup trapped")
    }
    let out_of_range: Result<Option<u32>, WasmTrap> = wasm_table_entry(table, 2)
    if !result_is_trap(out_of_range, TableOutOfBounds) { panic("out-of-range table index not TableOutOfBounds") }
}

[test]
micro indirect_call_checks_null_sig_and_match() {
    let sig: WasmFuncType = exec_empty_sig()
    let mismatched: WasmFuncType = i32_sig()

    let null_entry: Result<u32, WasmTrap> = wasm_indirect_call_check(None, sig, Some(sig))
    if !result_is_trap(null_entry, NullTableEntry) { panic("null table entry not NullTableEntry") }

    let unresolved: Result<u32, WasmTrap> = wasm_indirect_call_check(Some(3), sig, None)
    if !result_is_trap(unresolved, IndirectCallTypeMismatch) { panic("unresolved sig not IndirectCallTypeMismatch") }

    let sig_mismatch: Result<u32, WasmTrap> = wasm_indirect_call_check(Some(3), sig, Some(mismatched))
    if !result_is_trap(sig_mismatch, IndirectCallTypeMismatch) { panic("sig mismatch not IndirectCallTypeMismatch") }

    match wasm_indirect_call_check(Some(3), sig, Some(sig)) {
        case Fine(function): if function != 3 { panic("resolved function lost") }
        case Fail(trap): panic("matching indirect call trapped")
    }
}

[test]
micro operand_stack_enforces_depth_budget() {
    let mut stack: WasmOperandStack = wasm_operand_stack(2)
    if result_failed(stack.push(I32 { value: 1 })) { panic("first push rejected") }
    if result_failed(stack.push(I32 { value: 2 })) { panic("second push rejected") }
    let third: Result<unit, WasmTrap> = stack.push(I32 { value: 3 })
    if !result_is_trap(third, StackExhausted) { panic("stack overflow not StackExhausted") }
    let popped: Option<WasmValue> = stack.pop()
    if popped.is_none() { panic("pop returned empty") }
    if stack.length() != 1 { panic("stack depth lost") }
}

[test]
micro invoke_check_verifies_identity_and_arguments() {
    let mut store: WasmStore = wasm_store()
    let instance: WasmInstance = match publish_plain_instance(store) {
        Fine(instance): instance
        Fail(error): panic("plain instance rejected")
    }

    let ok_exported: WasmExportedFunction = WasmExportedFunction {
        instance: instance.id, func_index: 0, sig: exec_empty_sig()
    }
    match wasm_invoke_check(instance, ok_exported, []) {
        case Fine(frame):
            if frame.function_index != 0 { panic("frame target lost") }
        case Fail(trap): panic("valid invoke rejected")
    }

    let wrong_identity: WasmExportedFunction = WasmExportedFunction {
        instance: WasmInstanceId { value: 99 }, func_index: 0, sig: exec_empty_sig()
    }
    let identity_result: Result<WasmFrame, WasmTrap> = wasm_invoke_check(instance, wrong_identity, [])
    if !result_is_trap(identity_result, IdentityMismatch) { panic("identity mismatch not IdentityMismatch") }

    let count_exported: WasmExportedFunction = WasmExportedFunction {
        instance: instance.id, func_index: 0, sig: i32_sig()
    }
    let count_result: Result<WasmFrame, WasmTrap> = wasm_invoke_check(instance, count_exported, [])
    if !result_is_trap(count_result, ArgumentMismatch) { panic("argument count mismatch not ArgumentMismatch") }

    let type_result: Result<WasmFrame, WasmTrap> = wasm_invoke_check(
        instance, count_exported, [I64 { value: 7 }]
    )
    if !result_is_trap(type_result, ArgumentMismatch) { panic("argument type mismatch not ArgumentMismatch") }
}
