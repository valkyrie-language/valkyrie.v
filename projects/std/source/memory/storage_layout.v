namespace std.memory;

using std.memory.{Layout};

⍝ The byte span of one stored element in the selected representation.
[host_contract]
micro storage_size<T>() -> usize

⍝ The alignment required to store elements of the selected representation.
[host_contract]
micro storage_alignment<T>() -> usize

⍝ Both requirements describe the same selected element representation.
micro storage_layout<T>() -> Layout {
    return Layout { bytes:storage_size::<T>(), alignment:storage_alignment::<T>() }
}
