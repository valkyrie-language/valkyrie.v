namespace nyar.vm.odin_vm;

using nyar.vm.odin_vm;
using std.types.{Result, Fine, Fail, Some, None};

micro table_test_import(cap: u64, sig: u64, retain: bool) -> OdinImport {
    return OdinImport {
        capability: OdinCapabilityId { value: cap },
        signature: OdinSignatureId { value: sig },
        may_allocate: false,
        may_suspend: false,
        may_reenter: false,
        may_retain: retain
    }
}

micro test_grant(cap: u64, sig: u64, retain: bool) -> OdinHostBinding {
    return OdinHostBinding { contract: table_test_import(cap, sig, retain), slot: OdinHostSlot { index: 0 } }
}

micro seed_table() -> OdinBindTable {
    let mut table: OdinBindTable = OdinBindTable::new()
    match table.register(test_grant(7, 8, true)) {
        case Fine(slot): ()
        case Fail(error): panic("register failed")
    }
    return table
}

[test]
micro table_binds_registered_capability_and_looks_up_slot() {
    let mut table: OdinBindTable = seed_table()
    match table.bind(table_test_import(7, 8, true)) {
        case Fine(bound):
            match table.lookup(bound) {
                case Some(record):
                    if record.contract.signature.value != 8 { panic("lost signature") }
                case None: panic("missing binding record")
            }
        case Fail(error): panic("valid grant rejected")
    }
}

[test]
micro table_rejects_ambiguous_capability() {
    let mut table: OdinBindTable = seed_table()
    match table.register(test_grant(7, 9, true)) {
        case Fail(error):
            match error {
                case AmbiguousCapability: ()
                else: panic("wrong rejection")
            }
        case Fine(slot): panic("ambiguous grant accepted")
    }
}

[test]
micro table_rejects_missing_capability() {
    let mut table: OdinBindTable = seed_table()
    match table.bind(table_test_import(4, 5, false)) {
        case Fail(error):
            match error {
                case MissingCapability: ()
                else: panic("wrong rejection")
            }
        case Fine(slot): panic("missing capability accepted")
    }
}

[test]
micro table_enforces_retention_obligation() {
    let mut table: OdinBindTable = seed_table()
    match table.bind(table_test_import(7, 8, false)) {
        case Fail(error):
            match error {
                case RetentionNotDeclared: ()
                else: panic("wrong rejection")
            }
        case Fine(slot): panic("reference lifetime extended")
    }
}

[test]
micro table_lookup_unknown_slot_is_missing() {
    let mut table: OdinBindTable = seed_table()
    match table.lookup(OdinHostSlot { index: 4 }) {
        case Some(record): panic("unregistered slot resolved")
        case None: ()
    }
}
