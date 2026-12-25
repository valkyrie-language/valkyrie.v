namespace nyar.vm.odin_vm;

using nyar.vm.odin_vm;
using std.types.{Result, Fine, Fail, Option, Some, None};

micro entry_function(arity: u32, locals: u32, roots: [u32], entry: bool, edge: Option<u32>) -> OdinFunctionDescriptor {
    return OdinFunctionDescriptor {
        index: 0, arity: arity, locals: locals, root_slots: roots, entry: entry, raise_edge: edge
    }
}

micro valid_description() -> OdinModuleDescription {
    return OdinModuleDescription {
        functions: [entry_function(1, 2, [0], true, None)],
        entries: [OdinFunctionIndex { value: 0 }],
        imports: [],
        globals: 2
    }
}

[test]
micro verify_accepts_consistent_module() {
    match odin_verify(valid_description()) {
        case Fine(proof):
            if proof.description.globals != 2 { panic("lost globals") }
            if proof.description.functions.length() != 1 { panic("lost functions") }
        case Fail(error): panic("valid module rejected")
    }
}

[test]
micro verify_rejects_arity_beyond_locals() {
    let description: OdinModuleDescription = OdinModuleDescription {
        functions: [entry_function(2, 1, [], true, None)],
        entries: [OdinFunctionIndex { value: 0 }],
        imports: [],
        globals: 2
    }
    match odin_verify(description) {
        case Fail(error):
            match error {
                case ArityExceedsLocals: ()
                else: panic("wrong rejection")
            }
        case Fine(proof): panic("arity overflow accepted")
    }
}

[test]
micro verify_rejects_root_slot_out_of_range() {
    let description: OdinModuleDescription = OdinModuleDescription {
        functions: [entry_function(1, 2, [3], true, None)],
        entries: [OdinFunctionIndex { value: 0 }],
        imports: [],
        globals: 2
    }
    match odin_verify(description) {
        case Fail(error):
            match error {
                case RootSlotOutOfRange: ()
                else: panic("wrong rejection")
            }
        case Fine(proof): panic("bad root descriptor accepted")
    }
}

[test]
micro verify_rejects_entry_out_of_range() {
    let description: OdinModuleDescription = OdinModuleDescription {
        functions: [entry_function(1, 2, [0], true, None)],
        entries: [OdinFunctionIndex { value: 5 }],
        imports: [],
        globals: 2
    }
    match odin_verify(description) {
        case Fail(error):
            match error {
                case FunctionIndexOutOfRange: ()
                else: panic("wrong rejection")
            }
        case Fine(proof): panic("out-of-range entry accepted")
    }
}

[test]
micro verify_rejects_entry_not_marked() {
    let description: OdinModuleDescription = OdinModuleDescription {
        functions: [entry_function(1, 2, [0], false, None)],
        entries: [OdinFunctionIndex { value: 0 }],
        imports: [],
        globals: 2
    }
    match odin_verify(description) {
        case Fail(error):
            match error {
                case EntryNotMarked: ()
                else: panic("wrong rejection")
            }
        case Fine(proof): panic("non-entry marked as entry")
    }
}

[test]
micro verify_rejects_unresolved_raise_edge() {
    let description: OdinModuleDescription = OdinModuleDescription {
        functions: [entry_function(1, 2, [0], true, Some(9 as u32))],
        entries: [OdinFunctionIndex { value: 0 }],
        imports: [],
        globals: 2
    }
    match odin_verify(description) {
        case Fail(error):
            match error {
                case RaiseEdgeUnresolved: ()
                else: panic("wrong rejection")
            }
        case Fine(proof): panic("unresolved edge accepted")
    }
}

[test]
micro verify_rejects_duplicate_entry() {
    let description: OdinModuleDescription = OdinModuleDescription {
        functions: [entry_function(1, 2, [0], true, None)],
        entries: [OdinFunctionIndex { value: 0 }, OdinFunctionIndex { value: 0 }],
        imports: [],
        globals: 2
    }
    match odin_verify(description) {
        case Fail(error):
            match error {
                case DuplicateEntry: ()
                else: panic("wrong rejection")
            }
        case Fine(proof): panic("duplicate entry accepted")
    }
}
