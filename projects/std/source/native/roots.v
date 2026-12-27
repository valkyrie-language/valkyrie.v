namespace std.native.memory;

⍝ Internal native runtime ABI. The caller supplies live, zeroed, correctly
⍝ laid out records, and keeps the frame and its slots alive until leave.
⍝ The domain is confined to one mutator. No operation allocates.
structure NativeHeapDomain {
    top: ◆NativeRootFrame
}

structure NativeRootFrame {
    owner: ◆NativeHeapDomain,
    previous: ◆NativeRootFrame,
    slots: ◆NativeRootSlot
}

structure NativeRootSlot {
    owner: ◆NativeRootFrame,
    next: ◆NativeRootSlot,
    object: ◆NativeHeapObject
}

⍝ This is the collector header reference, not an interior payload address.
structure NativeHeapObject {
    owner: ◆NativeHeapDomain
}

micro native_enter_roots(domain: ◆NativeHeapDomain, frame: ◆NativeRootFrame) -> bool {
    if (domain as usize) == 0 { return false }
    if (frame as usize) == 0 { return false }
    let current: NativeRootFrame = frame.◇
    if (current.owner as usize) != 0 { return false }
    let heap: NativeHeapDomain = domain.◇
    frame.◆ = NativeRootFrame { owner: domain, previous: heap.top, slots: 0_usize as ◆NativeRootSlot }
    domain.◆ = NativeHeapDomain { top: frame }
    return true
}

private micro native_frame_is_top(frame: ◆NativeRootFrame, domain: ◆NativeHeapDomain) -> bool {
    if (domain as usize) == 0 { return false }
    let heap: NativeHeapDomain = domain.◇
    return (heap.top as usize) == (frame as usize)
}

micro native_attach_root(frame: ◆NativeRootFrame, slot: ◆NativeRootSlot) -> bool {
    if (frame as usize) == 0 { return false }
    if (slot as usize) == 0 { return false }
    let activation: NativeRootFrame = frame.◇
    if !native_frame_is_top(frame, activation.owner) { return false }
    let root: NativeRootSlot = slot.◇
    if (root.owner as usize) != 0 { return false }
    slot.◆ = NativeRootSlot { owner: frame, next: activation.slots, object: 0_usize as ◆NativeHeapObject }
    frame.◆ = NativeRootFrame { owner: activation.owner, previous: activation.previous, slots: slot }
    return true
}

⍝ A null object clears a slot. A non-null header must be live for this call.
micro native_publish_root(slot: ◆NativeRootSlot, object: ◆NativeHeapObject) -> bool {
    if (slot as usize) == 0 { return false }
    let root: NativeRootSlot = slot.◇
    if (root.owner as usize) == 0 { return false }
    let activation: NativeRootFrame = root.owner.◇
    if !native_frame_is_top(root.owner, activation.owner) { return false }
    if (object as usize) != 0 {
        let header: NativeHeapObject = object.◇
        if (header.owner as usize) != (activation.owner as usize) { return false }
    }
    slot.◆ = NativeRootSlot { owner: root.owner, next: root.next, object: object }
    return true
}

micro native_leave_roots(domain: ◆NativeHeapDomain, frame: ◆NativeRootFrame) -> bool {
    if (frame as usize) == 0 { return false }
    if !native_frame_is_top(frame, domain) { return false }
    let activation: NativeRootFrame = frame.◇
    if (activation.owner as usize) != (domain as usize) { return false }
    let mut cursor: ◆NativeRootSlot = activation.slots
    while (cursor as usize) != 0 {
        let root: NativeRootSlot = cursor.◇
        cursor.◆ = NativeRootSlot { owner: 0_usize as ◆NativeRootFrame, next: 0_usize as ◆NativeRootSlot, object: 0_usize as ◆NativeHeapObject }
        cursor = root.next
    }
    domain.◆ = NativeHeapDomain { top: activation.previous }
    frame.◆ = NativeRootFrame { owner: 0_usize as ◆NativeHeapDomain, previous: 0_usize as ◆NativeRootFrame, slots: 0_usize as ◆NativeRootSlot }
    return true
}
