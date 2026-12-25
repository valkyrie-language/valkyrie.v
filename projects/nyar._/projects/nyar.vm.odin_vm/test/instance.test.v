namespace nyar.vm.odin_vm;

using nyar.vm.odin_vm;
using std.collection.{ArrayList};
using std.types.{Result, Fine, Fail, Option, Some, None};

micro instance_test_image() -> OdinModuleImage {
    let func: OdinFunctionDescriptor = OdinFunctionDescriptor {
        index: 0, arity: 1, locals: 2, root_slots: [0], entry: true, raise_edge: None
    }
    let description: OdinModuleDescription = OdinModuleDescription {
        functions: [func], entries: [OdinFunctionIndex { value: 0 }], imports: [], globals: 2
    }
    return OdinModuleImage { description: description, globals: 2, slots: [] }
}

micro test_context(id: u64, globals: u32, tasks: u32) -> OdinInstanceContext {
    return OdinInstanceContext {
        instance_id: OdinInstanceId { value: id },
        requested_globals: globals,
        requested_tasks: tasks
    }
}

[test]
micro open_alive_instance_records_acquisitions() {
    let image: OdinModuleImage = instance_test_image()
    match odin_open_instance(image, test_context(7, 2, 1)) {
        case Fine(instance):
            if !instance.alive() { panic("new instance closed") }
            if odin_ledger_length(instance.ledger) != 3 { panic("ledger acquisitions lost") }
            if instance.root_count() != 0 { panic("roots pre-published") }
        case Fail(error): panic("open failed")
    }
}

[test]
micro instances_with_same_local_index_are_isolated() {
    let image: OdinModuleImage = instance_test_image()
    let left: OdinInstance = match odin_open_instance(image, test_context(7, 1, 1)) {
        case Fine(instance): instance
        case Fail(error): panic("left open failed")
    }
    let right: OdinInstance = match odin_open_instance(image, test_context(8, 1, 1)) {
        case Fine(instance): instance
        case Fail(error): panic("right open failed")
    }
    let left_entry: OdinEntry = OdinEntry { instance: OdinInstanceId { value: 7 }, function: OdinFunctionIndex { value: 0 } }
    let right_entry: OdinEntry = OdinEntry { instance: OdinInstanceId { value: 8 }, function: OdinFunctionIndex { value: 0 } }
    if odin_entries_match(left_entry, right_entry) { panic("same local index aliases instances") }
    if !odin_entry_belongs(left_entry, left.id) { panic("entry lost on owner") }
    if odin_entry_belongs(left_entry, right.id) { panic("entry crossed instances") }
}

[test]
micro failed_open_revokes_acquired_resources() {
    let mut ledger: ArrayList<OdinReleaseStep> = odin_ledger_new()
    odin_ledger_record(ledger, GlobalSlot { slot: OdinGlobalSlot { index: 0 } })
    odin_ledger_record(ledger, TaskHandle { task: OdinTaskId { value: 1 } })
    let revoked: usize = odin_ledger_revoke(ledger)
    if revoked != 2 || odin_ledger_length(ledger) != 0 { panic("rollback incomplete") }

    let image: OdinModuleImage = instance_test_image()
    match odin_open_instance(image, test_context(9, 2, 0)) {
        case Fail(error):
            match error {
                case TaskClaimFailed: ()
                else: panic("wrong rejection")
            }
        case Fine(instance): panic("half-initialized instance published")
    }
}

[test]
micro open_rejects_globals_beyond_image() {
    let image: OdinModuleImage = instance_test_image()
    match odin_open_instance(image, test_context(9, 3, 1)) {
        case Fail(error):
            match error {
                case GlobalsDenied: ()
                else: panic("wrong rejection")
            }
        case Fine(instance): panic("globals beyond image accepted")
    }
}

[test]
micro root_publish_and_drop_updates_active_roots() {
    let image: OdinModuleImage = instance_test_image()
    let mut instance: OdinInstance = match odin_open_instance(image, test_context(7, 1, 1)) {
        case Fine(instance): instance
        case Fail(error): panic("open failed")
    }
    instance.publish_root(OdinRootHandle { index: 0 })
    if instance.root_count() != 1 { panic("root not published") }
    instance.drop_root(OdinRootHandle { index: 0 })
    if instance.root_count() != 0 { panic("root not dropped") }
}

[test]
micro close_revokes_acquisitions_and_bumps_generation() {
    let image: OdinModuleImage = instance_test_image()
    let mut instance: OdinInstance = match odin_open_instance(image, test_context(7, 2, 1)) {
        case Fine(instance): instance
        case Fail(error): panic("open failed")
    }
    let revoked: usize = instance.close()
    if revoked != 3 { panic("revoked count lost") }
    if instance.alive() { panic("closed instance alive") }
    if instance.generation != 2 { panic("generation not bumped") }
    if odin_ledger_length(instance.ledger) != 0 { panic("ledger not cleared") }
}
