namespace std.memory;

using std.memory;

private enums AllocationPhase {
    Vacant
    Live
    Releasing
    Retired
    Quarantined
}

private enums BlockAcquire {
    Acquired
    NoStorageNeeded
    InvalidLayout
    UnsupportedAlignment
    OutOfMemory
    InvalidSlot
}

private enums SlotRelease {
    BlockReleased
    BlockRetained
    BlockQuarantined
    WrongDomain
    NotLive
}

# One issuance. The enclosing caller retains the authority to close the domain.
private class AllocationSlot {
    domain: ◆AllocationDomainHandle
    base: ◆u8
    phase: AllocationPhase
}

private micro acquire_slot_block(mut slot: AllocationSlot, request: Layout, zeroed: bool) -> BlockAcquire {
    match slot.phase {
        case Vacant: ()
        else: return BlockAcquire::InvalidSlot
    }
    if (slot.domain as usize) == 0 { return BlockAcquire::InvalidSlot }
    if (slot.base as usize) != 0 { return BlockAcquire::InvalidSlot }
    if !request.is_valid() { return BlockAcquire::InvalidLayout }
    if request.bytes == 0 { return BlockAcquire::NoStorageNeeded }
    if request.alignment > allocation_alignment_limit() { return BlockAcquire::UnsupportedAlignment }
    let base: ◆u8 = allocate_domain_block(slot.domain, request.bytes, request.alignment, zeroed)
    if (base as usize) == 0 { return BlockAcquire::OutOfMemory }
    slot.base = base
    slot.phase = AllocationPhase::Live
    return BlockAcquire::Acquired
}

private micro release_slot_block(mut slot: AllocationSlot, issuer: ◆AllocationDomainHandle) -> SlotRelease {
    match slot.phase {
        case Live: ()
        else: return SlotRelease::NotLive
    }
    if (issuer as usize) != (slot.domain as usize) { return SlotRelease::WrongDomain }
    slot.phase = AllocationPhase::Releasing
    let outcome: BlockRelease = release_domain_block(slot.domain, slot.base)
    match outcome {
        case Released:
            slot.base = 0_usize as ◆u8
            slot.phase = AllocationPhase::Retired
            return SlotRelease::BlockReleased
        case StillAllocated:
            slot.phase = AllocationPhase::Live
            return SlotRelease::BlockRetained
        case ReleaseUnknown:
            slot.phase = AllocationPhase::Quarantined
            return SlotRelease::BlockQuarantined
    }
}
