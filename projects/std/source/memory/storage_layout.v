namespace std.memory;

⍝ The byte span of one stored element in the selected representation.
[host_contract]
micro storage_size<T>() -> usize

⍝ The alignment required to store elements of the selected representation.
[host_contract]
micro storage_alignment<T>() -> usize
