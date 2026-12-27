namespace nyar.emitter.native.runtime;

using nyar.emitter.native.runtime;
using nyar.emitter.native.x64.program.{X64RecordLayout, x64_reference_map_valid};
using std.types.{Result, Fine, Fail, Option, Some, None};

# The target maps projected live references to slots. The runtime owns frame
# handles and heap membership. A slot describes one edge, not an entire value.
structure NativeGcRootFrameId {
    value: u32
}

structure NativeRootSlotFact {
    frame: NativeGcRootFrameId
    slot_index: u32
    managed: bool
}

# Object and repeated element maps use the target's existing physical record
# layout. The runtime supplies the number of initialized elements, not capacity.
structure NativeObjectLayoutFact {
    object: X64RecordLayout
    element: Option<X64RecordLayout>
}

micro native_object_layout_fact_valid(layout: NativeObjectLayoutFact) -> Result<bool, utf8> {
    match x64_reference_map_valid(layout.object) {
        case Fail(error): return Fail(error)
        case Fine(_): ()
    }
    match layout.element {
        case Some(element): return x64_reference_map_valid(element)
        case None: return Fine(true)
    }
}
