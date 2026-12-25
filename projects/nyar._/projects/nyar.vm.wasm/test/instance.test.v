namespace nyar.vm.wasm;

using nyar.vm.wasm;
using std.types.{Result, Fine, Fail, Some, None};

micro instance_empty_sig() -> WasmFuncType {
    return WasmFuncType { parameters: [], results: [] }
}

micro memory_global_module() -> WasmModule {
    return WasmModule {
        types: [instance_empty_sig()],
        imports: [],
        functions: [0],
        tables: [],
        memories: [WasmMemoryType { limits: WasmLimits { minimum: 1, maximum: Some(4 as u64) } }],
        globals: [WasmGlobalType { value_type: I32, mutable: true }],
        exports: [],
        start: None
    }
}

micro is_start_trap(error: WasmInstantiationError) -> bool {
    match error {
        case StartTrap { trap }: true
        else: false
    }
}

micro is_reject_unpublished(error: WasmInstantiationError) -> bool {
    match error {
        case RejectUnpublishedInstance: true
        else: false
    }
}

micro is_already_published(error: WasmInstantiationError) -> bool {
    match error {
        case InstanceAlreadyPublished: true
        else: false
    }
}

micro trap_is_unreachable(error: WasmInstantiationError) -> bool {
    match error {
        case StartTrap { trap }:
            match trap {
                case Unreachable: true
                else: false
            }
        else: false
    }
}

micro publish_one(mut store: WasmStore) -> Result<WasmInstance, WasmInstantiationError> {
    match wasm_begin_instantiation(memory_global_module(), []) {
        case Fine(prov):
            let mut provisional: WasmProvisional = prov
            match wasm_run_start(provisional, micro(state: WasmProvisional) -> Result<unit, WasmTrap> { return Fine(unit) }) {
                case Fine(unit): return wasm_publish(store, provisional)
                case Fail(error): return Fail(error)
            }
        case Fail(error): return Fail(error)
    }
}

[test]
micro successful_start_publishes_instance_with_minimums() {
    let mut store: WasmStore = wasm_store()
    match wasm_begin_instantiation(memory_global_module(), []) {
        case Fine(prov):
            let mut provisional: WasmProvisional = prov
            match wasm_run_start(provisional, micro(state: WasmProvisional) -> Result<unit, WasmTrap> { return Fine(unit) }) {
                case Fine(unit):
                    match wasm_publish(store, provisional) {
                        case Fine(instance):
                            if instance.memories.length() != 1 { panic("memory instance lost") }
                            if instance.memories⁅0⁆.size != 1 { panic("minimum memory size lost") }
                            if instance.globals.length() != 1 { panic("global instance lost") }
                            if store.published.length() != 1 { panic("instance not published to store") }
                        case Fail(error): panic("published instance rejected")
                    }
                case Fail(error): panic("start should succeed")
            }
        case Fail(error): panic("instantiation allocation failed")
    }
}

[test]
micro two_instances_get_distinct_identity() {
    let mut store: WasmStore = wasm_store()
    let first: WasmInstance = match publish_one(store) {
        Fine(instance): instance
        Fail(error): panic("first instance rejected")
    }
    let second: WasmInstance = match publish_one(store) {
        Fine(instance): instance
        Fail(error): panic("second instance rejected")
    }
    if first.id.value == second.id.value { panic("instance identity reused") }
    if first.generation.value == second.generation.value { panic("instance generation reused") }
}

[test]
micro trap_start_does_not_publish_and_clears_resources() {
    let mut store: WasmStore = wasm_store()
    match wasm_begin_instantiation(memory_global_module(), []) {
        case Fine(prov):
            let mut provisional: WasmProvisional = prov
            let start_failed: Result<unit, WasmInstantiationError> = wasm_run_start(
                provisional,
                micro(state: WasmProvisional) -> Result<unit, WasmTrap> { return Fail(Unreachable) }
            )
            match start_failed {
                case Fine(unit): panic("trapping start returned normally")
                case Fail(error):
                    if !is_start_trap(error) || !trap_is_unreachable(error) { panic("trap cause lost") }
            }
            match wasm_publish(store, provisional) {
                case Fine(instance): panic("half-initialized instance published")
                case Fail(error):
                    if !is_reject_unpublished(error) { panic("expected unpublished rejection") }
                    if provisional.memories.length() != 0 { panic("allocated memory not cleaned") }
                    if provisional.globals.length() != 0 { panic("allocated global not cleaned") }
            }
            if store.published.length() != 0 { panic("failed start left a published instance") }
        case Fail(error): panic("instantiation allocation failed")
    }
}

[test]
micro unpublished_instance_is_rejected() {
    let mut store: WasmStore = wasm_store()
    match wasm_begin_instantiation(memory_global_module(), []) {
        case Fine(prov):
            let mut provisional: WasmProvisional = prov
            match wasm_publish(store, provisional) {
                case Fine(instance): panic("instance published without start")
                case Fail(error):
                    if !is_reject_unpublished(error) { panic("expected unpublished rejection") }
            }
        case Fail(error): panic("instantiation allocation failed")
    }
}

[test]
micro published_instance_cannot_be_published_again() {
    let mut store: WasmStore = wasm_store()
    match wasm_begin_instantiation(memory_global_module(), []) {
        case Fine(prov):
            let mut provisional: WasmProvisional = prov
            match wasm_run_start(provisional, micro(state: WasmProvisional) -> Result<unit, WasmTrap> { return Fine(unit) }) {
                case Fine(unit):
                    match wasm_publish(store, provisional) {
                        case Fine(_): ()
                        case Fail(error): panic("first publish rejected")
                    }
                    match wasm_publish(store, provisional) {
                        case Fine(instance): panic("second publish accepted")
                        case Fail(error):
                            if !is_already_published(error) { panic("expected already-published rejection") }
                    }
                case Fail(error): panic("start should succeed")
            }
        case Fail(error): panic("instantiation allocation failed")
    }
}
