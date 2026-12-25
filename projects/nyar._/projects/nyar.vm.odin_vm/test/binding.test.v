namespace nyar.vm.odin_vm;

using nyar.vm.odin_vm;
using std.types.{Fine, Fail};

micro simple_test_import(retain: bool) -> OdinImport {
    return OdinImport {
        capability: OdinCapabilityId { value: 7 }, signature: OdinSignatureId { value: 8 },
        may_allocate: false, may_suspend: false, may_reenter: false, may_retain: retain
    }
}

[test]
micro host_cannot_extend_reference_lifetime() {
    let grant: OdinHostBinding = OdinHostBinding {
        contract: simple_test_import(true), slot: OdinHostSlot { index: 0 }
    }
    match odin_bind_import(simple_test_import(false), [grant]) {
        case Fail(reason):
            match reason {
                case RetentionNotDeclared: ()
                else: panic("wrong rejection")
            }
        else: panic("unreported retention")
    }
    match odin_bind_import(simple_test_import(true), [grant]) {
        case Fine(slot): if slot.index != 0 { panic("wrong slot") }
        else: panic("valid binding rejected")
    }
    match odin_bind_import(simple_test_import(true), [grant, grant]) {
        case Fail(error):
            match error {
                case AmbiguousCapability: ()
                else: panic("wrong rejection")
            }
        else: panic("ambiguous grant accepted")
    }
}
