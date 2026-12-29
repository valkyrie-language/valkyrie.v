namespace std.memory;

# The provider supplies the identity. This declaration has no visible layout.
[opaque]
structure AllocationDomainHandle {}

enums BlockRelease {
    Released
    StillAllocated
    ReleaseUnknown
}

[host_contract]
private micro open_allocation_domain() -> ◆AllocationDomainHandle

# Valid only after all access to this domain's blocks has ended.
[host_contract]
private micro close_allocation_domain(domain: ◆AllocationDomainHandle) -> bool

[host_contract]
private micro allocation_alignment_limit() -> usize

# The caller owns the domain. A null result acquires no block.
[host_contract]
private micro allocate_domain_block(domain: ◆AllocationDomainHandle, bytes: usize, alignment: usize, zeroed: bool) -> ◆u8

# Only the untouched base returned by the issuing domain may be passed here.
[host_contract]
private micro release_domain_block(domain: ◆AllocationDomainHandle, base: ◆u8) -> BlockRelease
