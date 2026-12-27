namespace std.native.memory;

⍝ Allocate an unmanaged zeroed block. A successful base is word aligned.
⍝ Size must be nonzero; a null result is allocation failure.
[host_contract]
micro allocate_zeroed(bytes: usize) -> ◆u8

⍝ Release a live original base from the matching allocator.
⍝ Returns true only when the storage was actually released.
[host_contract]
micro release_block(base: ◆u8) -> bool
