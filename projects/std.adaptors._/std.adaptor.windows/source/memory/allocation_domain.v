[when(system = "windows")]
namespace std.adaptor.windows.memory;

using std.adaptor.windows.memory;
using std.memory.{AllocationDomainHandle, BlockRelease};

[c("kernel32", "HeapCreate")]
private micro create_heap(flags: u32, initial: usize, maximum: usize) -> ◆AllocationDomainHandle

[c("kernel32", "HeapDestroy")]
private micro destroy_heap(domain: ◆AllocationDomainHandle) -> i32

[c("kernel32", "HeapAlloc")]
private micro allocate_heap(domain: ◆AllocationDomainHandle, flags: u32, bytes: usize) -> ◆u8

[c("kernel32", "HeapFree")]
private micro free_heap(domain: ◆AllocationDomainHandle, flags: u32, base: ◆u8) -> i32

# MEMORY_ALLOCATION_ALIGNMENT for Win64 HeapAlloc.
private micro heap_allocation_alignment() -> usize {
    return 16
}

[when(architecture = "x86_64")]
[host_provider(std::memory::open_allocation_domain)]
private micro open_allocation_domain() -> ◆AllocationDomainHandle {
    return create_heap(0_u32, 0_usize, 0_usize)
}

[when(architecture = "x86_64")]
[host_provider(std::memory::close_allocation_domain)]
private micro close_allocation_domain(domain: ◆AllocationDomainHandle) -> bool {
    if (domain as usize) == 0 { return false }
    return destroy_heap(domain) != 0_i32
}

[when(architecture = "x86_64")]
[host_provider(std::memory::allocation_alignment_limit)]
private micro allocation_alignment_limit() -> usize {
    return heap_allocation_alignment()
}

[when(architecture = "x86_64")]
[host_provider(std::memory::allocate_domain_block)]
private micro allocate_domain_block(domain: ◆AllocationDomainHandle, bytes: usize, alignment: usize, zeroed: bool) -> ◆u8 {
    if (domain as usize) == 0 { return 0_usize as ◆u8 }
    if bytes == 0 { return 0_usize as ◆u8 }
    if alignment == 0 { return 0_usize as ◆u8 }
    if alignment > heap_allocation_alignment() { return 0_usize as ◆u8 }
    if (alignment & (alignment - 1)) != 0 { return 0_usize as ◆u8 }
    # HEAP_ZERO_MEMORY is optional; retain normal heap serialization.
    let flags: u32 = if zeroed { 8_u32 } else { 0_u32 }
    return allocate_heap(domain, flags, bytes)
}

[when(architecture = "x86_64")]
[host_provider(std::memory::release_domain_block)]
private micro release_domain_block(domain: ◆AllocationDomainHandle, base: ◆u8) -> BlockRelease {
    if (domain as usize) == 0 { return BlockRelease::ReleaseUnknown }
    if (base as usize) == 0 { return BlockRelease::ReleaseUnknown }
    if free_heap(domain, 0_u32, base) != 0_i32 { return BlockRelease::Released }
    # HeapFree failure alone does not prove that reusing the ticket is safe.
    return BlockRelease::ReleaseUnknown
}
